// SPDX-License-Identifier: GPL-3.0-or-later
// tetrium_i86767_fusion.sv - Deep Pipeline & L1 D-Cache Fusion of TetriumSX + i86767 80-bit Hardware x87 FPU
//
// Architecture:
//   - Connects TetriumSX's 80 MHz M/E/W pipeline & 32 KB dual-bank L1 D-cache directly to the
//     i86767 (i8087_fpu) 80-bit hardware x87 execution engine (16-DSP 64x64 multiplier, CW.PC
//     early-terminating 0-ULP Radix-4 FDIV/FSQRT, BRAM CORDIC/BKM transcendentals).
//   - Runs i86767 1:1 synchronously at the full 80 MHz CPU clock (zero divider / CDC overhead),
//     with all inputs and outputs registered at the 80 MHz fusion boundary.
//   - Includes an 80 MHz 1-entry lookahead command buffer (full) so early-completing x87
//     instructions retire in 1 CPU cycle without stalling concurrent integer execution.
`timescale 1ns/1ps

module tetrium_i86767_fusion (
    input  logic         clk,
    input  logic         rst,

    // TetriumSX E-stage x87 fusion interface (80 MHz domain)
    input  logic [2:0]   nx_op,
    input  logic [7:0]   nx_modrm,
    input  logic         nx_adv,
    input  logic         cmd_v,
    input  logic [2:0]   cmd_op,
    input  logic [7:0]   cmd_modrm,
    input  logic [79:0]  cmd_mem,

    output logic         busy,
    output logic         last,
    output logic         quick,
    output logic         nx_quick,
    output logic         full,
    output logic         safe,
    output logic         wblk,
    output logic         es_n,
    output logic         st_v,
    output logic [79:0]  st_d,
    input  logic         st_ack,
    input  logic         in_v,
    output logic         in_ack,

    output logic [15:0]  o_cw,
    output logic         o_cwm,
    output logic [15:0]  o_sw,
    output logic [15:0]  o_tw,
    output logic [639:0] dbg_rf,
    output logic         fpu_clk_o
);

  // Unused M-stage lookahead ports (quick=0; early completion uses fp_ecf + 1-entry queue)
  wire _unused_ok = &{1'b0, nx_op, nx_modrm, nx_adv};

  // -------------------------------------------------------------------------
  // 1:1 Synchronous 80 MHz Clocking for Pipelined i86767 Hardware x87 FPU
  // -------------------------------------------------------------------------
  wire fpu_clk   = clk;
  assign fpu_clk_o = fpu_clk;

  // -------------------------------------------------------------------------
  // 80 MHz Command Staging + 1-Entry Non-Blocking Lookahead Buffer
  // -------------------------------------------------------------------------
  logic        pend_v, buf_v;
  logic [2:0]  pend_op, buf_op;
  logic [7:0]  pend_modrm, buf_modrm;
  logic [79:0] pend_mem, buf_mem;

  wire         core_busy;
  wire         res_push;
  wire [79:0]  res_data;
  wire         strm_wants_in;
  wire [15:0]  raw_cw, raw_sw, raw_tw;

  logic        in_ack_r;
  logic        strm_in_v_r;
  logic [79:0] strm_in_d_r;
  logic [15:0] cw_r, sw_r, tw_r;
  logic        cwm_r, wblk_r;

  // Dispatch pending command to 80 MHz i86767 when FPU is idle and no unacked store sits in st_v
  wire can_launch    = pend_v && !core_busy && !res_push && !st_v;
  wire strm_in_latch = strm_wants_in && in_v && !in_ack_r && !strm_in_v_r;

  // Next-state command queue transitions (80 MHz)
  logic pend_v_n, buf_v_n;
  always_comb begin
    pend_v_n = pend_v;
    buf_v_n  = buf_v;
    if (can_launch) begin
      if (cmd_v) begin
        // Simultaneous launch + new cmd_v (buf_v must be 0 since !full is required for cmd_v)
        pend_v_n = 1'b1;
        buf_v_n  = 1'b0;
      end else if (buf_v) begin
        pend_v_n = 1'b1;
        buf_v_n  = 1'b0;
      end else begin
        pend_v_n = 1'b0;
      end
    end else if (cmd_v) begin
      if (!pend_v) begin
        pend_v_n = 1'b1;
      end else begin
        buf_v_n  = 1'b1;
      end
    end
  end

  wire busy_cur = core_busy || pend_v || res_push;
  // Hold busy high for 1 registered 80 MHz cycle after core_busy/res_push clear so cw_r/sw_r/tw_r/st_v are 100% settled
  logic post_hold;
  wire  raw_active = core_busy || pend_v || buf_v || res_push;

  always_ff @(posedge clk) begin
    if (rst) begin
      pend_v        <= 1'b0;
      buf_v         <= 1'b0;
      pend_op       <= 3'd0;
      pend_modrm    <= 8'd0;
      pend_mem      <= 80'd0;
      buf_op        <= 3'd0;
      buf_modrm     <= 8'd0;
      buf_mem       <= 80'd0;
      st_v          <= 1'b0;
      st_d          <= 80'd0;
      in_ack_r      <= 1'b0;
      strm_in_v_r   <= 1'b0;
      strm_in_d_r   <= 80'd0;
      cw_r          <= 16'h037F;
      sw_r          <= 16'h0000;
      tw_r          <= 16'hFFFF;
      cwm_r         <= 1'b1;
      post_hold     <= 1'b0;
      wblk_r        <= 1'b0;
    end else begin
      in_ack_r    <= 1'b0;
      strm_in_v_r <= 1'b0;

      // Sample architectural status/control words into 80 MHz registers
      cw_r  <= raw_cw;
      sw_r  <= raw_sw;
      tw_r  <= raw_tw;
      cwm_r <= (raw_cw[5:0] == 6'h3F);

      // Command queue data movement
      pend_v <= pend_v_n;
      buf_v  <= buf_v_n;
      if (can_launch) begin
        if (cmd_v) begin
          pend_op    <= cmd_op;
          pend_modrm <= cmd_modrm;
          pend_mem   <= cmd_mem;
        end else if (buf_v) begin
          pend_op    <= buf_op;
          pend_modrm <= buf_modrm;
          pend_mem   <= buf_mem;
        end
      end else if (cmd_v) begin
        if (!pend_v) begin
          pend_op    <= cmd_op;
          pend_modrm <= cmd_modrm;
          pend_mem   <= cmd_mem;
        end else begin
          buf_op     <= cmd_op;
          buf_modrm  <= cmd_modrm;
          buf_mem    <= cmd_mem;
        end
      end

      // Store / result capture from 80 MHz res_push -> st_v / st_d
      if (st_ack) begin
        st_v <= 1'b0;
      end
      if (res_push) begin
        st_v <= 1'b1;
        st_d <= res_data;
      end

      // Registered streaming input item capture & ack (FLDENV / FRSTOR)
      if (strm_in_latch) begin
        in_ack_r    <= 1'b1;
        strm_in_v_r <= 1'b1;
        strm_in_d_r <= cmd_mem;
      end

      // 1-cycle settle guard when FPU transitions from active to idle
      post_hold <= raw_active;
      wblk_r    <= pend_v_n || buf_v_n || raw_active || post_hold;
    end
  end

  assign busy     = busy_cur || post_hold;
  assign full     = buf_v;
  assign last     = 1'b0;
  assign quick    = 1'b0;
  assign nx_quick = 1'b0;
  assign safe     = 1'b0;
  assign wblk     = wblk_r;
  assign es_n     = sw_r[7];
  assign in_ack   = in_ack_r;
  assign o_cw     = cw_r;
  assign o_cwm    = cwm_r;
  assign o_sw     = sw_r;
  assign o_tw     = tw_r;

  // -------------------------------------------------------------------------
  // i86767 80-bit Hardware IEEE-754 x87 FPU (DIRECT_MEM = 1 L1 D-Cache Fusion)
  // -------------------------------------------------------------------------
  i8087_fpu #(
      .ADDR_W     (28),
      .DIRECT_MEM (1)
  ) u_i86767 (
      .clk           (fpu_clk),
      .rst_n         (~rst),
      .cmd_valid     (can_launch),
      .cmd_opcode    (pend_op),
      .cmd_modrm     (pend_modrm),
      .cmd_ea        (28'd0),
      .cmd_has_mem   (pend_modrm[7:6] != 2'b11),
      .fpu_busy      (core_busy),
      .fpu_mem_active(),
      .fpu_int       (),
      .cmd_mem_data  (strm_in_v_r ? strm_in_d_r : pend_mem),
      .res_hold      (st_v),
      .res_push      (res_push),
      .res_data      (res_data),
      .strm_in_valid (strm_in_v_r),
      .strm_wants_in (strm_wants_in),
      .mem_req       (),
      .mem_we        (),
      .mem_addr      (),
      .mem_wdata     (),
      .mem_word      (),
      .mem_rdata     (16'd0),
      .mem_ready     (1'b0),
      .dbg_cw        (raw_cw),
      .dbg_sw        (raw_sw),
      .dbg_tw        (raw_tw),
      .dbg_st0       (),
      .dbg_rf        (dbg_rf)
  );

endmodule
