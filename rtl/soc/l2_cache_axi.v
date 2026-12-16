// l2_cache_axi.v - 128 KB Direct-Mapped Unified L2 Cache + 64-Deep Pipelined Posted Write Buffer
//   - 4096 lines x 32 bytes (8 x 32-bit words) = 32x RAMB36E1 data + 2x RAMB36E1 tag/valid
//   - Write-Through with 64-deep FIFO & up to 16-outstanding streamed AXI writes (100% DDR3/SD0/JTAG coherent)
//   - 8-word (ARLEN=7) AXI3 INCR burst refill on read miss
//   - Maps 128 MB linear address [26:0] -> DDR3 0x0800_0000..0x0FFF_FFFF
`timescale 1ns/1ps

module l2_cache_axi (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        inv_req,

    // Simple 32-bit word-aligned request interface (from i486_soc_axi crossbar)
    input  wire        req_valid,
    input  wire        req_we,
    input  wire [26:2] req_addr,     // 128 MB word address
    input  wire [3:0]  req_len,      // Read burst length: 1..8 words (within 32B line or cross-line)
    input  wire [31:0] req_wdata,
    input  wire [3:0]  req_wstrb,
    output wire        req_ready,
    output reg         resp_rvalid,
    output reg  [31:0] resp_rdata,
    output reg         resp_wdone,

    // AXI3 Master Interface -> Zynq S_AXI_HP0 (DDR3 @ 0x0800_0000)
    output reg  [31:0] M_AXI_AWADDR,
    output reg  [3:0]  M_AXI_AWLEN,
    output reg         M_AXI_AWVALID,
    input  wire        M_AXI_AWREADY,
    output reg  [31:0] M_AXI_WDATA,
    output reg  [3:0]  M_AXI_WSTRB,
    output reg         M_AXI_WLAST,
    output reg         M_AXI_WVALID,
    input  wire        M_AXI_WREADY,
    input  wire        M_AXI_BVALID,
    output reg  [31:0] M_AXI_ARADDR,
    output reg  [3:0]  M_AXI_ARLEN,
    output reg         M_AXI_ARVALID,
    input  wire        M_AXI_ARREADY,
    input  wire [31:0] M_AXI_RDATA,
    input  wire        M_AXI_RLAST,
    input  wire        M_AXI_RVALID
);

// ---------------------------------------------------------------------------
// 128 KB Data BRAM (32768 x 32-bit = 4 byte lanes x 8 RAMB36E1 = 32 RAMB36E1)
// ---------------------------------------------------------------------------
(* ram_style = "block" *) reg [7:0] data_b0 [0:32767];
(* ram_style = "block" *) reg [7:0] data_b1 [0:32767];
(* ram_style = "block" *) reg [7:0] data_b2 [0:32767];
(* ram_style = "block" *) reg [7:0] data_b3 [0:32767];

// 4096 x 11-bit Tag/Valid SDP BRAM ({valid, tag[26:17]} = 2 RAMB36E1)
(* ram_style = "block" *) reg [10:0] tag_ram [0:4095];

// ---------------------------------------------------------------------------
// 64-Deep Non-Blocking Posted Write Buffer + 16-Outstanding AXI Write Streamer
// ---------------------------------------------------------------------------
(* ram_style = "distributed" *) reg [26:2] wb_addr [0:63];
(* ram_style = "distributed" *) reg [31:0] wb_data [0:63];
(* ram_style = "distributed" *) reg [3:0]  wb_strb [0:63];
reg [5:0]  wb_head, wb_tail;
reg [6:0]  wb_cnt;
reg [4:0]  b_pend; // In-flight AXI writes awaiting M_AXI_BVALID (max 16)
// AXI Write-Drain FSM (streams AW+W back-to-back into S_AXI_HP0 FIFO without stalling on BVALID)
localparam [1:0]
    WS_IDLE = 2'd0,
    WS_AW   = 2'd1;
reg [1:0] wstate;

wire       wb_empty    = (wb_cnt == 7'd0);
wire       wb_full     = (wb_cnt == 7'd64);
wire       b_full      = (b_pend >= 5'd16);
wire       all_wr_done = wb_empty && (wstate == WS_IDLE) && (b_pend == 5'd0);

// L2 Main FSM
localparam [2:0]
    L2_FLUSH     = 3'd0,
    L2_IDLE      = 3'd1,
    L2_TAG_CHK   = 3'd2,
    L2_RD_HIT    = 3'd3,
    L2_DRAIN_WB  = 3'd4,
    L2_AXI_AR    = 3'd5,
    L2_AXI_R     = 3'd6,
    L2_NEXT_TAG  = 3'd7;

reg [2:0]  state;
reg [11:0] flush_cnt;
reg        inv_pend;

// Captured request
reg        cur_we;
reg [26:2] cur_addr;
reg [3:0]  cur_rem;      // Remaining read beats to deliver
reg [31:0] cur_wdata;
reg [3:0]  cur_wstrb;
reg [2:0]  fill_beat;
reg [2:0]  hit_word;

wire [11:0] cur_line = cur_addr[16:5];
wire [9:0]  cur_tag  = cur_addr[26:17];

// BRAM Address & Write Enables (strictly 1 write port + 1 read port = SDP!)
reg  [10:0] tag_q;
reg  [31:0] data_q;

wire [11:0] tag_raddr  = (state == L2_IDLE) ? req_addr[16:5] : cur_line;
wire [14:0] data_raddr = (state == L2_IDLE)     ? req_addr[16:2] :
                         (state == L2_NEXT_TAG) ? {cur_line, 3'd0} :
                                                  {cur_line, hit_word};

wire        tag_we     = (state == L2_FLUSH) || (state == L2_AXI_R && M_AXI_RVALID && M_AXI_RLAST);
wire [11:0] tag_waddr  = (state == L2_FLUSH) ? flush_cnt : cur_line;
wire [10:0] tag_wdata  = (state == L2_FLUSH) ? 11'd0 : {1'b1, cur_tag};

wire        is_hit     = tag_q[10] && (tag_q[9:0] == cur_tag);

wire        wr_hit_en  = (state == L2_TAG_CHK) && cur_we && is_hit && !wb_full;
wire        fill_wr_en = (state == L2_AXI_R) && M_AXI_RVALID;
wire [14:0] data_waddr = fill_wr_en ? {cur_line, fill_beat} : cur_addr[16:2];
wire [31:0] data_wdata = fill_wr_en ? M_AXI_RDATA : cur_wdata;
wire [3:0]  data_we    = fill_wr_en ? 4'b1111 : (wr_hit_en ? cur_wstrb : 4'b0000);

always @(posedge clk) begin
    if (tag_we) tag_ram[tag_waddr] <= tag_wdata;
    tag_q <= tag_ram[tag_raddr];
end

always @(posedge clk) begin
    if (data_we[0]) data_b0[data_waddr] <= data_wdata[7:0];
    if (data_we[1]) data_b1[data_waddr] <= data_wdata[15:8];
    if (data_we[2]) data_b2[data_waddr] <= data_wdata[23:16];
    if (data_we[3]) data_b3[data_waddr] <= data_wdata[31:24];
    data_q <= {data_b3[data_raddr], data_b2[data_raddr], data_b1[data_raddr], data_b0[data_raddr]};
end

// Accept new request in L2_IDLE when write buffer has room (for writes) and no invalidate pending
assign req_ready = (state == L2_IDLE) && !inv_req && !inv_pend && (!req_we || !wb_full);

// Track write buffer push / AXI write issue / BVALID retirement
wire wb_push  = (state == L2_TAG_CHK) && cur_we && !wb_full;
wire aw_done  = !M_AXI_AWVALID || M_AXI_AWREADY;
wire w_done   = !M_AXI_WVALID  || M_AXI_WREADY;
wire wb_issue = !wb_empty && !b_full && ((wstate == WS_IDLE) || ((wstate == WS_AW) && aw_done && w_done));
wire b_retire = M_AXI_BVALID;

always @(posedge clk) begin
    if (!rst_n) begin
        state         <= L2_FLUSH;
        flush_cnt     <= 12'd0;
        inv_pend      <= 1'b0;
        wstate        <= WS_IDLE;
        wb_head       <= 6'd0;
        wb_tail       <= 6'd0;
        wb_cnt        <= 7'd0;
        b_pend        <= 5'd0;
        cur_we        <= 1'b0;
        cur_addr      <= 25'd0;
        cur_rem       <= 4'd0;
        cur_wdata     <= 32'd0;
        cur_wstrb     <= 4'd0;
        fill_beat     <= 3'd0;
        hit_word      <= 3'd0;
        resp_rvalid   <= 1'b0;
        resp_rdata    <= 32'd0;
        resp_wdone    <= 1'b0;
        M_AXI_AWADDR  <= 32'd0;
        M_AXI_AWLEN   <= 4'd0;
        M_AXI_AWVALID <= 1'b0;
        M_AXI_WDATA   <= 32'd0;
        M_AXI_WSTRB   <= 4'd0;
        M_AXI_WLAST   <= 1'b0;
        M_AXI_WVALID  <= 1'b0;
        M_AXI_ARADDR  <= 32'd0;
        M_AXI_ARLEN   <= 4'd7;
        M_AXI_ARVALID <= 1'b0;
    end else begin
        resp_rvalid <= 1'b0;
        resp_wdone  <= 1'b0;
        if (inv_req) inv_pend <= 1'b1;

        // --- Posted Write Buffer push/issue & BVALID retirement ---
        if (wb_push) begin
            wb_addr[wb_tail] <= cur_addr;
            wb_data[wb_tail] <= cur_wdata;
            wb_strb[wb_tail] <= cur_wstrb;
            wb_tail          <= wb_tail + 6'd1;
        end
        if (wb_issue) begin
            wb_head <= wb_head + 6'd1;
        end
        wb_cnt <= wb_cnt + (wb_push ? 7'd1 : 7'd0) - (wb_issue ? 7'd1 : 7'd0);
        b_pend <= b_pend + (wb_issue ? 5'd1 : 5'd0) - (b_retire ? 5'd1 : 5'd0);

        // --- Independent Pipelined AXI Write-Stream FSM ---
        case (wstate)
        WS_IDLE: begin
            if (wb_issue) begin
                M_AXI_AWADDR  <= {5'b00001, wb_addr[wb_head], 2'b00};
                M_AXI_AWLEN   <= 4'd0;
                M_AXI_AWVALID <= 1'b1;
                M_AXI_WDATA   <= wb_data[wb_head];
                M_AXI_WSTRB   <= wb_strb[wb_head];
                M_AXI_WLAST   <= 1'b1;
                M_AXI_WVALID  <= 1'b1;
                wstate        <= WS_AW;
            end
        end
        WS_AW: begin
            if (M_AXI_AWVALID && M_AXI_AWREADY) M_AXI_AWVALID <= 1'b0;
            if (M_AXI_WVALID  && M_AXI_WREADY)  M_AXI_WVALID  <= 1'b0;
            if (aw_done && w_done) begin
                if (wb_issue) begin
                    M_AXI_AWADDR  <= {5'b00001, wb_addr[wb_head], 2'b00};
                    M_AXI_AWLEN   <= 4'd0;
                    M_AXI_AWVALID <= 1'b1;
                    M_AXI_WDATA   <= wb_data[wb_head];
                    M_AXI_WSTRB   <= wb_strb[wb_head];
                    M_AXI_WLAST   <= 1'b1;
                    M_AXI_WVALID  <= 1'b1;
                end else begin
                    M_AXI_AWVALID <= 1'b0;
                    M_AXI_WVALID  <= 1'b0;
                    wstate        <= WS_IDLE;
                end
            end
        end
        default: wstate <= WS_IDLE;
        endcase

        // --- Main L2 Cache FSM ---
        case (state)
        L2_FLUSH: begin
            if (flush_cnt == 12'd4095) begin
                state <= L2_IDLE;
            end else begin
                flush_cnt <= flush_cnt + 12'd1;
            end
        end

        L2_IDLE: begin
            if (inv_pend) begin
                if (all_wr_done) begin
                    inv_pend  <= 1'b0;
                    flush_cnt <= 12'd0;
                    state     <= L2_FLUSH;
                end
            end else if (req_valid && req_ready) begin
                cur_we    <= req_we;
                cur_addr  <= req_addr;
                cur_rem   <= req_len;
                cur_wdata <= req_wdata;
                cur_wstrb <= req_wstrb;
                hit_word  <= req_addr[4:2] + 3'd1;
                state     <= L2_TAG_CHK;
            end
        end

        L2_NEXT_TAG: begin
            // 1 cycle for Tag & Data BRAM read of next 32B line
            hit_word <= 3'd1;
            state    <= L2_TAG_CHK;
        end

        L2_TAG_CHK: begin
            if (cur_we) begin
                // Write hit updates L2 BRAM automatically via data_we; push to Posted Write Buffer
                if (!wb_full) begin
                    resp_wdone <= 1'b1;
                    state      <= L2_IDLE;
                end
            end else if (is_hit) begin
                // 1-cycle L2 Read Hit! Deliver word 0 immediately
                resp_rvalid <= 1'b1;
                resp_rdata  <= data_q;
                if (cur_rem == 4'd1) begin
                    state <= L2_IDLE;
                end else if (cur_addr[4:2] == 3'd7) begin
                    cur_addr <= {cur_addr[26:5] + 22'd1, 3'd0};
                    cur_rem  <= cur_rem - 4'd1;
                    state    <= L2_NEXT_TAG;
                end else begin
                    cur_rem  <= cur_rem - 4'd1;
                    hit_word <= hit_word + 3'd1;
                    state    <= L2_RD_HIT;
                end
            end else begin
                // Read Miss: ensure Posted Write Buffer & all in-flight AXI BVALIDs are drained before refill!
                if (all_wr_done) begin
                    M_AXI_ARADDR  <= {5'b00001, cur_addr[26:5], 5'd0};
                    M_AXI_ARLEN   <= 4'd7; // 8-word (32-byte) AXI3 burst!
                    M_AXI_ARVALID <= 1'b1;
                    fill_beat     <= 3'd0;
                    state         <= L2_AXI_AR;
                end else begin
                    state <= L2_DRAIN_WB;
                end
            end
        end

        L2_RD_HIT: begin
            resp_rvalid <= 1'b1;
            resp_rdata  <= data_q;
            if (cur_rem == 4'd1) begin
                state <= L2_IDLE;
            end else if (hit_word == 3'd0) begin
                // Just delivered word 7 (hit_word had already incremented 7->0); move to next 32B line
                cur_addr <= {cur_addr[26:5] + 22'd1, 3'd0};
                cur_rem  <= cur_rem - 4'd1;
                state    <= L2_NEXT_TAG;
            end else begin
                cur_rem  <= cur_rem - 4'd1;
                hit_word <= hit_word + 3'd1;
            end
        end

        L2_DRAIN_WB: begin
            if (all_wr_done) begin
                M_AXI_ARADDR  <= {5'b00001, cur_addr[26:5], 5'd0};
                M_AXI_ARLEN   <= 4'd7;
                M_AXI_ARVALID <= 1'b1;
                fill_beat     <= 3'd0;
                state         <= L2_AXI_AR;
            end
        end

        L2_AXI_AR: begin
            if (M_AXI_ARREADY) begin
                M_AXI_ARVALID <= 1'b0;
                state         <= L2_AXI_R;
            end
        end

        L2_AXI_R: begin
            if (M_AXI_RVALID) begin
                // Stream matching beats directly to CPU/FPU while filling L2 line
                if (fill_beat >= cur_addr[4:2] && cur_rem != 4'd0) begin
                    resp_rvalid <= 1'b1;
                    resp_rdata  <= M_AXI_RDATA;
                    cur_rem     <= cur_rem - 4'd1;
                end
                if (M_AXI_RLAST) begin
                    if (cur_rem > 4'd1 || (cur_rem == 4'd1 && fill_beat < cur_addr[4:2])) begin
                        cur_addr <= {cur_addr[26:5] + 22'd1, 3'd0};
                        state    <= L2_NEXT_TAG;
                    end else begin
                        state <= L2_IDLE;
                    end
                end else begin
                    fill_beat <= fill_beat + 3'd1;
                end
            end
        end

        default: state <= L2_IDLE;
        endcase
    end
end

endmodule
