// l1_icache.v - 64 KB Direct-Mapped BRAM L1 Instruction Cache for ao486 on Xilinx 7-series
// Line size: 32 bytes (8 x 32-bit words), 2048 lines (16x RAMB36 data + 1x RAMB36 tag/valid),
// write-snoop invalidation via BRAM Port B, 2048-cycle reset flush (25 us @ 80 MHz).
`timescale 1ns/1ps

module l1_icache (
    input  wire        CLK,
    input  wire        RESET,
    input  wire        pr_reset,
    input  wire        DISABLE,

    input  wire        CPU_REQ,
    input  wire [31:0] CPU_ADDR,
    output reg         CPU_VALID,
    output reg         CPU_DONE,
    output reg  [31:0] CPU_DATA,

    output reg         MEM_REQ,
    output reg  [31:0] MEM_ADDR,
    input  wire        MEM_DONE,
    input  wire [31:0] MEM_DATA,

    input  wire [27:2] snoop_addr,
    input  wire [31:0] snoop_data,
    input  wire [3:0]  snoop_be,
    input  wire        snoop_we
);

localparam [2:0]
    IC_FLUSH  = 3'd0,
    IC_IDLE   = 3'd1,
    IC_TAG_RD = 3'd2,
    IC_HIT    = 3'd3,
    IC_FILL   = 3'd4;

reg [2:0]  state;
reg [10:0] flush_cnt;
reg        flush_req_pend;
reg [31:0] flush_req_addr;
reg [31:0] req_addr;
reg [2:0]  beat_cnt;
reg [2:0]  deliver_cnt;
reg [2:0]  start_word;

// 2048 lines x 8 words = 16384 x 32-bit data BRAM (16 x RAMB36E1)
(* ram_style = "block" *) reg [31:0] data_ram [0:16383];
// 2048 lines x 17-bit {valid, tag[31:16]} BRAM (1 x RAMB36E1)
(* ram_style = "block" *) reg [16:0] tag_ram  [0:2047];

wire [10:0] cur_line = req_addr[15:5];
wire [15:0] cur_tag  = req_addr[31:16];

reg  [16:0] tag_q;
reg  [31:0] data_q;
wire [13:0] data_raddr = (state == IC_IDLE) ? (flush_req_pend ? flush_req_addr[15:2] : CPU_ADDR[15:2]) : {cur_line, beat_cnt};
wire [10:0] tag_raddr  = (state == IC_IDLE) ? (flush_req_pend ? flush_req_addr[15:5] : CPU_ADDR[15:5]) : cur_line;

// Tag/Valid Simple Dual-Port BRAM (1 write port + 1 read port = 1x RAMB36E1)
wire        tag_we_fill = (state == IC_FILL && MEM_DONE && beat_cnt == 3'd7 && !DISABLE);
wire        tag_we      = (state == IC_FLUSH) || tag_we_fill || snoop_we;
wire [10:0] tag_waddr   = (state == IC_FLUSH) ? flush_cnt :
                          (snoop_we)          ? snoop_addr[15:5] :
                                                cur_line;
wire [16:0] tag_wdata   = (state == IC_FLUSH || snoop_we) ? 17'd0 : {1'b1, cur_tag};

always @(posedge CLK) begin
    if (tag_we) tag_ram[tag_waddr] <= tag_wdata;
    tag_q <= tag_ram[tag_raddr];
end

always @(posedge CLK) begin
    if (state == IC_FILL && MEM_DONE) begin
        data_ram[{cur_line, beat_cnt}] <= MEM_DATA;
    end
    data_q <= data_ram[data_raddr];
end

wire is_hit = !DISABLE && tag_q[16] && (tag_q[15:0] == cur_tag);

always @(posedge CLK) begin
    if (RESET) begin
        state          <= IC_FLUSH;
        flush_cnt      <= 11'd0;
        flush_req_pend <= 1'b0;
        flush_req_addr <= 32'd0;
        CPU_VALID      <= 1'b0;
        CPU_DONE    <= 1'b0;
        CPU_DATA    <= 32'd0;
        MEM_REQ     <= 1'b0;
        MEM_ADDR    <= 32'd0;
        req_addr    <= 32'd0;
        beat_cnt    <= 3'd0;
        deliver_cnt <= 3'd0;
        start_word  <= 3'd0;
    end else begin
        CPU_VALID <= 1'b0;
        CPU_DONE  <= 1'b0;

        case (state)
        IC_FLUSH: begin
            if (pr_reset) begin
                flush_req_pend <= 1'b0;
            end else if (CPU_REQ) begin
                flush_req_pend <= 1'b1;
                flush_req_addr <= CPU_ADDR;
            end
            if (flush_cnt == 11'd2047) begin
                state <= IC_IDLE;
            end else begin
                flush_cnt <= flush_cnt + 11'd1;
            end
        end

        IC_IDLE: begin
            if (flush_req_pend && !pr_reset) begin
                flush_req_pend <= 1'b0;
                req_addr       <= flush_req_addr;
                start_word     <= flush_req_addr[4:2];
                beat_cnt       <= flush_req_addr[4:2] + 3'd1;
                deliver_cnt    <= 3'd0;
                state          <= IC_TAG_RD;
            end else if (pr_reset) begin
                flush_req_pend <= 1'b0;
            end else if (CPU_REQ) begin
                req_addr    <= CPU_ADDR;
                start_word  <= CPU_ADDR[4:2];
                beat_cnt    <= CPU_ADDR[4:2] + 3'd1;
                deliver_cnt <= 3'd0;
                state       <= IC_TAG_RD;
            end
        end

        IC_TAG_RD: begin
            if (pr_reset) begin
                CPU_DONE <= 1'b1;
                state    <= IC_IDLE;
            end else if (is_hit) begin
                CPU_VALID <= 1'b1;
                CPU_DATA  <= data_q;
                if (start_word == 3'd7) begin
                    CPU_DONE <= 1'b1;
                    state    <= IC_IDLE;
                end else begin
                    deliver_cnt <= 3'd1;
                    beat_cnt    <= start_word + 3'd2;
                    state       <= IC_HIT;
                end
            end else begin
                MEM_REQ     <= 1'b1;
                MEM_ADDR    <= {req_addr[31:5], 5'd0};
                beat_cnt    <= 3'd0;
                deliver_cnt <= 3'd0;
                state       <= IC_FILL;
            end
        end

        IC_HIT: begin
            if (pr_reset) begin
                CPU_DONE <= 1'b1;
                state    <= IC_IDLE;
            end else begin
                CPU_VALID <= 1'b1;
                CPU_DATA  <= data_q;
                if (deliver_cnt == 3'd3 || (start_word + deliver_cnt) == 3'd7) begin
                    CPU_DONE <= 1'b1;
                    state    <= IC_IDLE;
                end else begin
                    deliver_cnt <= deliver_cnt + 3'd1;
                    beat_cnt    <= beat_cnt + 3'd1;
                end
            end
        end

        IC_FILL: begin
            if (MEM_DONE) begin
                MEM_REQ <= 1'b0;
                if (beat_cnt >= start_word && deliver_cnt < 3'd4) begin
                    CPU_VALID   <= 1'b1;
                    CPU_DATA    <= MEM_DATA;
                    deliver_cnt <= deliver_cnt + 3'd1;
                end
                if (beat_cnt == 3'd7) begin
                    CPU_DONE <= 1'b1;
                    state    <= IC_IDLE;
                end else begin
                    beat_cnt <= beat_cnt + 3'd1;
                end
            end
        end

        default: state <= IC_IDLE;
        endcase
    end
end

endmodule
