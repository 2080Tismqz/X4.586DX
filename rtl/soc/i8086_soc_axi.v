// i8086_soc_axi.v - Mizar Z7 (XC7Z020) i8086 + i8087 SoC with AXI4-Lite Slave
`timescale 1ns/1ps

module i8086_soc_axi #(
    parameter BIOS_HEX_FILE = "bios_rom.hex",
    parameter UCODE_FILE    = "ucode.hex"
) (
    (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 S_AXI_ACLK CLK" *)
    (* X_INTERFACE_PARAMETER = "ASSOCIATED_BUSIF S_AXI, ASSOCIATED_RESET S_AXI_ARESETN, FREQ_HZ 25000000" *)
    input  wire        S_AXI_ACLK,
    (* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 S_AXI_ARESETN RST" *)
    (* X_INTERFACE_PARAMETER = "POLARITY ACTIVE_LOW" *)
    input  wire        S_AXI_ARESETN,

    // AXI4-Lite Slave Interface (0x43C0_0000)
    input  wire [7:0]  S_AXI_AWADDR,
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
    input  wire [7:0]  S_AXI_ARADDR,
    input  wire [2:0]  S_AXI_ARPROT,
    input  wire        S_AXI_ARVALID,
    output wire        S_AXI_ARREADY,
    output reg  [31:0] S_AXI_RDATA,
    output reg  [1:0]  S_AXI_RRESP,
    output reg         S_AXI_RVALID,
    input  wire        S_AXI_RREADY,

    // Mizar Z7 PL I/O
    input  wire        pl_clk_50m,   // H16
    input  wire        pl_key1,      // R19 (active-low reset button)
    output wire        pl_led1,      // G14 (active-low: CPU/POST OK)
    output wire        pl_led2,      // C20 (active-low: FPU activity)
    output wire        pl_led3,      // B20 (active-low: UART activity)
    output wire        pl_led4       // H17 (active-low: 1 Hz heartbeat)
);

wire clk   = S_AXI_ACLK;
wire rst_n = S_AXI_ARESETN;

// -------------------------------------------------------------------------
// PL Heartbeat (50 MHz on H16) & Debounced PL_KEY1 Reset (on S_AXI_ACLK)
// -------------------------------------------------------------------------
reg [25:0] hb_cnt;
always @(posedge pl_clk_50m) begin
    hb_cnt <= hb_cnt + 26'd1;
end
assign pl_led4 = hb_cnt[25]; // ~0.75 Hz blink (active-low)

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
            if (key1_deb_cnt == 20'd500000) // ~10 ms
                key1_reset_req <= 1'b1;
            else
                key1_deb_cnt <= key1_deb_cnt + 20'd1;
        end else begin
            key1_deb_cnt   <= 20'd0;
            key1_reset_req <= 1'b0;
        end
    end
end

// Control registers from AXI
reg        ctrl_soft_reset;
reg        ctrl_halt_req;
reg        ctrl_fifo_clr;
reg [7:0]  post_code;
reg [31:0] cycle_cnt;

wire sys_rst_n = rst_n & ~ctrl_soft_reset & ~key1_reset_req;

// -------------------------------------------------------------------------
// z8086 CPU + i8087 FPU
// -------------------------------------------------------------------------
wire [19:0] cpu_addr;
reg  [15:0] cpu_din;
wire [15:0] cpu_dout;
wire        cpu_wr, cpu_rd, cpu_io, cpu_word, cpu_inta;
reg         cpu_ready;
wire        pic_intr;
wire [7:0]  pic_inta_vec;

wire        fpu_busy, fpu_mem_active, fpu_int;
wire        fpu_cmd_valid;
wire [2:0]  fpu_opcode;
wire [7:0]  fpu_modrm;
wire [19:0] fpu_ea;
wire        fpu_has_mem;

wire [15:0] dbg_cs, dbg_ip, dbg_ax, dbg_bx, dbg_cx, dbg_dx, dbg_sp, dbg_flags;
wire        dbg_halted;
wire [15:0] dbg_cw, dbg_sw, dbg_tw;
wire [79:0] dbg_st0;

z8086 #(
    .POPF_HI_IS_F(1'b1),
    .UCODE_FILE(UCODE_FILE)
) u_cpu (
    .clk            (clk),
    .reset_n        (sys_rst_n & ~ctrl_halt_req),
    .addr           (cpu_addr),
    .din            (cpu_din),
    .dout           (cpu_dout),
    .wr             (cpu_wr),
    .rd             (cpu_rd),
    .io             (cpu_io),
    .word           (cpu_word),
    .ready          (cpu_ready),
    .intr           (pic_intr),
    .nmi            (1'b0),
    .inta           (cpu_inta),
    .fpu_busy       (fpu_busy),
    .fpu_mem_active (fpu_mem_active),
    .fpu_cmd_valid  (fpu_cmd_valid),
    .fpu_opcode     (fpu_opcode),
    .fpu_modrm      (fpu_modrm),
    .fpu_ea         (fpu_ea),
    .fpu_has_mem    (fpu_has_mem),
    .dbg_cs         (dbg_cs),
    .dbg_ip         (dbg_ip),
    .dbg_ax         (dbg_ax),
    .dbg_bx         (dbg_bx),
    .dbg_cx         (dbg_cx),
    .dbg_dx         (dbg_dx),
    .dbg_sp         (dbg_sp),
    .dbg_flags      (dbg_flags),
    .dbg_halted     (dbg_halted)
);

wire        fpu_mem_req, fpu_mem_we, fpu_mem_word;
wire [19:0] fpu_mem_addr;
wire [15:0] fpu_mem_wdata;
reg  [15:0] fpu_mem_rdata;
reg         fpu_mem_ready;

i8087_fpu u_fpu (
    .clk            (clk),
    .rst_n          (sys_rst_n),
    .cmd_valid      (fpu_cmd_valid),
    .cmd_opcode     (fpu_opcode),
    .cmd_modrm      (fpu_modrm),
    .cmd_ea         (fpu_ea),
    .cmd_has_mem    (fpu_has_mem),
    .fpu_busy       (fpu_busy),
    .fpu_mem_active (fpu_mem_active),
    .fpu_int        (fpu_int),
    .mem_req        (fpu_mem_req),
    .mem_we         (fpu_mem_we),
    .mem_addr       (fpu_mem_addr),
    .mem_wdata      (fpu_mem_wdata),
    .mem_word       (fpu_mem_word),
    .mem_rdata      (fpu_mem_rdata),
    .mem_ready      (fpu_mem_ready),
    .dbg_cw         (dbg_cw),
    .dbg_sw         (dbg_sw),
    .dbg_tw         (dbg_tw),
    .dbg_st0        (dbg_st0)
);

// -------------------------------------------------------------------------
// Memory: 256 KB Conventional RAM (0x00000..0x3FFFF) + 64 KB BIOS ROM (0xF0000..0xFFFFF)
// -------------------------------------------------------------------------
(* ram_style = "block" *) reg [7:0]  ram_lo [0:131071];
(* ram_style = "block" *) reg [7:0]  ram_hi [0:131071];
(* ram_style = "block" *) reg [15:0] rom_mem [0:32767];

initial begin
    $readmemh(BIOS_HEX_FILE, rom_mem);
end

// -------------------------------------------------------------------------
// Peripherals: COM1 (0x3F8..0x3FF), PIT (0x40..0x43), PIC (0x20..0x21), POST (0x80)
// -------------------------------------------------------------------------
wire cpu_io_req = (cpu_rd | cpu_wr) & cpu_io;
wire uart_cs = cpu_io_req && (cpu_addr[15:3] == 13'h007F); // 0x3F8..0x3FF
wire pit_cs  = cpu_io_req && (cpu_addr[15:2] == 14'h0010); // 0x040..0x043
wire pic_cs  = cpu_io_req && (cpu_addr[15:1] == 15'h0010); // 0x020..0x021
wire post_cs = cpu_io_req && (cpu_addr[15:0] == 16'h0080); // 0x080

wire [7:0] uart_rdata, pit_rdata, pic_rdata;
wire       uart_irq, pit_irq0, uart_act;

wire       axi_tx_pop;
wire [7:0] axi_tx_data;
wire       axi_tx_valid;
wire       tx_empty;
wire [11:0] tx_count;

reg        axi_rx_push;
reg  [7:0] axi_rx_data;
wire       rx_full;
wire [8:0] rx_count;

uart_16550_bridge u_uart (
    .clk          (clk),
    .rst_n        (sys_rst_n),
    .io_cs        (uart_cs),
    .io_addr      (cpu_addr[2:0]),
    .io_rd        (cpu_rd),
    .io_wr        (cpu_wr),
    .io_wdata     (cpu_dout[7:0]),
    .io_rdata     (uart_rdata),
    .irq          (uart_irq),
    .fifo_clr     (ctrl_fifo_clr),
    .tx_pop       (axi_tx_pop),
    .tx_pop_data  (axi_tx_data),
    .tx_pop_valid (axi_tx_valid),
    .tx_empty     (tx_empty),
    .tx_count     (tx_count),
    .rx_push      (axi_rx_push),
    .rx_push_data (axi_rx_data),
    .rx_full      (rx_full),
    .rx_count     (rx_count),
    .uart_act     (uart_act)
);

pit_8254 u_pit (
    .clk      (clk),
    .rst_n    (sys_rst_n),
    .io_cs    (pit_cs),
    .io_addr  (cpu_addr[1:0]),
    .io_rd    (cpu_rd),
    .io_wr    (cpu_wr),
    .io_wdata (cpu_dout[7:0]),
    .io_rdata (pit_rdata),
    .irq0     (pit_irq0)
);

pic_8259 u_pic (
    .clk      (clk),
    .rst_n    (sys_rst_n),
    .io_cs    (pic_cs),
    .io_addr  (cpu_addr[0]),
    .io_rd    (cpu_rd),
    .io_wr    (cpu_wr),
    .io_wdata (cpu_dout[7:0]),
    .io_rdata (pic_rdata),
    .irq_in   ({3'b000, uart_irq, 3'b000, pit_irq0}),
    .intr     (pic_intr),
    .inta     (cpu_inta),
    .inta_vec (pic_inta_vec)
);

// -------------------------------------------------------------------------
// Unified Bus Arbiter (FPU DMA vs z8086 CPU)
// -------------------------------------------------------------------------
wire fpu_req_active = fpu_mem_req && !fpu_mem_ready;
wire cpu_mem_req    = (cpu_rd | cpu_wr) && !cpu_io;

wire        grant_fpu = fpu_req_active;
wire [19:0] bus_addr  = grant_fpu ? fpu_mem_addr  : cpu_addr;
wire [15:0] bus_wdata = grant_fpu ? fpu_mem_wdata : cpu_dout;
wire        bus_we    = grant_fpu ? fpu_mem_we    : cpu_wr;
wire        bus_word  = grant_fpu ? fpu_mem_word  : cpu_word;
wire        bus_mem_go= grant_fpu ? fpu_req_active : cpu_mem_req;

wire        in_ram = (bus_addr[19:18] == 2'b00); // 0x00000..0x3FFFF (256 KB)
wire        in_rom = (bus_addr[19:16] == 4'hF);  // 0xF0000..0xFFFFF (64 KB)

wire        ram_we_lo = bus_mem_go && bus_we && in_ram && (bus_word || !bus_addr[0]);
wire        ram_we_hi = bus_mem_go && bus_we && in_ram && (bus_word ||  bus_addr[0]);
wire [7:0]  ram_wdata_lo = bus_wdata[7:0];
wire [7:0]  ram_wdata_hi = bus_word ? bus_wdata[15:8] : bus_wdata[7:0];

reg  [7:0]  ram_lo_q, ram_hi_q;
reg  [15:0] rom_q;
reg         lat_grant_fpu;
reg         lat_in_ram, lat_in_rom, lat_addr0, lat_word;
reg         lat_io, lat_inta;
reg         lat_uart_cs, lat_pit_cs, lat_pic_cs, lat_post_cs;
reg         mem_resp_d1;

always @(posedge clk) begin
    if (ram_we_lo) ram_lo[bus_addr[17:1]] <= ram_wdata_lo;
    if (ram_we_hi) ram_hi[bus_addr[17:1]] <= ram_wdata_hi;
    ram_lo_q <= ram_lo[bus_addr[17:1]];
    ram_hi_q <= ram_hi[bus_addr[17:1]];
    rom_q    <= rom_mem[bus_addr[15:1]];
end

// Combinational mux of 1-cycle-delayed read data
reg [15:0] mem_rdata_mux;
always @* begin
    if (lat_in_ram) begin
        if (lat_word) mem_rdata_mux = {ram_hi_q, ram_lo_q};
        else          mem_rdata_mux = lat_addr0 ? {8'd0, ram_hi_q} : {8'd0, ram_lo_q};
    end else if (lat_in_rom) begin
        if (lat_word) mem_rdata_mux = rom_q;
        else          mem_rdata_mux = lat_addr0 ? {8'd0, rom_q[15:8]} : {8'd0, rom_q[7:0]};
    end else begin
        mem_rdata_mux = lat_word ? 16'hFFFF : 16'h00FF;
    end
end

always @* begin
    fpu_mem_rdata = mem_rdata_mux;
    if (lat_inta) begin
        cpu_din = {8'd0, pic_inta_vec};
    end else if (lat_io) begin
        if (lat_uart_cs)      cpu_din = {8'd0, uart_rdata};
        else if (lat_pit_cs)  cpu_din = {8'd0, pit_rdata};
        else if (lat_pic_cs)  cpu_din = {8'd0, pic_rdata};
        else if (lat_post_cs) cpu_din = {8'd0, post_code};
        else                  cpu_din = lat_word ? 16'hFFFF : 16'h00FF;
    end else begin
        cpu_din = mem_rdata_mux;
    end
end

always @(posedge clk) begin
    if (!sys_rst_n) begin
        cpu_ready     <= 1'b0;
        fpu_mem_ready <= 1'b0;
        mem_resp_d1   <= 1'b0;
        lat_grant_fpu <= 1'b0;
        lat_in_ram    <= 1'b0;
        lat_in_rom    <= 1'b0;
        lat_addr0     <= 1'b0;
        lat_word      <= 1'b0;
        lat_io        <= 1'b0;
        lat_inta      <= 1'b0;
        lat_uart_cs   <= 1'b0;
        lat_pit_cs    <= 1'b0;
        lat_pic_cs    <= 1'b0;
        lat_post_cs   <= 1'b0;
        post_code     <= 8'h00;
        cycle_cnt     <= 32'd0;
    end else begin
        if (!dbg_halted) cycle_cnt <= cycle_cnt + 32'd1;

        cpu_ready     <= 1'b0;
        fpu_mem_ready <= 1'b0;

        if (post_cs && cpu_wr)
            post_code <= cpu_dout[7:0];

        if (fpu_req_active) begin
            fpu_mem_ready <= 1'b1;
            lat_in_ram    <= in_ram;
            lat_in_rom    <= in_rom;
            lat_addr0     <= fpu_mem_addr[0];
            lat_word      <= fpu_mem_word;
            lat_io        <= 1'b0;
            lat_inta      <= 1'b0;
        end else if (cpu_rd | cpu_wr | cpu_inta) begin
            cpu_ready   <= 1'b1;
            lat_in_ram  <= in_ram;
            lat_in_rom  <= in_rom;
            lat_addr0   <= cpu_addr[0];
            lat_word    <= cpu_word;
            lat_io      <= cpu_io;
            lat_inta    <= cpu_inta;
            lat_uart_cs <= uart_cs;
            lat_pit_cs  <= pit_cs;
            lat_pic_cs  <= pic_cs;
            lat_post_cs <= post_cs;
        end
    end
end

// -------------------------------------------------------------------------
// Activity LED Stretchers (active-low on Mizar Z7)
// -------------------------------------------------------------------------
reg [21:0] fpu_led_cnt;
reg [21:0] uart_led_cnt;
always @(posedge clk) begin
    if (!sys_rst_n) begin
        fpu_led_cnt  <= 22'd0;
        uart_led_cnt <= 22'd0;
    end else begin
        if (fpu_busy)       fpu_led_cnt  <= 22'h3FFFFF;
        else if (|fpu_led_cnt)  fpu_led_cnt  <= fpu_led_cnt - 22'd1;

        if (uart_act)       uart_led_cnt <= 22'h3FFFFF;
        else if (|uart_led_cnt) uart_led_cnt <= uart_led_cnt - 22'd1;
    end
end

assign pl_led1 = ~(post_code == 8'hAA); // ON when POST passes (0xAA)
assign pl_led2 = ~(|fpu_led_cnt);       // ON during/after FPU activity
assign pl_led3 = ~(|uart_led_cnt);      // ON during/after UART activity

// -------------------------------------------------------------------------
// AXI4-Lite Slave Logic (0x43C0_0000)
// -------------------------------------------------------------------------
reg        aw_lat;
reg [7:0]  aw_addr_lat;
reg        w_lat;
reg [31:0] w_data_lat;
reg [3:0]  w_strb_lat;

assign S_AXI_AWREADY = ~aw_lat && ~S_AXI_BVALID;
assign S_AXI_WREADY  = ~w_lat  && ~S_AXI_BVALID;

wire aw_hs = S_AXI_AWVALID && S_AXI_AWREADY;
wire w_hs  = S_AXI_WVALID  && S_AXI_WREADY;
wire wr_go = (aw_lat || aw_hs) && (w_lat || w_hs) && !S_AXI_BVALID;

wire [7:0]  eff_awaddr = aw_lat ? aw_addr_lat : S_AXI_AWADDR;
wire [31:0] eff_wdata  = w_lat  ? w_data_lat  : S_AXI_WDATA;

reg        ar_pending;
reg [5:0]  ar_word_addr;

assign S_AXI_ARREADY = ~S_AXI_RVALID && ~ar_pending;
wire ar_hs = S_AXI_ARVALID && S_AXI_ARREADY;
assign axi_tx_pop = ar_hs && (S_AXI_ARADDR[7:2] == 6'h01);

wire [7:0] tx_cnt_sat = (tx_count > 12'd255) ? 8'd255 : tx_count[7:0];
wire [7:0] rx_cnt_sat = (rx_count > 9'd255)  ? 8'd255 : rx_count[7:0];

always @(posedge clk) begin
    if (!rst_n) begin
        aw_lat          <= 1'b0;
        aw_addr_lat     <= 8'd0;
        w_lat           <= 1'b0;
        w_data_lat      <= 32'd0;
        w_strb_lat      <= 4'd0;
        S_AXI_BVALID    <= 1'b0;
        S_AXI_BRESP     <= 2'b00;
        ar_pending      <= 1'b0;
        ar_word_addr    <= 6'd0;
        S_AXI_RVALID    <= 1'b0;
        S_AXI_RRESP     <= 2'b00;
        S_AXI_RDATA     <= 32'd0;
        ctrl_soft_reset <= 1'b0;
        ctrl_halt_req   <= 1'b0;
        ctrl_fifo_clr   <= 1'b0;
        axi_rx_push     <= 1'b0;
        axi_rx_data     <= 8'd0;
    end else begin
        ctrl_fifo_clr <= 1'b0;
        axi_rx_push   <= 1'b0;

        if (aw_hs && !wr_go) begin
            aw_lat      <= 1'b1;
            aw_addr_lat <= S_AXI_AWADDR;
        end
        if (w_hs && !wr_go) begin
            w_lat      <= 1'b1;
            w_data_lat <= S_AXI_WDATA;
            w_strb_lat <= S_AXI_WSTRB;
        end

        if (wr_go) begin
            aw_lat       <= 1'b0;
            w_lat        <= 1'b0;
            S_AXI_BVALID <= 1'b1;
            S_AXI_BRESP  <= 2'b00;
            case (eff_awaddr[7:2])
                6'h02: begin // 0x08 RX_PUSH
                    axi_rx_push <= 1'b1;
                    axi_rx_data <= eff_wdata[7:0];
                end
                6'h03: begin // 0x0C CTRL
                    ctrl_soft_reset <= eff_wdata[0];
                    ctrl_halt_req   <= eff_wdata[1];
                    ctrl_fifo_clr   <= eff_wdata[2];
                end
                default: ;
            endcase
        end else if (S_AXI_BVALID && S_AXI_BREADY) begin
            S_AXI_BVALID <= 1'b0;
        end

        // Read Channel (1-cycle pipeline so BRAM tx_pop_data is valid)
        if (ar_hs) begin
            ar_pending   <= 1'b1;
            ar_word_addr <= S_AXI_ARADDR[7:2];
        end else if (ar_pending) begin
            ar_pending   <= 1'b0;
            S_AXI_RVALID <= 1'b1;
            S_AXI_RRESP  <= 2'b00;
            case (ar_word_addr)
                6'h00: S_AXI_RDATA <= {post_code, rx_cnt_sat, tx_cnt_sat,
                                       3'b000, fpu_int, fpu_busy, dbg_halted, ~rx_full, ~tx_empty}; // 0x00 STATUS
                6'h01: S_AXI_RDATA <= {23'd0, axi_tx_valid, axi_tx_data};                             // 0x04 TX_POP
                6'h03: S_AXI_RDATA <= {29'd0, 1'b0, ctrl_halt_req, ctrl_soft_reset};                  // 0x0C CTRL
                6'h04: S_AXI_RDATA <= {dbg_cs, dbg_ip};                                               // 0x10 CS:IP
                6'h05: S_AXI_RDATA <= {dbg_ax, dbg_bx};                                               // 0x14 AX:BX
                6'h06: S_AXI_RDATA <= {dbg_cx, dbg_dx};                                               // 0x18 CX:DX
                6'h07: S_AXI_RDATA <= {dbg_sp, dbg_flags};                                            // 0x1C SP:FLAGS
                6'h08: S_AXI_RDATA <= {dbg_cw, dbg_sw};                                               // 0x20 CW:SW
                6'h09: S_AXI_RDATA <= {16'h8087, dbg_tw};                                             // 0x24 8087:TW
                6'h0A: S_AXI_RDATA <= cycle_cnt;                                                      // 0x28 CYCLES
                6'h0B: S_AXI_RDATA <= 32'h80868087;                                                   // 0x2C ID
                6'h0C: S_AXI_RDATA <= dbg_st0[31:0];                                                  // 0x30 ST0_L
                6'h0D: S_AXI_RDATA <= dbg_st0[63:32];                                                 // 0x34 ST0_M
                6'h0E: S_AXI_RDATA <= {16'd0, dbg_st0[79:64]};                                        // 0x38 ST0_H
                default: S_AXI_RDATA <= 32'd0;
            endcase
        end else if (S_AXI_RVALID && S_AXI_RREADY) begin
            S_AXI_RVALID <= 1'b0;
        end
    end
end

endmodule
