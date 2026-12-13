// i486_soc_axi.v - Mizar Z7 (XC7Z020) v2.0 SoC:
//   - ao486 32-bit 80486 CPU Core (real + protected + paging, L1 I-cache)
//   - Slimmed 80-bit Hardware IEEE-754 x87 FPU (4 DSP48E1 + BRAM CORDIC/BKM)
//   - 128 MB Linear RAM via AXI3 Master (M_AXI_MEM -> Zynq S_AXI_HP0 @ DDR3 0x0800_0000)
//   - 64 KB BIOS ROM BRAM (loaded from SD card via ARM S_AXI 0x43C1_0000, fallback default)
//   - HDMI 640x480@60Hz TMDS 80x25 Color Text (B800:0000)
//   - SD Card DMA Mailbox (486 I/O 0x2F0..0x2F8 <-> ARM PS SD0)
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

reg  [13:0] rom_cpu_addr;
reg  [31:0] rom_cpu_rdata;
always @(posedge clk) begin
    rom_cpu_rdata <= {rom_hi[rom_cpu_addr], rom_lo[rom_cpu_addr]};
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
// ao486 32-bit 80486 CPU Core + Slimmed 80-bit x87 FPU
// -------------------------------------------------------------------------
wire [29:0] avm_address;
wire [31:0] avm_writedata;
wire [3:0]  avm_byteenable;
wire [3:0]  avm_burstcount;
wire        avm_write;
wire        avm_read;
reg         avm_waitrequest;
reg         avm_readdatavalid;
reg  [31:0] avm_readdata;

wire        io_read_do;
wire [15:0] io_read_address;
wire [2:0]  io_read_length;
reg  [31:0] io_read_data;
reg         io_read_done;

wire        io_write_do;
wire [15:0] io_write_address;
wire [2:0]  io_write_length;
wire [31:0] io_write_data;
reg         io_write_done;

wire        pic_intr;
wire [7:0]  pic_inta_vec;
wire        cpu_inta;

wire [15:0] dbg_cw, dbg_sw, dbg_tw;
wire        fpu_busy, fpu_mem_active, fpu_int;
wire        fpu_cmd_valid;
wire [2:0]  fpu_opcode;
wire [7:0]  fpu_modrm;
wire [31:0] fpu_ea;
wire        fpu_has_mem;

reg        fpu_cmd_pend;
reg        fpu_cmd_has_mem_r;
ao486 u_cpu (
    .clk               (clk),
    .rst_n             (sys_rst_n),
    .a20_enable        (a20_gate),
    .cache_disable     (1'b0),

    .interrupt_do      (pic_intr),
    .interrupt_vector  (pic_inta_vec),
    .interrupt_done    (cpu_inta),

    .avm_address       (avm_address),
    .avm_writedata     (avm_writedata),
    .avm_byteenable    (avm_byteenable),
    .avm_burstcount    (avm_burstcount),
    .avm_write         (avm_write),
    .avm_read          (avm_read),
    .avm_waitrequest   (avm_waitrequest),
    .avm_readdatavalid (avm_readdatavalid),
    .avm_readdata      (avm_readdata),

    .dma_address       (24'd0),
    .dma_16bit         (1'b0),
    .dma_write         (1'b0),
    .dma_writedata     (16'd0),
    .dma_read          (1'b0),
    .dma_readdata      (),
    .dma_readdatavalid (),
    .dma_waitrequest   (),

    .io_read_do        (io_read_do),
    .io_read_address   (io_read_address),
    .io_read_length    (io_read_length),
    .io_read_data      (io_read_data),
    .io_read_done      (io_read_done),

    .io_write_do       (io_write_do),
    .io_write_address  (io_write_address),
    .io_write_length   (io_write_length),
    .io_write_data     (io_write_data),
    .io_write_done     (io_write_done),

    .fpu_slot_free     (!fpu_cmd_pend && !fpu_int),
    .fpu_status        (dbg_sw),
    .fpu_busy          (fpu_busy | fpu_cmd_pend),
    .fpu_mem_active    (fpu_mem_active | (fpu_cmd_pend & fpu_cmd_has_mem_r)),
    .fpu_cmd_valid     (fpu_cmd_valid),
    .fpu_opcode        (fpu_opcode),
    .fpu_modrm         (fpu_modrm),
    .fpu_ea            (fpu_ea),
    .fpu_has_mem       (fpu_has_mem)
);

// Synchronous divide-by-2 clock for 80-bit x87 FPU (80 MHz / 2 = 40 MHz, 25 ns period)
// Keep the divider running during reset. All x87 units sample reset
// synchronously, so gating off every reset edge leaves state undefined.
reg fpu_div_bit = 1'b0;
always @(posedge clk) fpu_div_bit <= ~fpu_div_bit;
wire fpu_ce = fpu_div_bit;
wire fpu_clk;
`ifdef SIMULATION
reg fpu_ce_lat = 1'b0;
always @(negedge clk) fpu_ce_lat <= fpu_ce;
assign fpu_clk = clk & fpu_ce_lat;
`else
BUFGCE u_fpu_bufgce (
    .I  (clk),
    .CE (fpu_ce),
    .O  (fpu_clk)
);
`endif

// Synchronous 80 MHz -> 40 MHz FPU command & memory handshake bridge
reg [2:0]  fpu_cmd_op_r;
reg [7:0]  fpu_cmd_modrm_r;
reg [27:0] fpu_cmd_ea_r;

wire        fpu_mem_req;
wire        fpu_mem_we;
wire [27:0] fpu_mem_addr;
wire [15:0] fpu_mem_wdata;
wire        fpu_mem_word;
reg  [15:0] fpu_mem_rdata;
reg         fpu_mem_ready;
reg         fpu_mem_done_hold;
reg  [15:0] fpu_mem_rdata_hold;

reg        fpu_cmd_sampled;
reg        fpu_mem_sampled;

always @(posedge clk) begin
    if (!sys_rst_n) begin
        fpu_cmd_pend       <= 1'b0;
        fpu_cmd_sampled    <= 1'b0;
        fpu_cmd_op_r       <= 3'd0;
        fpu_cmd_modrm_r    <= 8'd0;
        fpu_cmd_ea_r       <= 28'd0;
        fpu_cmd_has_mem_r  <= 1'b0;
        fpu_mem_done_hold  <= 1'b0;
        fpu_mem_sampled    <= 1'b0;
        fpu_mem_rdata_hold <= 16'd0;
    end else begin
        // Record what u_fpu is sampling on the fpu_clk rising edge
        if (fpu_ce) begin
            fpu_cmd_sampled <= fpu_cmd_pend && !fpu_busy;
            fpu_mem_sampled <= fpu_mem_done_hold;
        end else begin
            fpu_cmd_sampled <= 1'b0;
            fpu_mem_sampled <= 1'b0;
        end

        if (fpu_cmd_valid) begin
            fpu_cmd_pend      <= 1'b1;
            fpu_cmd_op_r      <= fpu_opcode;
            fpu_cmd_modrm_r   <= fpu_modrm;
            fpu_cmd_ea_r      <= fpu_ea[27:0];
            fpu_cmd_has_mem_r <= fpu_has_mem;
        end else if (fpu_cmd_sampled) begin
            fpu_cmd_pend <= 1'b0; // Cleared 1 full 80 MHz cycle AFTER fpu_clk rising edge!
        end

        if (fpu_mem_ready) begin
            fpu_mem_done_hold  <= 1'b1;
            fpu_mem_rdata_hold <= fpu_mem_rdata;
        end else if (fpu_mem_sampled) begin
            fpu_mem_done_hold  <= 1'b0;
        end
    end
end


wire [79:0] dbg_st0;

i8087_fpu #(
    .ADDR_W (28)
) u_fpu (
    .clk            (fpu_clk),
    .rst_n          (sys_rst_n),
    .cmd_valid      (fpu_cmd_pend && !fpu_busy),
    .cmd_opcode     (fpu_cmd_op_r),
    .cmd_modrm      (fpu_cmd_modrm_r),
    .cmd_ea         (fpu_cmd_ea_r),
    .cmd_has_mem    (fpu_cmd_has_mem_r),
    .fpu_busy       (fpu_busy),
    .fpu_mem_active (fpu_mem_active),
    .fpu_int        (fpu_int),
    .mem_req        (fpu_mem_req),
    .mem_we         (fpu_mem_we),
    .mem_addr       (fpu_mem_addr),
    .mem_wdata      (fpu_mem_wdata),
    .mem_word       (fpu_mem_word),
    .mem_rdata      (fpu_mem_rdata_hold),
    .mem_ready      (fpu_mem_done_hold),
    .dbg_cw         (dbg_cw),
    .dbg_sw         (dbg_sw),
    .dbg_tw         (dbg_tw),
    .dbg_st0        (dbg_st0)
);

// -------------------------------------------------------------------------
// Memory Crossbar + AXI4 Master (128 MB DDR3 @ 0x0800_0000 + ROM + VRAM)
// -------------------------------------------------------------------------
localparam [3:0]
    MS_IDLE      = 4'd0,
    MS_ROM_RD    = 4'd1,
    MS_VRAM_RD   = 4'd2,
    MS_ROM_PRE   = 4'd3,
    MS_AXI_R     = 4'd4,
    MS_VRAM_PRE  = 4'd5,
    MS_FPU_RD_PRE= 4'd6,
    MS_AXI_B     = 4'd7,
    MS_FPU_RD_W  = 4'd8,
    MS_FPU_RD_HI = 4'd9,
    MS_FPU_WR_HI = 4'd10,
    MS_FPU_AXI_R = 4'd11,
    MS_FPU_AXI_W = 4'd12,
    MS_FPU_AXI_B = 4'd13,
    MS_DUMMY_RD  = 4'd14;

reg [3:0]  mstate;
reg [3:0]  burst_rem;
reg [31:0] cur_baddr;
reg [31:0] cur_wdata;
reg [3:0]  cur_wstrb;
reg        fpu_second_byte;
reg [7:0]  fpu_lo_byte;

wire [31:0] cpu_baddr = {avm_address, 2'b00};
wire cpu_is_rom  = (cpu_baddr[31:16] == 16'h000F) || (cpu_baddr[31:16] == 16'hFFFF);
wire cpu_is_vram = (cpu_baddr[31:12] == 20'h000B8);
wire cpu_is_ddr  = (cpu_baddr[31:27] == 5'd0) && !cpu_is_rom && !cpu_is_vram;

wire fpu_is_rom  = (fpu_mem_addr[27:16] == 12'h00F);
wire fpu_is_vram = (fpu_mem_addr[27:12] == 16'h00B8);
wire fpu_is_ddr  = (fpu_mem_addr[27] == 1'b0) && !fpu_is_rom && !fpu_is_vram;

wire fpu_req_active = fpu_mem_req && !fpu_mem_ready && !fpu_mem_done_hold;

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

// Combinational avm_waitrequest: accept CPU request only in MS_IDLE when FPU is idle and L2 is ready
always @(*) begin
    avm_waitrequest = 1'b1;
    if (mstate == MS_IDLE && !fpu_req_active && !fpu_mem_active && !(fpu_cmd_pend && fpu_cmd_has_mem_r)) begin
        // Never send the combinational TLB physical address back to
        // the L1 tag RAM enable through ROM/VRAM address classification.
        if (l2_req_ready)
            avm_waitrequest = 1'b0;
    end
end

always @(posedge clk) begin
    if (!sys_rst_n) begin
        mstate            <= MS_IDLE;
        avm_readdatavalid <= 1'b0;
        avm_readdata      <= 32'd0;
        fpu_mem_ready     <= 1'b0;
        fpu_mem_rdata     <= 16'd0;
        vram_we           <= 4'd0;
        vram_addr         <= 10'd0;
        vram_wdata        <= 32'd0;
        rom_cpu_addr      <= 14'd0;
        l2_req_valid      <= 1'b0;
        l2_req_we         <= 1'b0;
        l2_req_addr       <= 25'd0;
        l2_req_len        <= 4'd1;
        l2_req_wdata      <= 32'd0;
        l2_req_wstrb      <= 4'd0;
        burst_rem         <= 4'd0;
        cur_baddr         <= 32'd0;
        cur_wdata         <= 32'd0;
        cur_wstrb         <= 4'd0;
        fpu_second_byte   <= 1'b0;
        fpu_lo_byte       <= 8'd0;
    end else begin
        avm_readdatavalid <= 1'b0;
        fpu_mem_ready     <= 1'b0;
        vram_we           <= 4'd0;
        if (l2_req_valid && l2_req_ready) l2_req_valid <= 1'b0;

        case (mstate)
        MS_IDLE: begin
            if (fpu_req_active) begin
                fpu_second_byte <= 1'b0;
                if (fpu_mem_we) begin
                    if (fpu_is_vram) begin
                        vram_addr <= fpu_mem_addr[11:2];
                        case (fpu_mem_addr[1:0])
                            2'd0: begin vram_wdata <= {16'd0, fpu_mem_wdata}; vram_we <= fpu_mem_word ? 4'b0011 : 4'b0001; end
                            2'd1: begin vram_wdata <= {8'd0, fpu_mem_wdata, 8'd0}; vram_we <= fpu_mem_word ? 4'b0110 : 4'b0010; end
                            2'd2: begin vram_wdata <= {fpu_mem_wdata, 16'd0}; vram_we <= fpu_mem_word ? 4'b1100 : 4'b0100; end
                            2'd3: begin vram_wdata <= {fpu_mem_wdata[7:0], 24'd0}; vram_we <= 4'b1000; end
                        endcase
                        if (fpu_mem_word && fpu_mem_addr[1:0] == 2'd3) begin
                            fpu_second_byte <= 1'b1;
                            mstate          <= MS_FPU_WR_HI;
                        end else begin
                            fpu_mem_ready <= 1'b1;
                        end
                    end else if (fpu_is_ddr) begin
                        if (l2_req_ready) begin
                            l2_req_valid <= 1'b1;
                            l2_req_we    <= 1'b1;
                            l2_req_addr  <= fpu_mem_addr[26:2];
                            l2_req_len   <= 4'd1;
                            case (fpu_mem_addr[1:0])
                                2'd0: begin l2_req_wdata <= {16'd0, fpu_mem_wdata}; l2_req_wstrb <= fpu_mem_word ? 4'b0011 : 4'b0001; end
                                2'd1: begin l2_req_wdata <= {8'd0, fpu_mem_wdata, 8'd0}; l2_req_wstrb <= fpu_mem_word ? 4'b0110 : 4'b0010; end
                                2'd2: begin l2_req_wdata <= {fpu_mem_wdata, 16'd0}; l2_req_wstrb <= fpu_mem_word ? 4'b1100 : 4'b0100; end
                                2'd3: begin l2_req_wdata <= {fpu_mem_wdata[7:0], 24'd0}; l2_req_wstrb <= 4'b1000; end
                            endcase
                            fpu_second_byte <= (fpu_mem_word && fpu_mem_addr[1:0] == 2'd3);
                            mstate          <= MS_FPU_AXI_W;
                        end
                    end else begin
                        fpu_mem_ready <= 1'b1;
                    end
                end else begin
                    // FPU Read
                    if (fpu_is_rom) begin
                        rom_cpu_addr    <= fpu_mem_addr[15:2];
                        fpu_second_byte <= (fpu_mem_word && fpu_mem_addr[1:0] == 2'd3);
                        mstate          <= MS_FPU_RD_PRE;
                    end else if (fpu_is_vram) begin
                        vram_addr       <= fpu_mem_addr[11:2];
                        fpu_second_byte <= (fpu_mem_word && fpu_mem_addr[1:0] == 2'd3);
                        mstate          <= MS_FPU_RD_PRE;
                    end else if (fpu_is_ddr) begin
                        if (l2_req_ready) begin
                            l2_req_valid    <= 1'b1;
                            l2_req_we       <= 1'b0;
                            l2_req_addr     <= fpu_mem_addr[26:2];
                            l2_req_len      <= 4'd1;
                            fpu_second_byte <= (fpu_mem_word && fpu_mem_addr[1:0] == 2'd3);
                            mstate          <= MS_FPU_AXI_R;
                        end
                    end else begin
                        fpu_mem_rdata <= 16'hFFFF;
                        fpu_mem_ready <= 1'b1;
                    end
                end
            end else if (avm_read && !avm_waitrequest) begin
                cur_baddr <= cpu_baddr;
                burst_rem <= (avm_burstcount == 4'd0) ? 4'd1 : avm_burstcount;
                if (cpu_is_rom) begin
                    rom_cpu_addr <= cpu_baddr[15:2];
                    mstate       <= MS_ROM_PRE;
                end else if (cpu_is_vram) begin
                    vram_addr <= cpu_baddr[11:2];
                    mstate    <= MS_VRAM_PRE;
                end else if (cpu_is_ddr) begin
                    if (l2_req_ready) begin
                        l2_req_valid <= 1'b1;
                        l2_req_we    <= 1'b0;
                        l2_req_addr  <= cpu_baddr[26:2];
                        l2_req_len   <= (avm_burstcount == 4'd0) ? 4'd1 : avm_burstcount;
                        mstate       <= MS_AXI_R;
                    end
                end else begin
                    mstate <= MS_DUMMY_RD;
                end
            end else if (avm_write && !avm_waitrequest) begin
                if (cpu_is_vram) begin
                    vram_addr  <= cpu_baddr[11:2];
                    vram_wdata <= avm_writedata;
                    vram_we    <= avm_byteenable;
                end else if (cpu_is_ddr) begin
                    if (l2_req_ready) begin
                        l2_req_valid <= 1'b1;
                        l2_req_we    <= 1'b1;
                        l2_req_addr  <= cpu_baddr[26:2];
                        l2_req_len   <= 4'd1;
                        l2_req_wdata <= avm_writedata;
                        l2_req_wstrb <= avm_byteenable;
                        mstate       <= MS_AXI_B;
                    end
                end
            end
        end

        MS_ROM_PRE: begin
            if (burst_rem > 4'd1)
                rom_cpu_addr <= rom_cpu_addr + 14'd1;
            mstate <= MS_ROM_RD;
        end

        MS_VRAM_PRE: begin
            if (burst_rem > 4'd1)
                vram_addr <= vram_addr + 10'd1;
            mstate <= MS_VRAM_RD;
        end

        MS_FPU_RD_PRE: begin
            if (fpu_second_byte) begin
                rom_cpu_addr <= rom_cpu_addr + 14'd1;
                vram_addr    <= vram_addr + 10'd1;
            end
            mstate <= MS_FPU_RD_W;
        end

        MS_ROM_RD: begin
            avm_readdatavalid <= 1'b1;
            avm_readdata      <= rom_cpu_rdata;
            if (burst_rem <= 4'd1) begin
                mstate <= MS_IDLE;
            end else begin
                burst_rem    <= burst_rem - 4'd1;
                rom_cpu_addr <= rom_cpu_addr + 14'd1;
            end
        end

        MS_VRAM_RD: begin
            avm_readdatavalid <= 1'b1;
            avm_readdata      <= vram_rdata;
            if (burst_rem <= 4'd1) begin
                mstate <= MS_IDLE;
            end else begin
                burst_rem <= burst_rem - 4'd1;
                vram_addr <= vram_addr + 10'd1;
            end
        end

        MS_DUMMY_RD: begin
            avm_readdatavalid <= 1'b1;
            avm_readdata      <= 32'hFFFF_FFFF;
            if (burst_rem <= 4'd1) mstate <= MS_IDLE;
            else burst_rem <= burst_rem - 4'd1;
        end

        // --- CPU L2 Read/Write completion ---
        MS_AXI_R: begin
            if (l2_resp_rvalid) begin
                avm_readdatavalid <= 1'b1;
                avm_readdata      <= l2_resp_rdata;
                if (burst_rem <= 4'd1) mstate <= MS_IDLE;
                else burst_rem <= burst_rem - 4'd1;
            end
        end

        MS_AXI_B: begin
            if (l2_resp_wdone) mstate <= MS_IDLE;
        end

        // --- FPU Read/Write completion states ---
        MS_FPU_RD_W: begin : blk_fpu_local_rd
            reg [31:0] w32;
            w32 = fpu_is_rom ? rom_cpu_rdata : vram_rdata;
            if (fpu_second_byte) begin
                fpu_lo_byte  <= w32[31:24];
                rom_cpu_addr <= rom_cpu_addr + 14'd1;
                vram_addr    <= vram_addr + 10'd1;
                mstate       <= MS_FPU_RD_HI;
            end else begin
                case (fpu_mem_addr[1:0])
                    2'd0: fpu_mem_rdata <= fpu_mem_word ? w32[15:0]  : {8'd0, w32[7:0]};
                    2'd1: fpu_mem_rdata <= fpu_mem_word ? w32[23:8]  : {8'd0, w32[15:8]};
                    2'd2: fpu_mem_rdata <= fpu_mem_word ? w32[31:16] : {8'd0, w32[23:16]};
                    2'd3: fpu_mem_rdata <= {8'd0, w32[31:24]};
                endcase
                fpu_mem_ready <= 1'b1;
                mstate        <= MS_IDLE;
            end
        end

        MS_FPU_RD_HI: begin : blk_fpu_local_rd2
            reg [31:0] w32;
            w32 = fpu_is_rom ? rom_cpu_rdata : vram_rdata;
            fpu_mem_rdata <= {w32[7:0], fpu_lo_byte};
            fpu_mem_ready <= 1'b1;
            mstate        <= MS_IDLE;
        end

        MS_FPU_WR_HI: begin
            vram_addr     <= vram_addr + 10'd1;
            vram_wdata    <= {24'd0, fpu_mem_wdata[15:8]};
            vram_we       <= 4'b0001;
            fpu_mem_ready <= 1'b1;
            mstate        <= MS_IDLE;
        end

        MS_FPU_AXI_R: begin
            if (l2_resp_rvalid) begin
                if (fpu_second_byte) begin
                    fpu_lo_byte     <= l2_resp_rdata[31:24];
                    fpu_second_byte <= 1'b0;
                    l2_req_valid    <= 1'b1;
                    l2_req_we       <= 1'b0;
                    l2_req_addr     <= l2_req_addr + 25'd1;
                    l2_req_len      <= 4'd1;
                end else if (fpu_mem_word && fpu_mem_addr[1:0] == 2'd3) begin
                    fpu_mem_rdata <= {l2_resp_rdata[7:0], fpu_lo_byte};
                    fpu_mem_ready <= 1'b1;
                    mstate        <= MS_IDLE;
                end else begin
                    case (fpu_mem_addr[1:0])
                        2'd0: fpu_mem_rdata <= fpu_mem_word ? l2_resp_rdata[15:0]  : {8'd0, l2_resp_rdata[7:0]};
                        2'd1: fpu_mem_rdata <= fpu_mem_word ? l2_resp_rdata[23:8]  : {8'd0, l2_resp_rdata[15:8]};
                        2'd2: fpu_mem_rdata <= fpu_mem_word ? l2_resp_rdata[31:16] : {8'd0, l2_resp_rdata[23:16]};
                        2'd3: fpu_mem_rdata <= {8'd0, l2_resp_rdata[31:24]};
                    endcase
                    fpu_mem_ready <= 1'b1;
                    mstate        <= MS_IDLE;
                end
            end
        end

        MS_FPU_AXI_W: begin
            if (l2_resp_wdone) begin
                if (fpu_second_byte) begin
                    fpu_second_byte <= 1'b0;
                    l2_req_valid    <= 1'b1;
                    l2_req_we       <= 1'b1;
                    l2_req_addr     <= l2_req_addr + 25'd1;
                    l2_req_len      <= 4'd1;
                    l2_req_wdata    <= {24'd0, fpu_mem_wdata[15:8]};
                    l2_req_wstrb    <= 4'b0001;
                end else begin
                    fpu_mem_ready <= 1'b1;
                    mstate        <= MS_IDLE;
                end
            end
        end

        default: mstate <= MS_IDLE;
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
        if (fpu_busy || fpu_cmd_valid) fpu_led_cnt <= 20'hFFFFF;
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
                    6'h00: S_AXI_RDATA <= {post_code, 8'd0, 8'd0, 4'd0, fpu_busy, 1'b0, uart_rx_ready, uart_tx_valid};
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
