// SPDX-License-Identifier: GPL-3.0-or-later
// i486_soc_axi.v - X4.586DX v2.0 Mizar Z7 (XC7Z020) SoC:
//   - TetriumSX 8-Stage Pipelined x86 CPU Core + Full Pentium P5 (i586) ISA & 4 MiB PSE
//     (16 KB 4-way L1 I-Cache, 32 KB 8-way Dual-Bank L1 D-Cache, BTB/gselect/RAS, uTLB + L1/L2 TLB)
//   - Deeply Fused i86767 80-bit Hardware IEEE-754 x87 FPU (Apache-2.0; 16 DSP48E1 + BRAM CORDIC/BKM,
//     direct 80-bit L1 D-Cache operand/store fusion, synchronous 40 MHz BUFGCE, non-blocking queue)
//   - 128 KB Unified L2 Cache + 8-Deep Posted Write Buffer -> 128 MB DDR3 via Zynq S_AXI_HP0
//   - 64 KB BIOS ROM BRAM (DOA_REG pipelined 1-word/cycle burst, writable via ARM S_AXI 0x43C1_0000)
//   - HDMI 640x480@60Hz TMDS 80x25 Color Text (B800:0000)
//   - SD Card DMA Mailbox (I/O 0x2F0..0x2F8 <-> ARM PS SD0)
//   - COM1 16550 UART Bridge (CP2102), 8254 PIT, 8259A PIC, POST 0x80
`timescale 1ns/1ps

module i486_soc_axi #(
    parameter BIOS_HEX_FILE = "bios_rom.hex",
    parameter FONT_HEX_FILE = "font8x16.hex"
) (
    (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 S_AXI_ACLK CLK" *)
    (* X_INTERFACE_PARAMETER = "ASSOCIATED_BUSIF S_AXI:M_AXI_MEM, ASSOCIATED_RESET S_AXI_ARESETN, FREQ_HZ 80000000" *)
    input  wire        S_AXI_ACLK,
    (* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 S_AXI_ARESETN RST" *)
    (* X_INTERFACE_PARAMETER = "POLARITY ACTIVE_LOW" *)
    input  wire        S_AXI_ARESETN,

    // AXI4-Lite Control & ROM-Load Slave Interface (0x43C0_0000, 128 KB)
    input  wire [16:0] S_AXI_AWADDR,
    input  wire [2:0]  S_AXI_AWPROT,
    input  wire        S_AXI_AWVALID,
    output wire        S_AXI_AWREADY,
    input  wire [31:0] S_AXI_WDATA,
    input  wire [3:0]  S_AXI_WSTRB,
    input  wire        S_AXI_WVALID,
    output wire        S_AXI_WREADY,
    output reg  [1:0]  S_AXI_BRESP,
    output reg         S_AXI_BVALID,
    input  wire        S_AXI_BREADY,
    input  wire [16:0] S_AXI_ARADDR,
    input  wire [2:0]  S_AXI_ARPROT,
    input  wire        S_AXI_ARVALID,
    output wire        S_AXI_ARREADY,
    output reg  [31:0] S_AXI_RDATA,
    output reg  [1:0]  S_AXI_RRESP,
    output reg         S_AXI_RVALID,
    input  wire        S_AXI_RREADY,

    // Native 32-bit AXI3 HP0. L2 has a single outstanding ID in each
    // direction, fixed eight-beat fills and single-beat writes.
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_MEM AWID" *)
    (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME M_AXI_MEM, PROTOCOL AXI3, DATA_WIDTH 32, ID_WIDTH 6, MAX_BURST_LENGTH 8, NUM_READ_OUTSTANDING 1, NUM_WRITE_OUTSTANDING 1" *)
    output wire [5:0]  M_AXI_MEM_AWID,
    output wire [5:0]  M_AXI_MEM_WID,
    output wire [5:0]  M_AXI_MEM_ARID,
    input  wire [5:0]  M_AXI_MEM_BID,
    input  wire [5:0]  M_AXI_MEM_RID,
    output wire [1:0]  M_AXI_MEM_AWLOCK,
    output wire [1:0]  M_AXI_MEM_ARLOCK,
    output wire [3:0]  M_AXI_MEM_AWQOS,
    output wire [3:0]  M_AXI_MEM_ARQOS,
    output wire [31:0] M_AXI_MEM_AWADDR,
    output wire [3:0]  M_AXI_MEM_AWLEN,
    output wire [2:0]  M_AXI_MEM_AWSIZE,
    output wire [1:0]  M_AXI_MEM_AWBURST,
    output wire [3:0]  M_AXI_MEM_AWCACHE,
    output wire [2:0]  M_AXI_MEM_AWPROT,
    output wire        M_AXI_MEM_AWVALID,
    input  wire        M_AXI_MEM_AWREADY,
    output wire [31:0] M_AXI_MEM_WDATA,
    output wire [3:0]  M_AXI_MEM_WSTRB,
    output wire        M_AXI_MEM_WLAST,
    output wire        M_AXI_MEM_WVALID,
    input  wire        M_AXI_MEM_WREADY,
    input  wire [1:0]  M_AXI_MEM_BRESP,
    input  wire        M_AXI_MEM_BVALID,
    output wire        M_AXI_MEM_BREADY,
    output wire [31:0] M_AXI_MEM_ARADDR,
    output wire [3:0]  M_AXI_MEM_ARLEN,
    output wire [2:0]  M_AXI_MEM_ARSIZE,
    output wire [1:0]  M_AXI_MEM_ARBURST,
    output wire [3:0]  M_AXI_MEM_ARCACHE,
    output wire [2:0]  M_AXI_MEM_ARPROT,
    output wire        M_AXI_MEM_ARVALID,
    input  wire        M_AXI_MEM_ARREADY,
    input  wire [31:0] M_AXI_MEM_RDATA,
    input  wire [1:0]  M_AXI_MEM_RRESP,
    input  wire        M_AXI_MEM_RLAST,
    input  wire        M_AXI_MEM_RVALID,
    output wire        M_AXI_MEM_RREADY,

    // Mizar Z7 PL I/O
    input  wire        pl_clk_50m,   // H16
    input  wire        pl_key1,      // R19 (active-low reset)
    output wire        pl_led1,      // G14 (active-low: POST OK)
    output wire        pl_led2,      // C20 (active-low: FPU activity)
    output wire        pl_led3,      // B20 (active-low: UART/SD activity)
    output wire        pl_led4,      // H17 (active-low: heartbeat)

    // Mizar Z7 HDMI1 TMDS Output
    output wire        hdmi_clk_p,
    output wire        hdmi_clk_n,
    output wire        hdmi_d0_p,
    output wire        hdmi_d0_n,
    output wire        hdmi_d1_p,
    output wire        hdmi_d1_n,
    output wire        hdmi_d2_p,
    output wire        hdmi_d2_n,
    output wire        hdmi_out_en
);

wire clk   = S_AXI_ACLK;
wire rst_n = S_AXI_ARESETN;

assign M_AXI_MEM_AWID = 6'd0;
assign M_AXI_MEM_ARID = 6'd0;
assign M_AXI_MEM_WID = 6'd0;
assign M_AXI_MEM_AWLOCK = 2'b00;
assign M_AXI_MEM_ARLOCK = 2'b00;
assign M_AXI_MEM_AWQOS = 4'b0;
assign M_AXI_MEM_ARQOS = 4'b0;
assign M_AXI_MEM_AWSIZE  = 3'b010; // 4 bytes (32-bit)
assign M_AXI_MEM_AWBURST = 2'b01;  // INCR
assign M_AXI_MEM_AWCACHE = 4'b0011;
assign M_AXI_MEM_AWPROT  = 3'b000;
assign M_AXI_MEM_BREADY  = 1'b1;

assign M_AXI_MEM_ARSIZE  = 3'b010; // 4 bytes (32-bit)
assign M_AXI_MEM_ARBURST = 2'b01;  // INCR
assign M_AXI_MEM_ARCACHE = 4'b0011;
assign M_AXI_MEM_ARPROT  = 3'b000;
assign M_AXI_MEM_RREADY  = 1'b1;

// -------------------------------------------------------------------------
// PL Heartbeat (50 MHz on H16) & Debounced PL_KEY1 Reset
// -------------------------------------------------------------------------
reg [25:0] hb_cnt;
always @(posedge pl_clk_50m) hb_cnt <= hb_cnt + 26'd1;
assign pl_led4 = hb_cnt[25];

reg [2:0]  key1_sync;
reg [19:0] key1_deb_cnt;
reg        key1_reset_req;
always @(posedge clk) begin
    if (!rst_n) begin
        key1_sync      <= 3'b111;
        key1_deb_cnt   <= 20'd0;
        key1_reset_req <= 1'b0;
    end else begin
        key1_sync <= {key1_sync[1:0], pl_key1};
        if (key1_sync[2] == 1'b0) begin
            if (key1_deb_cnt == 20'd250000) key1_reset_req <= 1'b1;
            else key1_deb_cnt <= key1_deb_cnt + 20'd1;
        end else begin
            key1_deb_cnt   <= 20'd0;
            key1_reset_req <= 1'b0;
        end
    end
end

// Control registers from ARM AXI
reg        ctrl_soft_reset;
reg        ctrl_fifo_clr;
reg        a20_gate;
reg [7:0]  post_code;
reg [31:0] cycle_cnt;
reg [31:0] uart_tx_cycle_latch;

// Hold 486 in reset when ctrl_soft_reset or key1_reset_req is asserted
wire sys_rst_n = rst_n & ~ctrl_soft_reset & ~key1_reset_req;

// -------------------------------------------------------------------------
// 64 KB Dual-Port BIOS ROM BRAM (16384 x 32-bit)
// Port A: 486/8087 read (0x000F_0000..0x000F_FFFF & 0xFFFF_0000..0xFFFF_FFFF)
// Port B: ARM AXI read/write (0x43C1_0000..0x43C1_FFFF) for SD-card ROM load!
// -------------------------------------------------------------------------
(* ram_style = "block" *) reg [15:0] rom_lo [0:16383];
(* ram_style = "block" *) reg [15:0] rom_hi [0:16383];
reg [15:0] rom_init_tmp [0:32767];
integer ri;
initial begin
    $readmemh(BIOS_HEX_FILE, rom_init_tmp);
    for (ri = 0; ri < 16384; ri = ri + 1) begin
        rom_lo[ri] = rom_init_tmp[ri * 2];
        rom_hi[ri] = rom_init_tmp[ri * 2 + 1];
    end
end

wire [13:0] rom_rd_addr;
reg  [31:0] rom_cpu_p1;
reg  [31:0] rom_cpu_rdata;
always @(posedge clk) begin
    rom_cpu_p1    <= {rom_hi[rom_rd_addr], rom_lo[rom_rd_addr]};
    rom_cpu_rdata <= rom_cpu_p1; // Enables RAMB36E1 DOA_REG=1 for 80+ MHz timing closure
end

reg         rom_axi_we;
reg  [13:0] rom_axi_waddr;
reg  [13:0] rom_axi_raddr;
wire [13:0] rom_axi_addr = rom_axi_we ? rom_axi_waddr : rom_axi_raddr;
reg  [31:0] rom_axi_wdata;
reg  [3:0]  rom_axi_wstrb;
reg  [31:0] rom_axi_rdata;
always @(posedge clk) begin
    if (rom_axi_we) begin
        if (rom_axi_wstrb[0]) rom_lo[rom_axi_addr][7:0]  <= rom_axi_wdata[7:0];
        if (rom_axi_wstrb[1]) rom_lo[rom_axi_addr][15:8] <= rom_axi_wdata[15:8];
        if (rom_axi_wstrb[2]) rom_hi[rom_axi_addr][7:0]  <= rom_axi_wdata[23:16];
        if (rom_axi_wstrb[3]) rom_hi[rom_axi_addr][15:8] <= rom_axi_wdata[31:24];
    end
    rom_axi_rdata <= {rom_hi[rom_axi_addr], rom_lo[rom_axi_addr]};
end

// -------------------------------------------------------------------------
// HDMI 640x480p60 TMDS Text Controller (4 KB VRAM @ B800:0000)
// -------------------------------------------------------------------------
reg  [9:0]  vram_addr;
reg  [31:0] vram_wdata;
reg  [3:0]  vram_we;
wire [31:0] vram_rdata;

hdmi_text_tmds #(
    .FONT_HEX_FILE (FONT_HEX_FILE)
) u_hdmi (
    .pl_clk_50m  (pl_clk_50m),
    .rst_n       (rst_n),
    .cpu_clk     (clk),
    .vram_addr   (vram_addr),
    .vram_wdata  (vram_wdata),
    .vram_we     (vram_we),
    .vram_rdata  (vram_rdata),
    .hdmi_clk_p  (hdmi_clk_p),
    .hdmi_clk_n  (hdmi_clk_n),
    .hdmi_d0_p   (hdmi_d0_p),
    .hdmi_d0_n   (hdmi_d0_n),
    .hdmi_d1_p   (hdmi_d1_p),
    .hdmi_d1_n   (hdmi_d1_n),
    .hdmi_d2_p   (hdmi_d2_p),
    .hdmi_d2_n   (hdmi_d2_n),
    .hdmi_out_en (hdmi_out_en)
);

// -------------------------------------------------------------------------
// TetriumSX + Pentium P5 ISA + Deeply Fused i86767 80-bit Hardware x87 FPU
// -------------------------------------------------------------------------
reg         io_read_do;
reg  [15:0] io_read_address;
reg  [2:0]  io_read_length;
reg  [31:0] io_read_data;
reg         io_read_done;

reg         io_write_do;
reg  [15:0] io_write_address;
reg  [2:0]  io_write_length;
reg  [31:0] io_write_data;
reg         io_write_done;

wire        pic_intr;
wire [7:0]  pic_inta_vec;
reg         cpu_inta;

wire        wb_cyc, wb_stb, wb_we, wb_lock, wb_fill;
wire [31:2] wb_adr;
wire [3:0]  wb_sel;
wire [31:0] wb_dato;
wire [1:0]  wb_tga;
wire [31:0] wb_dati;
wire        wb_ack;
reg         wb_stall;

wire        cpu_cflush, cpu_cwback, cpu_halted, cpu_shutdown;
wire        fpu_ferr, fpu_clk;
reg         fpu_ignne, ferr_q;
wire        fpu_busy;
wire [15:0] dbg_cw, dbg_sw, dbg_tw;

reg         rst_sync_q, cpu_rst;
always @(posedge clk) begin
    rst_sync_q <= ~sys_rst_n;
    cpu_rst    <= rst_sync_q | cpu_shutdown;
end

tetrium_top #(
    .CACHEABLE    (64'hFFFF_00FF_FFFF_FFFF), // 0xA0000..0xBFFFF (VRAM) uncached + write-combining
    .WCOMB        (64'h0000_FF00_0000_0000),
    .BUS_DW       (32),
    .RESET_CSBASE (32'hFFFF_0000),
    .RESET_CR0    (32'h0000_0010),           // L1 I$/D$ enabled from reset (obeys software CR0.CD/NW)
    .CPU_SIG      (32'h0000_052C),           // Pentium P5 (Family 5, Model 2, Stepping 12)
    .HAS_CPUID    (1'b1),
    .HAS_FPU      (1'b1)
) u_cpu (
    .clk          (clk),
    .rst          (cpu_rst),
    .wb_cyc       (wb_cyc),
    .wb_stb       (wb_stb),
    .wb_we        (wb_we),
    .wb_adr       (wb_adr),
    .wb_sel       (wb_sel),
    .wb_dato      (wb_dato),
    .wb_tga       (wb_tga),
    .wb_lock      (wb_lock),
    .wb_fill      (wb_fill),
    .wb_dati      (wb_dati),
    .wb_ack       (wb_ack),
    .wb_stall     (wb_stall),
    .intr         (pic_intr),
    .nmi          (1'b0),
    .a20m         (~a20_gate),
    .snoop_v      (1'b0),
    .snoop_line   (28'd0),
    .flush        (1'b0),
    .cflush       (cpu_cflush),
    .cwback       (cpu_cwback),
    .halted       (cpu_halted),
    .shutdown     (cpu_shutdown),
    .ferr         (fpu_ferr),
    .ignne        (fpu_ignne),
    .dbg_fpu_busy (fpu_busy),
    .dbg_fpu_cw   (dbg_cw),
    .dbg_fpu_sw   (dbg_sw),
    .dbg_fpu_tag  (dbg_tw),
    .fpu_clk_o    (fpu_clk)
);

// -------------------------------------------------------------------------
// 128 KB Unified L2 Cache + 8-Deep Posted Write Buffer -> Zynq S_AXI_HP0
// -------------------------------------------------------------------------
reg         l2_req_valid;
reg         l2_req_we;
reg  [26:2] l2_req_addr;
reg  [3:0]  l2_req_len;
reg  [31:0] l2_req_wdata;
reg  [3:0]  l2_req_wstrb;
wire        l2_req_ready;
wire        l2_resp_rvalid;
wire [31:0] l2_resp_rdata;
wire        l2_resp_wdone;

l2_cache_axi u_l2 (
    .clk           (clk),
    .rst_n         (sys_rst_n),
    .inv_req       (cpu_cflush),
    .req_valid     (l2_req_valid),
    .req_we        (l2_req_we),
    .req_addr      (l2_req_addr),
    .req_len       (l2_req_len),
    .req_wdata     (l2_req_wdata),
    .req_wstrb     (l2_req_wstrb),
    .req_ready     (l2_req_ready),
    .resp_rvalid   (l2_resp_rvalid),
    .resp_rdata    (l2_resp_rdata),
    .resp_wdone    (l2_resp_wdone),
    .M_AXI_AWADDR  (M_AXI_MEM_AWADDR),
    .M_AXI_AWLEN   (M_AXI_MEM_AWLEN),
    .M_AXI_AWVALID (M_AXI_MEM_AWVALID),
    .M_AXI_AWREADY (M_AXI_MEM_AWREADY),
    .M_AXI_WDATA   (M_AXI_MEM_WDATA),
    .M_AXI_WSTRB   (M_AXI_MEM_WSTRB),
    .M_AXI_WLAST   (M_AXI_MEM_WLAST),
    .M_AXI_WVALID  (M_AXI_MEM_WVALID),
    .M_AXI_WREADY  (M_AXI_MEM_WREADY),
    .M_AXI_BVALID  (M_AXI_MEM_BVALID),
    .M_AXI_ARADDR  (M_AXI_MEM_ARADDR),
    .M_AXI_ARLEN   (M_AXI_MEM_ARLEN),
    .M_AXI_ARVALID (M_AXI_MEM_ARVALID),
    .M_AXI_ARREADY (M_AXI_MEM_ARREADY),
    .M_AXI_RDATA   (M_AXI_MEM_RDATA),
    .M_AXI_RLAST   (M_AXI_MEM_RLAST),
    .M_AXI_RVALID  (M_AXI_MEM_RVALID)
);

// -------------------------------------------------------------------------
// 32-bit Pipelined Wishbone B4 Bridge + 16-Entry Registered Ack Queue
//   - BIOS ROM: 1-word/cycle pipelined burst with DOA_REG=1
//   - DDR3 L2:  Critical-Word-First 16-word (64B) line fills split cleanly at 32B L2 lines
//   - VRAM:     4 KB dual-port BRAM @ 0xB8000..0xB8FFF
//   - I/O & INTA: PC/AT ports + 8259A INTA + Port 0xF0 x87 FERR#/IGNNE#
// -------------------------------------------------------------------------
localparam [2:0]
    WS_IDLE     = 3'd0,
    WS_ROM_PIPE = 3'd1,
    WS_VRAM_PRE = 3'd2,
    WS_VRAM_RD  = 3'd3,
    WS_L2_RD    = 3'd4,
    WS_L2_W     = 3'd5,
    WS_IO       = 3'd6,
    WS_INTA     = 3'd7;

reg [2:0]  mstate;
reg        rom_v1, rom_v2;
reg [4:0]  fill_rem;
reg [3:0]  r_req_left, r_ack_left;
reg [1:0]  io_lane;
reg        io_we_q;

wire [31:0] wb_baddr   = {wb_adr, 2'b00};
wire        wb_is_rom  = (wb_baddr[31:16] == 16'h000F) || (wb_baddr[31:17] == 15'h7FFF);
wire        wb_is_vram = (wb_baddr[31:12] == 20'h000B8);
wire        wb_is_ddr  = (wb_baddr[31:27] == 5'd0) && !wb_is_rom && !wb_is_vram;
wire        wb_req     = wb_cyc && wb_stb;
wire        wb_take    = wb_req && !wb_stall;

assign rom_rd_addr = wb_adr[15:2];

// Decode first selected byte lane & length for I/O cycles
reg [1:0] sel_lo;
reg [2:0] sel_n;
always @(*) begin
    if (wb_sel[0])      sel_lo = 2'd0;
    else if (wb_sel[1]) sel_lo = 2'd1;
    else if (wb_sel[2]) sel_lo = 2'd2;
    else                sel_lo = 2'd3;
    sel_n = {2'b00, wb_sel[0]} + {2'b00, wb_sel[1]} + {2'b00, wb_sel[2]} + {2'b00, wb_sel[3]};
end

// Compute sub-burst chunk (1..8 words, staying inside a 32-byte L2 cache line)
wire [4:0] cur_fill_rem = (fill_rem == 5'd0) ? 5'd16 : fill_rem;
wire [4:0] max_in_l2    = 5'd8 - {2'b00, wb_adr[4:2]};
wire [3:0] fill_chunk   = (max_in_l2 < cur_fill_rem) ? max_in_l2[3:0] : cur_fill_rem[3:0];
wire [3:0] req_chunk    = wb_fill ? fill_chunk : 4'd1;

// Combinational wb_stall
always @(*) begin
    wb_stall = 1'b1;
    case (mstate)
        WS_IDLE: begin
            if (wb_req) begin
                if (wb_tga != 2'd0) begin
                    wb_stall = 1'b0; // I/O and INTA accepted immediately
                end else if (wb_we) begin
                    wb_stall = wb_is_ddr ? ~l2_req_ready : 1'b0;
                end else begin
                    if (wb_is_rom || wb_is_vram || !wb_is_ddr)
                        wb_stall = 1'b0;
                    else
                        wb_stall = ~l2_req_ready;
                end
            end
        end
        WS_ROM_PIPE: begin
            if (wb_req && (wb_tga == 2'd0) && !wb_we && wb_is_rom)
                wb_stall = 1'b0; // 1-word/cycle pipelined ROM burst!
        end
        WS_L2_RD: begin
            wb_stall = (r_req_left == 4'd0); // Accept remaining beats of current L2 burst chunk
        end
        default: wb_stall = 1'b1;
    endcase
end

// 16-Entry Registered Ack FIFO (decouples read data muxes from Tetrium BIU critical path)
(* ram_style = "distributed" *) reg [31:0] aq_mem [0:15];
reg [3:0]  aq_wp, aq_rp;
reg [4:0]  aq_n, pend;
reg        aq_push;
reg [31:0] aq_in;

assign wb_dati = aq_mem[aq_rp];
assign wb_ack  = (aq_n != 5'd0) && (pend != 5'd0);
wire   aq_pop  = wb_ack;

always @(*) begin
    aq_push = 1'b0;
    aq_in   = 32'd0;
    case (mstate)
        WS_IDLE: begin
            if (wb_take && (wb_tga == 2'd0)) begin
                if (wb_we && !wb_is_ddr) begin
                    aq_push = 1'b1; // VRAM / unmapped write ack
                end else if (!wb_we && !wb_is_rom && !wb_is_vram && !wb_is_ddr) begin
                    aq_push = 1'b1;
                    aq_in   = 32'hFFFF_FFFF;
                end
            end
        end
        WS_ROM_PIPE: begin
            if (rom_v2) begin
                aq_push = 1'b1;
                aq_in   = rom_cpu_rdata;
            end
        end
        WS_VRAM_RD: begin
            aq_push = 1'b1;
            aq_in   = vram_rdata;
        end
        WS_L2_RD: begin
            if (l2_resp_rvalid) begin
                aq_push = 1'b1;
                aq_in   = l2_resp_rdata;
            end
        end
        WS_L2_W: begin
            if (l2_resp_wdone) begin
                aq_push = 1'b1;
            end
        end
        WS_IO: begin
            if (io_we_q ? io_write_done : io_read_done) begin
                aq_push = 1'b1;
                aq_in   = io_read_data << {io_lane, 3'b000};
            end
        end
        WS_INTA: begin
            aq_push = 1'b1;
            aq_in   = {24'd0, pic_inta_vec};
        end
        default: ;
    endcase
end

always @(posedge clk) begin
    if (cpu_rst) begin
        aq_wp <= 4'd0;
        aq_rp <= 4'd0;
        aq_n  <= 5'd0;
        pend  <= 5'd0;
    end else begin
        if (aq_push) begin
            aq_mem[aq_wp] <= aq_in;
            aq_wp         <= aq_wp + 4'd1;
        end
        if (aq_pop) begin
            aq_rp <= aq_rp + 4'd1;
        end
        aq_n <= aq_n + (aq_push ? 5'd1 : 5'd0) - (aq_pop ? 5'd1 : 5'd0);
        pend <= pend + (wb_take ? 5'd1 : 5'd0) - (aq_pop ? 5'd1 : 5'd0);
    end
end

// PC/AT port 0x00F0 x87 FERR# / IGNNE# latch
wire out_port_f0 = wb_take && (wb_tga == 2'd1) && wb_we && ({wb_adr[15:2], sel_lo} == 16'h00F0);
always @(posedge clk) begin
    if (cpu_rst) begin
        fpu_ignne <= 1'b0;
        ferr_q    <= 1'b0;
    end else begin
        ferr_q <= fpu_ferr;
        if (!fpu_ferr)
            fpu_ignne <= 1'b0;
        else if (out_port_f0 && ferr_q)
            fpu_ignne <= 1'b1;
    end
end

always @(posedge clk) begin
    if (cpu_rst) begin
        mstate           <= WS_IDLE;
        rom_v1           <= 1'b0;
        rom_v2           <= 1'b0;
        fill_rem         <= 5'd0;
        r_req_left       <= 4'd0;
        r_ack_left       <= 4'd0;
        vram_we          <= 4'd0;
        vram_addr        <= 10'd0;
        vram_wdata       <= 32'd0;
        l2_req_valid     <= 1'b0;
        l2_req_we        <= 1'b0;
        l2_req_addr      <= 25'd0;
        l2_req_len       <= 4'd1;
        l2_req_wdata     <= 32'd0;
        l2_req_wstrb     <= 4'd0;
        io_read_do       <= 1'b0;
        io_read_address  <= 16'd0;
        io_read_length   <= 3'd0;
        io_write_do      <= 1'b0;
        io_write_address <= 16'd0;
        io_write_length  <= 3'd0;
        io_write_data    <= 32'd0;
        io_lane          <= 2'd0;
        io_we_q          <= 1'b0;
        cpu_inta         <= 1'b0;
    end else begin
        vram_we  <= 4'd0;
        cpu_inta <= 1'b0;
        if (l2_req_valid && l2_req_ready) l2_req_valid <= 1'b0;

        // ROM 2-stage pipeline valid shift
        rom_v2 <= rom_v1;
        rom_v1 <= ((mstate == WS_IDLE || mstate == WS_ROM_PIPE) && wb_take && (wb_tga == 2'd0) && !wb_we && wb_is_rom);

        if (!wb_cyc) fill_rem <= 5'd0;

        case (mstate)
        WS_IDLE: begin
            if (wb_take) begin
                if (wb_tga == 2'd1) begin
                    io_we_q          <= wb_we;
                    io_lane          <= sel_lo;
                    io_read_do       <= ~wb_we;
                    io_write_do      <= wb_we;
                    io_read_address  <= {wb_adr[15:2], sel_lo};
                    io_write_address <= {wb_adr[15:2], sel_lo};
                    io_read_length   <= sel_n;
                    io_write_length  <= sel_n;
                    io_write_data    <= wb_dato >> {sel_lo, 3'b000};
                    mstate           <= WS_IO;
                end else if (wb_tga == 2'd2) begin
                    cpu_inta <= 1'b1; // Latch top_irq into pic_inta_vec for next cycle WS_INTA
                    mstate   <= WS_INTA;
                end else if (wb_we) begin
                    if (wb_is_vram) begin
                        vram_addr  <= wb_adr[11:2];
                        vram_wdata <= wb_dato;
                        vram_we    <= wb_sel;
                    end else if (wb_is_ddr) begin
                        l2_req_valid <= 1'b1;
                        l2_req_we    <= 1'b1;
                        l2_req_addr  <= wb_adr[26:2];
                        l2_req_len   <= 4'd1;
                        l2_req_wdata <= wb_dato;
                        l2_req_wstrb <= wb_sel;
                        mstate       <= WS_L2_W;
                    end
                end else begin
                    if (wb_is_rom) begin
                        mstate <= WS_ROM_PIPE;
                    end else if (wb_is_vram) begin
                        vram_addr <= wb_adr[11:2];
                        mstate    <= WS_VRAM_PRE;
                    end else if (wb_is_ddr) begin
                        l2_req_valid <= 1'b1;
                        l2_req_we    <= 1'b0;
                        l2_req_addr  <= wb_adr[26:2];
                        l2_req_len   <= req_chunk;
                        r_req_left   <= req_chunk - 4'd1;
                        r_ack_left   <= req_chunk;
                        if (wb_fill)
                            fill_rem <= cur_fill_rem - {1'b0, req_chunk};
                        mstate       <= WS_L2_RD;
                    end
                end
            end
        end

        WS_ROM_PIPE: begin
            // Stay until no more consecutive ROM read beats and 2-stage BRAM pipeline has drained
            if (!wb_take && !rom_v1) begin
                mstate <= WS_IDLE;
            end
        end

        WS_VRAM_PRE: begin
            mstate <= WS_VRAM_RD;
        end

        WS_VRAM_RD: begin
            mstate <= WS_IDLE;
        end

        WS_L2_RD: begin
            if (wb_take)
                r_req_left <= r_req_left - 4'd1;
            if (l2_resp_rvalid)
                r_ack_left <= r_ack_left - 4'd1;
            if (((r_req_left - (wb_take ? 4'd1 : 4'd0)) == 4'd0) &&
                ((r_ack_left - (l2_resp_rvalid ? 4'd1 : 4'd0)) == 4'd0)) begin
                mstate <= WS_IDLE;
            end
        end

        WS_L2_W: begin
            if (l2_resp_wdone)
                mstate <= WS_IDLE;
        end

        WS_IO: begin
            if (io_we_q ? io_write_done : io_read_done) begin
                io_read_do  <= 1'b0;
                io_write_do <= 1'b0;
                mstate      <= WS_IDLE;
            end
        end

        WS_INTA: begin
            mstate <= WS_IDLE;
        end

        default: mstate <= WS_IDLE;
        endcase
    end
end

// -------------------------------------------------------------------------
// Peripherals: COM1 UART, 8254 PIT, 8259A PIC, SD Card Mailbox (0x2F0..0x2F8)
// -------------------------------------------------------------------------
wire        uart_tx_empty, uart_rx_full, uart_irq, uart_act;
wire        uart_tx_valid = ~uart_tx_empty;
wire        uart_rx_ready = ~uart_rx_full;
wire [7:0]  uart_tx_data, uart_cpu_rdata;
wire [11:0] uart_tx_count;
wire [8:0]  uart_rx_count;
reg         uart_tx_pop, uart_rx_push;
reg  [7:0]  uart_rx_push_data;

reg         io_read_wait;
wire        io_is_uart = (io_read_do || io_write_do) && (io_read_do ? (io_read_address[15:3] == 13'h07F) : (io_write_address[15:3] == 13'h07F)); // 0x3F8..0x3FF
wire        io_is_pit  = (io_read_do || io_write_do) && (io_read_do ? (io_read_address[15:2] == 14'h0010) : (io_write_address[15:2] == 14'h0010)); // 0x40..0x43
wire        io_is_pic  = (io_read_do || io_write_do) && (io_read_do ? (io_read_address[15:1] == 15'h0010) : (io_write_address[15:1] == 15'h0010)); // 0x20..0x21

uart_16550_bridge u_uart (
    .clk          (clk),
    .rst_n        (sys_rst_n),
    .io_cs        (io_is_uart),
    .io_addr      (io_read_do ? io_read_address[2:0] : io_write_address[2:0]),
    .io_wr        (io_write_do && io_is_uart && !io_write_done),
    .io_rd        (io_read_do  && io_is_uart && !io_read_done && !io_read_wait),
    .io_wdata     (io_write_data[7:0]),
    .io_rdata     (uart_cpu_rdata),
    .irq          (uart_irq),
    .fifo_clr     (ctrl_fifo_clr),
    .tx_pop       (uart_tx_pop),
    .tx_pop_data  (uart_tx_data),
    .tx_pop_valid (),
    .tx_empty     (uart_tx_empty),
    .tx_count     (uart_tx_count),
    .rx_push      (uart_rx_push),
    .rx_push_data (uart_rx_push_data),
    .rx_full      (uart_rx_full),
    .rx_count     (uart_rx_count),
    .uart_act     (uart_act)
);

wire [7:0] pit_rdata;
wire       pit_out0;
pit_8254 u_pit (
    .clk      (clk),
    .rst_n    (sys_rst_n),
    .io_cs    (io_is_pit),
    .io_addr  (io_read_do ? io_read_address[1:0] : io_write_address[1:0]),
    .io_wr    (io_write_do && io_is_pit && !io_write_done),
    .io_rd    (io_read_do  && io_is_pit && !io_read_done && !io_read_wait),
    .io_wdata (io_write_data[7:0]),
    .io_rdata (pit_rdata),
    .irq0     (pit_out0)
);

wire [7:0] pic_rdata;
pic_8259 u_pic (
    .clk      (clk),
    .rst_n    (sys_rst_n),
    .io_cs    (io_is_pic),
    .io_addr  (io_read_do ? io_read_address[0] : io_write_address[0]),
    .io_wr    (io_write_do && io_is_pic && !io_write_done),
    .io_rd    (io_read_do  && io_is_pic && !io_read_done && !io_read_wait),
    .io_wdata (io_write_data[7:0]),
    .io_rdata (pic_rdata),
    .irq_in   ({3'b0, uart_irq, 3'b0, pit_out0}),
    .intr     (pic_intr),
    .inta     (cpu_inta),
    .inta_vec (pic_inta_vec)
);

// SD Card DMA Mailbox (486 I/O 0x2F0..0x2F8 <-> ARM PS SD0)
reg [31:0] sd_lba;
reg [31:0] sd_buf_addr;
reg        sd_req_pending;
reg        sd_req_wr;
reg        sd_err;
reg        sd_present;
reg        axi_sd_done_pulse;

always @(posedge clk) begin
    if (!sys_rst_n) begin
        io_read_done   <= 1'b0;
        io_read_wait   <= 1'b0;
        io_read_data   <= 32'd0;
        io_write_done  <= 1'b0;
        post_code      <= 8'd0;
        a20_gate       <= 1'b1; // Default A20 enabled for 128 MB RAM
        sd_lba         <= 32'd0;
        sd_buf_addr    <= 32'd0;
        sd_req_pending <= 1'b0;
        sd_req_wr      <= 1'b0;
        cycle_cnt      <= 32'd0;
        uart_tx_cycle_latch <= 32'd0;
    end else begin
        cycle_cnt     <= cycle_cnt + 32'd1;
        io_read_done  <= 1'b0;
        io_write_done <= 1'b0;

        if (io_read_wait) begin
            io_read_wait <= 1'b0;
            io_read_done <= 1'b1;
            if (io_is_uart)      io_read_data <= {24'd0, uart_cpu_rdata};
            else if (io_is_pit)  io_read_data <= {24'd0, pit_rdata};
            else if (io_is_pic)  io_read_data <= {24'd0, pic_rdata};
            else                 io_read_data <= 32'hFFFF_FFFF;
        end else if (io_read_do && !io_read_done) begin
            if (io_is_uart || io_is_pit || io_is_pic) begin
                io_read_wait <= 1'b1; // Wait 1 cycle for registered peripheral io_rdata
            end else begin
                io_read_done <= 1'b1;
                if (io_read_address == 16'h0080)      io_read_data <= {24'd0, post_code};
                else if (io_read_address == 16'h0092) io_read_data <= {30'd0, a20_gate, 1'b0};
                else if (io_read_address == 16'h02F0) io_read_data <= sd_lba;
                else if (io_read_address == 16'h02F4) io_read_data <= sd_buf_addr;
                else if (io_read_address == 16'h02F8) io_read_data <= {24'd0, sd_present, 5'd0, sd_err, sd_req_pending};
                else                                  io_read_data <= 32'hFFFF_FFFF;
            end
        end

        if (io_write_do && !io_write_done) begin
            io_write_done <= 1'b1;
            if (io_is_uart && io_write_address == 16'h03F8) uart_tx_cycle_latch <= cycle_cnt;
            if (io_write_address == 16'h0080)      post_code   <= io_write_data[7:0];
            else if (io_write_address == 16'h0092) a20_gate    <= io_write_data[1];
            else if (io_write_address == 16'h02F0) sd_lba      <= io_write_data;
            else if (io_write_address == 16'h02F4) sd_buf_addr <= io_write_data;
            else if (io_write_address == 16'h02F8) begin
                if (io_write_data[1:0] == 2'd1) begin sd_req_wr <= 1'b0; sd_req_pending <= 1'b1; end
                if (io_write_data[1:0] == 2'd2) begin sd_req_wr <= 1'b1; sd_req_pending <= 1'b1; end
            end
        end

        // ARM clears sd_req_pending via S_AXI 0x40
        if (axi_sd_done_pulse) begin
            sd_req_pending <= 1'b0;
        end
    end
end

// LED activity stretchers
reg [19:0] fpu_led_cnt, io_led_cnt;
always @(posedge clk) begin
    if (!sys_rst_n) begin
        fpu_led_cnt <= 20'd0;
        io_led_cnt  <= 20'd0;
    end else begin
        if (fpu_busy) fpu_led_cnt <= 20'hFFFFF;
        else if (fpu_led_cnt != 20'd0) fpu_led_cnt <= fpu_led_cnt - 20'd1;

        if ((io_write_do && io_is_uart) || sd_req_pending) io_led_cnt <= 20'hFFFFF;
        else if (io_led_cnt != 20'd0) io_led_cnt <= io_led_cnt - 20'd1;
    end
end
assign pl_led1 = ~(post_code == 8'hAA);
assign pl_led2 = ~(fpu_led_cnt != 20'd0);
assign pl_led3 = ~(io_led_cnt != 20'd0);

// -------------------------------------------------------------------------
// AXI4-Lite Slave (0x43C0_0000: Regs, 0x43C1_0000: 64 KB Writable BIOS ROM)
// -------------------------------------------------------------------------
reg        aw_en, axi_awready, axi_wready, axi_arready;
reg        axi_rom_rd_pend;

assign S_AXI_AWREADY = axi_awready;
assign S_AXI_WREADY  = axi_wready;
assign S_AXI_ARREADY = axi_arready;

always @(posedge clk) begin
    if (!rst_n) begin
        aw_en             <= 1'b1;
        axi_awready       <= 1'b0;
        axi_wready        <= 1'b0;
        S_AXI_BVALID      <= 1'b0;
        S_AXI_BRESP       <= 2'b00;
        ctrl_soft_reset   <= 1'b0;
        ctrl_fifo_clr     <= 1'b0;
        uart_rx_push      <= 1'b0;
        uart_rx_push_data <= 8'd0;
        rom_axi_we        <= 1'b0;
        rom_axi_waddr     <= 14'd0;
        rom_axi_wdata     <= 32'd0;
        rom_axi_wstrb     <= 4'd0;
        axi_sd_done_pulse <= 1'b0;
        sd_err            <= 1'b0;
        sd_present        <= 1'b0;
    end else begin
        ctrl_fifo_clr     <= 1'b0;
        uart_rx_push      <= 1'b0;
        rom_axi_we        <= 1'b0;
        axi_sd_done_pulse <= 1'b0;

        if (!axi_awready && S_AXI_AWVALID && S_AXI_WVALID && aw_en) begin
            axi_awready <= 1'b1;
            axi_wready  <= 1'b1;
            aw_en       <= 1'b0;

            if (S_AXI_AWADDR[16]) begin
                // Direct write to 64 KB BIOS ROM BRAM (0x43C1_0000..0x43C1_FFFF)
                rom_axi_we    <= 1'b1;
                rom_axi_waddr <= S_AXI_AWADDR[15:2];
                rom_axi_wdata <= S_AXI_WDATA;
                rom_axi_wstrb <= S_AXI_WSTRB;
            end else begin
                case (S_AXI_AWADDR[7:2])
                    6'h02: begin // 0x08: UART RX_PUSH
                        uart_rx_push      <= 1'b1;
                        uart_rx_push_data <= S_AXI_WDATA[7:0];
                    end
                    6'h03: begin // 0x0C: CTRL
                        ctrl_soft_reset <= S_AXI_WDATA[0];
                        ctrl_fifo_clr   <= S_AXI_WDATA[2];
                    end
                    6'h10: begin // 0x40: SD_CTRL (ARM response)
                        if (S_AXI_WDATA[0]) axi_sd_done_pulse <= 1'b1;
                        sd_err     <= S_AXI_WDATA[1];
                        sd_present <= S_AXI_WDATA[7];
                    end
                    default: ;
                endcase
            end
        end else begin
            axi_awready <= 1'b0;
            axi_wready  <= 1'b0;
            if (S_AXI_BVALID && S_AXI_BREADY) aw_en <= 1'b1;
        end

        if (axi_awready && S_AXI_AWVALID && axi_wready && S_AXI_WVALID && !S_AXI_BVALID) begin
            S_AXI_BVALID <= 1'b1;
            S_AXI_BRESP  <= 2'b00;
        end else if (S_AXI_BVALID && S_AXI_BREADY) begin
            S_AXI_BVALID <= 1'b0;
        end
    end
end

always @(posedge clk) begin
    if (!rst_n) begin
        axi_arready     <= 1'b0;
        S_AXI_RVALID    <= 1'b0;
        S_AXI_RRESP     <= 2'b00;
        S_AXI_RDATA     <= 32'd0;
        uart_tx_pop     <= 1'b0;
        axi_rom_rd_pend <= 1'b0;
        rom_axi_raddr   <= 14'd0;
    end else begin
        uart_tx_pop <= 1'b0;
        if (!axi_arready && S_AXI_ARVALID && !S_AXI_RVALID && !axi_rom_rd_pend) begin
            axi_arready <= 1'b1;
            if (S_AXI_ARADDR[16]) begin
                rom_axi_raddr   <= S_AXI_ARADDR[15:2];
                axi_rom_rd_pend <= 1'b1;
            end else begin
                S_AXI_RVALID <= 1'b1;
                S_AXI_RRESP  <= 2'b00;
                case (S_AXI_ARADDR[7:2])
                    6'h00: S_AXI_RDATA <= {post_code, 8'd0, 8'd0, 4'd0, fpu_busy, cpu_halted, uart_rx_ready, uart_tx_valid};
                    6'h01: begin S_AXI_RDATA <= {24'd0, uart_tx_data}; uart_tx_pop <= uart_tx_valid; end
                    6'h03: S_AXI_RDATA <= {29'd0, 1'b0, 1'b0, ctrl_soft_reset};
                    6'h04: S_AXI_RDATA <= {4'd0, uart_tx_count, 7'd0, uart_rx_count};
                    6'h08: S_AXI_RDATA <= {dbg_cw, dbg_sw};
                    6'h09: S_AXI_RDATA <= {16'h4860, dbg_tw};
                    6'h0A: S_AXI_RDATA <= cycle_cnt;
                    6'h0B: S_AXI_RDATA <= 32'h8048_6087; // v2.0 i486 + 8087 SoC ID!
                    6'h0C: S_AXI_RDATA <= uart_tx_cycle_latch; // Hardware-latched cycle_cnt on UART TX write (zero JTAG jitter)
                    6'h10: S_AXI_RDATA <= {24'd0, sd_present, 4'd0, sd_err, sd_req_wr, sd_req_pending};
                    6'h11: S_AXI_RDATA <= sd_lba;
                    6'h12: S_AXI_RDATA <= {5'b00001, sd_buf_addr[26:0]}; // Ready-to-use DDR3 physical addr!
                    default: S_AXI_RDATA <= 32'd0;
                endcase
            end
        end else begin
            axi_arready <= 1'b0;
            if (axi_rom_rd_pend) begin
                axi_rom_rd_pend <= 1'b0;
                S_AXI_RVALID    <= 1'b1;
                S_AXI_RRESP     <= 2'b00;
                S_AXI_RDATA     <= rom_axi_rdata;
            end else if (S_AXI_RVALID && S_AXI_RREADY) begin
                S_AXI_RVALID <= 1'b0;
            end
        end
    end
end

endmodule
