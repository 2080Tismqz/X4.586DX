// bpred_unit.v - Stage 3 Experiment 1: Lightweight Toggleable Branch Predictor (BHT + RAS)
//   - Toggleable via ENABLE_BPRED (0 = exact v2.5 behavior)
//   - 256-entry x 2-bit saturating counter BHT (BTFN fallback on cold entries)
//   - 8-entry circular Return Address Stack (RAS) for CALL rel / RET near
//   - 1-cycle registered frontend redirect (zero combinational loop into fetch/dec_acceptable)
`include "defines.v"

module bpred_unit #(
    parameter ENABLE_BPRED = 1
)(
    input               clk,
    input               rst_n,

    input               pr_reset,
    input               dec_reset,
    input               tflag,
    input       [63:0]  cs_cache,

    // Decode-stage observation
    input               dec_ready,
    input               dec_gp_fault,
    input               dec_ud_fault,
    input               dec_pf_fault,
    input       [6:0]   dec_cmd,
    input       [3:0]   dec_cmdex,
    input               dec_prefix_2byte,
    input               dec_operand_32bit,
    input       [39:0]  decoder,
    input       [31:0]  eip,
    input       [3:0]   dec_prefix_count,

    // Write-stage resolution & update
    input               wr_br_resolve,
    input               wr_br_taken,
    input       [7:0]   wr_br_idx,
    input               wr_ras_flush,

    // Outputs to decode/pipeline
    output              dec_pred_taken,
    output      [7:0]   dec_br_idx,
    output reg          bpred_redirect,
    output reg  [31:0]  bpred_target,
    output reg  [31:0]  bpred_complex_target
);

// -----------------------------------------------------------------------------
// Fast 1-LUT CS full-limit check (avoids 32-bit comparator after target adder)
// -----------------------------------------------------------------------------
wire cs_limit_full = cs_cache[`DESC_BIT_G] ?
    (&cs_cache[51:48] && &cs_cache[15:0]) :
    (&cs_cache[15:0]);

// -----------------------------------------------------------------------------
// 256 x 2-bit BHT (distributed RAM, ~32 LUTs) + 256-bit valid vector
// -----------------------------------------------------------------------------
(* ram_style = "distributed" *) reg [1:0] bht [0:255];
reg [255:0] bht_valid;

wire [7:0] r_idx = eip[7:0];
wire [1:0] r_cnt = bht[r_idx];
wire       r_vld = bht_valid[r_idx];

wire [1:0] w_old = bht[wr_br_idx];
wire       w_vld = bht_valid[wr_br_idx];
wire [1:0] w_new =
    (~w_vld)      ? (wr_br_taken ? 2'b10 : 2'b01) :
    (wr_br_taken) ? ((w_old == 2'b11) ? 2'b11 : (w_old + 2'd1)) :
                    ((w_old == 2'b00) ? 2'b00 : (w_old - 2'd1));

always @(posedge clk) begin
    if (!rst_n) begin
        bht_valid <= 256'd0;
    end else if (ENABLE_BPRED && wr_br_resolve) begin
        bht[wr_br_idx]       <= w_new;
        bht_valid[wr_br_idx] <= 1'b1;
    end
end

// -----------------------------------------------------------------------------
// 8-entry circular Return Address Stack (RAS)
// -----------------------------------------------------------------------------
reg [31:0] ras [0:7];
reg [2:0]  ras_sp;   // points to next free slot; top is ras_sp - 1
reg [3:0]  ras_cnt;  // 0..8

wire [2:0]  ras_top_idx = ras_sp - 3'd1;
wire [31:0] ras_top     = ras[ras_top_idx];

// -----------------------------------------------------------------------------
// Branch classification & exact target calculation in decode stage
// -----------------------------------------------------------------------------
wire is_cond_br = (dec_cmd == `CMD_Jcc) || (dec_cmd == `CMD_LOOP) || (dec_cmd == `CMD_JCXZ);
wire is_jmp_rel = (dec_cmd == `CMD_JMP) && (dec_cmdex == `CMDEX_JMP_Jv_STEP_0);
wire is_call_rel= (dec_cmd == `CMD_CALL) && (dec_cmdex == `CMDEX_CALL_Jv_STEP_0);
wire is_ret_near= (dec_cmd == `CMD_RET_near);

wire is_rel8 = !dec_prefix_2byte &&
               ((decoder[7:4] == 4'h7) || (decoder[7:2] == 6'b111000) || (decoder[7:0] == 8'hEB));

wire [31:0] imm_se =
    is_rel8              ? { {24{decoder[15]}}, decoder[15:8] } :
    (~dec_operand_32bit) ? { {16{decoder[23]}}, decoder[23:8] } :
                           decoder[39:8];

wire [3:0]  br_len     = is_rel8 ? 4'd2 : (dec_operand_32bit ? 4'd5 : 4'd3);
wire [31:0] br_next_eip= eip + { 28'd0, dec_prefix_count + br_len };
wire [31:0] sum_eip    = br_next_eip + imm_se;
wire [31:0] rel_target = (~dec_operand_32bit) ? { 16'd0, sum_eip[15:0] } : sum_eip;
wire [31:0] cand_target= is_ret_near ? ras_top : rel_target;

wire cond_dir = r_vld ? r_cnt[1] : (imm_se[31] || (dec_cmd == `CMD_LOOP));

wire target_ok = cs_limit_full && (cs_cache[`DESC_BIT_G] || !dec_operand_32bit);
wire can_pred  = (ENABLE_BPRED != 0) && !tflag && !dec_gp_fault && !dec_ud_fault && !dec_pf_fault &&
                 !pr_reset && !dec_reset && target_ok;

wire take_cond = is_cond_br && cond_dir;
wire take_jmp  = is_jmp_rel;
wire take_call = is_call_rel;
wire take_ret  = is_ret_near && (ras_cnt != 4'd0);

wire pred_fire = dec_ready && can_pred && (take_cond || take_jmp || take_call || take_ret);

assign dec_pred_taken = pred_fire;
assign dec_br_idx     = r_idx;

// -----------------------------------------------------------------------------
// Registered 1-cycle frontend redirect & RAS update
// -----------------------------------------------------------------------------
always @(posedge clk) begin
    if (!rst_n) begin
        bpred_redirect       <= 1'b0;
        bpred_target         <= 32'd0;
        bpred_complex_target <= 32'd0;
        ras_sp               <= 3'd0;
        ras_cnt              <= 4'd0;
    end else begin
        if (pr_reset || wr_ras_flush) begin
            bpred_redirect <= 1'b0;
            ras_sp         <= 3'd0;
            ras_cnt        <= 4'd0;
        end else begin
            bpred_redirect <= pred_fire;
            if (pred_fire) begin
                bpred_target <= cand_target;
                if (take_jmp || take_call || take_ret)
                    bpred_complex_target <= cand_target;
            end

            if (ENABLE_BPRED && dec_ready && !tflag && !dec_gp_fault && !dec_ud_fault && !dec_pf_fault) begin
                if (is_call_rel) begin
                    ras[ras_sp] <= br_next_eip;
                    ras_sp      <= ras_sp + 3'd1;
                    if (ras_cnt < 4'd8) ras_cnt <= ras_cnt + 4'd1;
                end else if (take_ret && can_pred) begin
                    ras_sp  <= ras_sp - 3'd1;
                    ras_cnt <= ras_cnt - 4'd1;
                end
            end
        end
    end
end

endmodule
