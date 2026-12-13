// hdmi_text_tmds.v - Pure PL 640x480@60Hz TMDS HDMI-TX Controller (IBM PC 80x25 Color Text)
// Target: Xilinx 7-series (Mizar Z7 XC7Z020 HDMI1: K17/K18, G19/G20, F19/F20, D19/D20, M20)
// Pixel Clock: 25.0 MHz, Serial 5x DDR Clock: 125.0 MHz (from 50 MHz PL oscillator via MMCME2)
`timescale 1ns/1ps

module tmds_encoder (
    input  wire       clk,
    input  wire       rst,
    input  wire [7:0] din,
    input  wire [1:0] ctrl,
    input  wire       de,
    output reg  [9:0] dout
);
    reg signed [4:0] dc_bias;

    wire [3:0] n1_din = din[0]+din[1]+din[2]+din[3]+din[4]+din[5]+din[6]+din[7];
    wire       use_xnor = (n1_din > 4'd4) || (n1_din == 4'd4 && din[0] == 1'b0);

    wire [8:0] q_m;
    assign q_m[0] = din[0];
    assign q_m[1] = use_xnor ? ~(q_m[0] ^ din[1]) : (q_m[0] ^ din[1]);
    assign q_m[2] = use_xnor ? ~(q_m[1] ^ din[2]) : (q_m[1] ^ din[2]);
    assign q_m[3] = use_xnor ? ~(q_m[2] ^ din[3]) : (q_m[2] ^ din[3]);
    assign q_m[4] = use_xnor ? ~(q_m[3] ^ din[4]) : (q_m[3] ^ din[4]);
    assign q_m[5] = use_xnor ? ~(q_m[4] ^ din[5]) : (q_m[4] ^ din[5]);
    assign q_m[6] = use_xnor ? ~(q_m[5] ^ din[6]) : (q_m[5] ^ din[6]);
    assign q_m[7] = use_xnor ? ~(q_m[6] ^ din[7]) : (q_m[6] ^ din[7]);
    assign q_m[8] = ~use_xnor;

    wire [3:0] n1_qm = q_m[0]+q_m[1]+q_m[2]+q_m[3]+q_m[4]+q_m[5]+q_m[6]+q_m[7];
    wire signed [4:0] diff_qm = $signed({1'b0, n1_qm}) - $signed(5'd4); // (n1 - n0)/2

    always @(posedge clk) begin
        if (rst) begin
            dc_bias <= 5'sd0;
            dout    <= 10'b1101010100;
        end else if (!de) begin
            dc_bias <= 5'sd0;
            case (ctrl)
                2'b00: dout <= 10'b1101010100;
                2'b01: dout <= 10'b0010101011;
                2'b10: dout <= 10'b0101010100;
                2'b11: dout <= 10'b1010101011;
            endcase
        end else begin
            if (dc_bias == 5'sd0 || n1_qm == 4'd4) begin
                dout[9]   <= ~q_m[8];
                dout[8]   <= q_m[8];
                dout[7:0] <= q_m[8] ? q_m[7:0] : ~q_m[7:0];
                if (q_m[8] == 1'b0)
                    dc_bias <= dc_bias - diff_qm;
                else
                    dc_bias <= dc_bias + diff_qm;
            end else if ((dc_bias > 5'sd0 && n1_qm > 4'd4) || (dc_bias < 5'sd0 && n1_qm < 4'd4)) begin
                dout[9]   <= 1'b1;
                dout[8]   <= q_m[8];
                dout[7:0] <= ~q_m[7:0];
                dc_bias   <= dc_bias + {3'b0, q_m[8], 1'b0} - diff_qm;
            end else begin
                dout[9]   <= 1'b0;
                dout[8]   <= q_m[8];
                dout[7:0] <= q_m[7:0];
                dc_bias   <= dc_bias - {3'b0, ~q_m[8], 1'b0} + diff_qm;
            end
        end
    end
endmodule

module tmds_oserdes_10to1 (
    input  wire       clk_pix,
    input  wire       clk_5x,
    input  wire       rst,
    input  wire [9:0] din,
    output wire       out_p,
    output wire       out_n
);
    wire shift1, shift2, ser_out;

    OSERDESE2 #(
        .DATA_RATE_OQ   ("DDR"),
        .DATA_RATE_TQ   ("SDR"),
        .DATA_WIDTH     (10),
        .SERDES_MODE    ("MASTER"),
        .TRISTATE_WIDTH (1)
    ) u_master (
        .OQ        (ser_out),
        .CLK       (clk_5x),
        .CLKDIV    (clk_pix),
        .D1        (din[0]),
        .D2        (din[1]),
        .D3        (din[2]),
        .D4        (din[3]),
        .D5        (din[4]),
        .D6        (din[5]),
        .D7        (din[6]),
        .D8        (din[7]),
        .OCE       (1'b1),
        .RST       (rst),
        .SHIFTIN1  (shift1),
        .SHIFTIN2  (shift2),
        .T1(1'b0), .T2(1'b0), .T3(1'b0), .T4(1'b0), .TCE(1'b0), .TBYTEIN(1'b0)
    );

    OSERDESE2 #(
        .DATA_RATE_OQ   ("DDR"),
        .DATA_RATE_TQ   ("SDR"),
        .DATA_WIDTH     (10),
        .SERDES_MODE    ("SLAVE"),
        .TRISTATE_WIDTH (1)
    ) u_slave (
        .CLK       (clk_5x),
        .CLKDIV    (clk_pix),
        .D3        (din[8]),
        .D4        (din[9]),
        .OCE       (1'b1),
        .RST       (rst),
        .SHIFTOUT1 (shift1),
        .SHIFTOUT2 (shift2),
        .D1(1'b0), .D2(1'b0), .D5(1'b0), .D6(1'b0), .D7(1'b0), .D8(1'b0),
        .T1(1'b0), .T2(1'b0), .T3(1'b0), .T4(1'b0), .TCE(1'b0), .TBYTEIN(1'b0)
    );

    OBUFDS #(.IOSTANDARD("TMDS_33")) u_obuf (
        .I  (ser_out),
        .O  (out_p),
        .OB (out_n)
    );
endmodule

module hdmi_text_tmds #(
    parameter FONT_HEX_FILE = "font8x16.hex"
) (
    input  wire        pl_clk_50m,
    input  wire        rst_n,

    // CPU-side 32-bit VRAM interface (B800:0000 .. B800:0FFF, 4 KB = 1024 words)
    input  wire        cpu_clk,
    input  wire [11:2] vram_addr,
    input  wire [31:0] vram_wdata,
    input  wire [3:0]  vram_we,
    output reg  [31:0] vram_rdata,

    // HDMI1 TMDS Differential Outputs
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
    assign hdmi_out_en = 1'b1;

    // -------------------------------------------------------------------------
    // MMCM: 50 MHz -> 25.0 MHz pixel clock & 125.0 MHz 5x DDR TMDS clock
    // VCO = 50 MHz * 15 = 750 MHz; CLKOUT0 = 750/30 = 25 MHz; CLKOUT1 = 750/6 = 125 MHz
    // -------------------------------------------------------------------------
    wire mmcm_fb, clk_pix_raw, clk_5x_raw, mmcm_locked;
    wire clk_pix, clk_5x;

`ifndef SIMULATION
    MMCME2_BASE #(
        .CLKIN1_PERIOD    (20.000),
        .CLKFBOUT_MULT_F  (15.0),
        .CLKOUT0_DIVIDE_F (30.0),
        .CLKOUT1_DIVIDE   (6)
    ) u_mmcm (
        .CLKIN1   (pl_clk_50m),
        .CLKFBIN  (mmcm_fb),
        .CLKFBOUT (mmcm_fb),
        .CLKOUT0  (clk_pix_raw),
        .CLKOUT1  (clk_5x_raw),
        .LOCKED   (mmcm_locked),
        .PWRDWN   (1'b0),
        .RST      (~rst_n)
    );

    BUFG u_bufg_pix (.I(clk_pix_raw), .O(clk_pix));
    BUFG u_bufg_5x  (.I(clk_5x_raw),  .O(clk_5x));
`else
    assign clk_pix     = pl_clk_50m;
    assign clk_5x      = pl_clk_50m;
    assign mmcm_locked = rst_n;
`endif

    reg [2:0] pix_rst_sync;
    always @(posedge clk_pix or negedge mmcm_locked) begin
        if (!mmcm_locked) pix_rst_sync <= 3'b111;
        else              pix_rst_sync <= {pix_rst_sync[1:0], 1'b0};
    end
    wire pix_rst = pix_rst_sync[2];

    // -------------------------------------------------------------------------
    // Dual-Port 4 KB Text VRAM (2048 x 16-bit cells: {attr[7:0], char[7:0]})
    // Stored as 1024 x 32-bit for single-cycle 32-bit CPU access & 16-bit video read
    // -------------------------------------------------------------------------
    (* ram_style = "block" *) reg [7:0] vram_b0 [0:1023];
    (* ram_style = "block" *) reg [7:0] vram_b1 [0:1023];
    (* ram_style = "block" *) reg [7:0] vram_b2 [0:1023];
    (* ram_style = "block" *) reg [7:0] vram_b3 [0:1023];

    integer vi;
    initial begin
        for (vi = 0; vi < 1024; vi = vi + 1) begin
            vram_b0[vi] = 8'h20; // space
            vram_b1[vi] = 8'h07; // light grey on black
            vram_b2[vi] = 8'h20;
            vram_b3[vi] = 8'h07;
        end
    end

    always @(posedge cpu_clk) begin
        if (vram_we[0]) vram_b0[vram_addr] <= vram_wdata[7:0];
        if (vram_we[1]) vram_b1[vram_addr] <= vram_wdata[15:8];
        if (vram_we[2]) vram_b2[vram_addr] <= vram_wdata[23:16];
        if (vram_we[3]) vram_b3[vram_addr] <= vram_wdata[31:24];
        vram_rdata <= {vram_b3[vram_addr], vram_b2[vram_addr], vram_b1[vram_addr], vram_b0[vram_addr]};
    end

    // Font ROM (128 chars x 16 rows = 2048 x 8-bit)
    (* rom_style = "block" *) reg [7:0] font_rom [0:2047];
    initial begin
        $readmemh(FONT_HEX_FILE, font_rom);
    end

    // -------------------------------------------------------------------------
    // VESA 640x480 @ 60 Hz Timing Generator (800 x 525)
    // Active text window: 80x25 chars = 640x400 centered at y = 40..439
    // -------------------------------------------------------------------------
    reg [9:0] h_cnt, v_cnt;
    always @(posedge clk_pix) begin
        if (pix_rst) begin
            h_cnt <= 10'd0;
            v_cnt <= 10'd0;
        end else begin
            if (h_cnt == 10'd799) begin
                h_cnt <= 10'd0;
                v_cnt <= (v_cnt == 10'd524) ? 10'd0 : (v_cnt + 10'd1);
            end else begin
                h_cnt <= h_cnt + 10'd1;
            end
        end
    end

    wire de_0    = (h_cnt < 10'd640) && (v_cnt < 10'd480);
    wire hsync_0 = ~((h_cnt >= 10'd656) && (h_cnt < 10'd752));
    wire vsync_0 = ~((v_cnt >= 10'd490) && (v_cnt < 10'd492));
    wire in_txt0 = (h_cnt < 10'd640) && (v_cnt >= 10'd40) && (v_cnt < 10'd440);

    wire [9:0] txt_y0 = v_cnt - 10'd40;
    wire [4:0] row_0  = txt_y0[8:4];
    wire [6:0] col_0  = h_cnt[9:3];
    wire [10:0] cell_idx0 = ({6'd0, row_0} << 6) + ({6'd0, row_0} << 4) + {4'd0, col_0}; // row*80 + col

    // Pipeline stage 1: Read VRAM cell
    reg [31:0] vram_q1;
    reg        cell_hi1, de_1, hsync_1, vsync_1, in_txt1;
    reg [3:0]  glyph_y1;
    reg [2:0]  glyph_x1;

    always @(posedge clk_pix) begin
        vram_q1  <= {vram_b3[cell_idx0[10:1]], vram_b2[cell_idx0[10:1]],
                     vram_b1[cell_idx0[10:1]], vram_b0[cell_idx0[10:1]]};
        cell_hi1 <= cell_idx0[0];
        de_1     <= de_0;
        hsync_1  <= hsync_0;
        vsync_1  <= vsync_0;
        in_txt1  <= in_txt0;
        glyph_y1 <= txt_y0[3:0];
        glyph_x1 <= h_cnt[2:0];
    end

    wire [7:0] ch_1   = cell_hi1 ? vram_q1[23:16] : vram_q1[7:0];
    wire [7:0] attr_1 = cell_hi1 ? vram_q1[31:24] : vram_q1[15:8];

    // Pipeline stage 2: Read Font ROM row
    reg [7:0] font_bits2, attr_2;
    reg       de_2, hsync_2, vsync_2, in_txt2;
    reg [2:0] glyph_x2;

    always @(posedge clk_pix) begin
        font_bits2 <= font_rom[{ch_1[6:0], glyph_y1}];
        attr_2     <= attr_1;
        de_2       <= de_1;
        hsync_2    <= hsync_1;
        vsync_2    <= vsync_1;
        in_txt2    <= in_txt1;
        glyph_x2   <= glyph_x1;
    end

    wire fg_on = font_bits2[3'd7 - glyph_x2];
    wire [3:0] col_idx = fg_on ? attr_2[3:0] : attr_2[7:4];

    // Standard 16-color IBM CGA/VGA palette
    function [23:0] ega_palette(input [3:0] c);
        case (c)
            4'h0: ega_palette = 24'h000000; // Black
            4'h1: ega_palette = 24'h0000AA; // Blue
            4'h2: ega_palette = 24'h00AA00; // Green
            4'h3: ega_palette = 24'h00AAAA; // Cyan
            4'h4: ega_palette = 24'hAA0000; // Red
            4'h5: ega_palette = 24'hAA00AA; // Magenta
            4'h6: ega_palette = 24'hAA5500; // Brown
            4'h7: ega_palette = 24'hAAAAAA; // Light Grey
            4'h8: ega_palette = 24'h555555; // Dark Grey
            4'h9: ega_palette = 24'h5555FF; // Light Blue
            4'hA: ega_palette = 24'h55FF55; // Light Green
            4'hB: ega_palette = 24'h55FFFF; // Light Cyan
            4'hC: ega_palette = 24'hFF5555; // Light Red
            4'hD: ega_palette = 24'hFF55FF; // Light Magenta
            4'hE: ega_palette = 24'hFFFF55; // Yellow
            4'hF: ega_palette = 24'hFFFFFF; // White
        endcase
    endfunction

    wire [23:0] rgb24 = in_txt2 ? ega_palette(col_idx) : 24'h081020; // subtle dark navy border

    wire [9:0] tmds_b, tmds_g, tmds_r;
    tmds_encoder u_enc_b (.clk(clk_pix), .rst(pix_rst), .din(rgb24[7:0]),   .ctrl({vsync_2, hsync_2}), .de(de_2), .dout(tmds_b));
    tmds_encoder u_enc_g (.clk(clk_pix), .rst(pix_rst), .din(rgb24[15:8]),  .ctrl(2'b00),              .de(de_2), .dout(tmds_g));
    tmds_encoder u_enc_r (.clk(clk_pix), .rst(pix_rst), .din(rgb24[23:16]), .ctrl(2'b00),              .de(de_2), .dout(tmds_r));

`ifndef SIMULATION
    tmds_oserdes_10to1 u_ser_clk (.clk_pix(clk_pix), .clk_5x(clk_5x), .rst(pix_rst), .din(10'b0000011111), .out_p(hdmi_clk_p), .out_n(hdmi_clk_n));
    tmds_oserdes_10to1 u_ser_d0  (.clk_pix(clk_pix), .clk_5x(clk_5x), .rst(pix_rst), .din(tmds_b),          .out_p(hdmi_d0_p),  .out_n(hdmi_d0_n));
    tmds_oserdes_10to1 u_ser_d1  (.clk_pix(clk_pix), .clk_5x(clk_5x), .rst(pix_rst), .din(tmds_g),          .out_p(hdmi_d1_p),  .out_n(hdmi_d1_n));
    tmds_oserdes_10to1 u_ser_d2  (.clk_pix(clk_pix), .clk_5x(clk_5x), .rst(pix_rst), .din(tmds_r),          .out_p(hdmi_d2_p),  .out_n(hdmi_d2_n));
`else
    assign hdmi_clk_p = clk_pix;   assign hdmi_clk_n = ~clk_pix;
    assign hdmi_d0_p  = tmds_b[0]; assign hdmi_d0_n  = ~tmds_b[0];
    assign hdmi_d1_p  = tmds_g[0]; assign hdmi_d1_n  = ~tmds_g[0];
    assign hdmi_d2_p  = tmds_r[0]; assign hdmi_d2_n  = ~tmds_r[0];
`endif
endmodule
