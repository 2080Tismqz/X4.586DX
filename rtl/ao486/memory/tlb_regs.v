// tlb_regs.v - 32-entry 4-Way Set-Associative TLB (8 sets x 4 ways) for ao486 rev2.3
// Replaces 32-entry fully-associative CAM (32 comparators + 32:1 MUX) with 4 comparators + 4:1 MUX.
// Pin-compatible & cycle-identical with original ao486 tlb_regs.
`include "defines.v"

module tlb_regs(
    input               clk,
    input               rst_n,

    input               tlbflushsingle_do,
    input   [31:0]      tlbflushsingle_address,

    input               tlbflushall_do,

    input               rw,

    input               tlbregs_write_do,
    input               tlbregs_write_is_4mb,
    input   [31:0]      tlbregs_write_linear,
    input   [31:0]      tlbregs_write_physical,

    input               tlbregs_write_pwt,
    input               tlbregs_write_pcd,
    input               tlbregs_write_combined_rw,
    input               tlbregs_write_combined_su,

    input               translate_do,
    input   [31:0]      translate_linear,
    output              translate_valid,
    output  [31:0]      translate_physical,
    output              translate_pwt,
    output              translate_pcd,
    output              translate_combined_rw,
    output              translate_combined_su
);

// Entry format [42:0]:
//   [16:0]  tag = linear[31:15]
//   [36:17] physical[31:12]
//   [37]    PWT
//   [38]    PCD
//   [39]    valid
//   [40]    combined_rw
//   [41]    combined_su
//   [42]    dirty
localparam BIT_VALID = 39;
localparam BIT_DIRTY = 42;

reg [42:0] way0 [0:7];
reg [42:0] way1 [0:7];
reg [42:0] way2 [0:7];
reg [42:0] way3 [0:7];
reg [2:0]  plru [0:7]; // 3-bit tree-PLRU per set

// Lookup (0-cycle combinational, indexed by translate_linear[14:12])
wire [2:0]  rset = translate_linear[14:12];
wire [16:0] rtag = translate_linear[31:15];

wire [42:0] e0 = way0[rset];
wire [42:0] e1 = way1[rset];
wire [42:0] e2 = way2[rset];
wire [42:0] e3 = way3[rset];

wire hit0 = translate_do && e0[BIT_VALID] && (e0[16:0] == rtag);
wire hit1 = translate_do && e1[BIT_VALID] && (e1[16:0] == rtag);
wire hit2 = translate_do && e2[BIT_VALID] && (e2[16:0] == rtag);
wire hit3 = translate_do && e3[BIT_VALID] && (e3[16:0] == rtag);

wire [42:0] sel = hit0 ? e0 :
                  hit1 ? e1 :
                  hit2 ? e2 :
                  hit3 ? e3 : 43'd0;

// Independent 4-entry fully-associative 4 MB Large-Page TLB (PSE, P5-style)
// Format [25:0]: [9:0]=tag linear[31:22], [19:10]=phys[31:22], [20]=PWT, [21]=PCD, [22]=valid, [23]=rw, [24]=su, [25]=dirty
reg [25:0] lp0, lp1, lp2, lp3;
reg [1:0]  lp_rr;

wire [9:0] lptag = translate_linear[31:22];
wire lphit0 = translate_do && lp0[22] && (lp0[9:0] == lptag);
wire lphit1 = translate_do && lp1[22] && (lp1[9:0] == lptag);
wire lphit2 = translate_do && lp2[22] && (lp2[9:0] == lptag);
wire lphit3 = translate_do && lp3[22] && (lp3[9:0] == lptag);
wire lp_hit = lphit0 || lphit1 || lphit2 || lphit3;

wire [25:0] lp_sel = lphit0 ? lp0 :
                     lphit1 ? lp1 :
                     lphit2 ? lp2 :
                     lphit3 ? lp3 : 26'd0;

assign translate_valid       = lp_hit ? (lp_sel[22] && (~rw || lp_sel[25])) : (sel[BIT_VALID] && (~rw || sel[BIT_DIRTY]));
assign translate_physical    = translate_valid ? (lp_hit ? { lp_sel[19:10], translate_linear[21:0] } : { sel[36:17], translate_linear[11:0] }) : translate_linear;
assign translate_pwt         = lp_hit ? lp_sel[20] : sel[37];
assign translate_pcd         = lp_hit ? lp_sel[21] : sel[38];
assign translate_combined_rw = lp_hit ? lp_sel[23] : sel[40];
assign translate_combined_su = lp_hit ? lp_sel[24] : sel[41];

// Write / Replace logic (indexed by tlbregs_write_linear[14:12])
wire [2:0]  wset = tlbregs_write_linear[14:12];
wire [16:0] wtag = tlbregs_write_linear[31:15];

wire [42:0] we0 = way0[wset];
wire [42:0] we1 = way1[wset];
wire [42:0] we2 = way2[wset];
wire [42:0] we3 = way3[wset];

wire wmatch0 = we0[BIT_VALID] && (we0[16:0] == wtag);
wire wmatch1 = we1[BIT_VALID] && (we1[16:0] == wtag);
wire wmatch2 = we2[BIT_VALID] && (we2[16:0] == wtag);
wire wmatch3 = we3[BIT_VALID] && (we3[16:0] == wtag);

wire [2:0]  wplru = plru[wset];
wire [1:0]  plru_victim = wplru[0] ? (wplru[2] ? 2'd3 : 2'd2)
                                   : (wplru[1] ? 2'd1 : 2'd0);

wire [1:0]  target_way =
    wmatch0 ? 2'd0 :
    wmatch1 ? 2'd1 :
    wmatch2 ? 2'd2 :
    wmatch3 ? 2'd3 :
    ~we0[BIT_VALID] ? 2'd0 :
    ~we1[BIT_VALID] ? 2'd1 :
    ~we2[BIT_VALID] ? 2'd2 :
    ~we3[BIT_VALID] ? 2'd3 :
                      plru_victim;

wire [42:0] write_data = {
    rw,
    tlbregs_write_combined_su,
    tlbregs_write_combined_rw,
    1'b1,
    tlbregs_write_pcd,
    tlbregs_write_pwt,
    tlbregs_write_physical[31:12],
    wtag
};

// Single-page flush logic
wire [2:0]  fset = tlbflushsingle_address[14:12];
wire [16:0] ftag = tlbflushsingle_address[31:15];
wire [9:0]  lpf_tag = tlbflushsingle_address[31:22];

// 4MB write helpers
wire [9:0]  lp_wtag = tlbregs_write_linear[31:22];
wire        lp_wm0  = lp0[22] && (lp0[9:0] == lp_wtag);
wire        lp_wm1  = lp1[22] && (lp1[9:0] == lp_wtag);
wire        lp_wm2  = lp2[22] && (lp2[9:0] == lp_wtag);
wire        lp_wm3  = lp3[22] && (lp3[9:0] == lp_wtag);
wire [1:0]  lp_target =
    lp_wm0  ? 2'd0 :
    lp_wm1  ? 2'd1 :
    lp_wm2  ? 2'd2 :
    lp_wm3  ? 2'd3 :
    ~lp0[22]? 2'd0 :
    ~lp1[22]? 2'd1 :
    ~lp2[22]? 2'd2 :
    ~lp3[22]? 2'd3 :
              lp_rr;
wire [25:0] lp_write_data = {
    rw,
    tlbregs_write_combined_su,
    tlbregs_write_combined_rw,
    1'b1,
    tlbregs_write_pcd,
    tlbregs_write_pwt,
    tlbregs_write_physical[31:22],
    lp_wtag
};

integer i;
always @(posedge clk) begin
    if (!rst_n || tlbflushall_do) begin
        for (i = 0; i < 8; i = i + 1) begin
            way0[i] <= 43'd0;
            way1[i] <= 43'd0;
            way2[i] <= 43'd0;
            way3[i] <= 43'd0;
            plru[i] <= 3'd0;
        end
        lp0   <= 26'd0;
        lp1   <= 26'd0;
        lp2   <= 26'd0;
        lp3   <= 26'd0;
        lp_rr <= 2'd0;
    end else begin
        // Single-page invalidate (INVLPG)
        if (tlbflushsingle_do) begin
            if (way0[fset][BIT_VALID] && way0[fset][16:0] == ftag) way0[fset][BIT_VALID] <= 1'b0;
            if (way1[fset][BIT_VALID] && way1[fset][16:0] == ftag) way1[fset][BIT_VALID] <= 1'b0;
            if (way2[fset][BIT_VALID] && way2[fset][16:0] == ftag) way2[fset][BIT_VALID] <= 1'b0;
            if (way3[fset][BIT_VALID] && way3[fset][16:0] == ftag) way3[fset][BIT_VALID] <= 1'b0;
            if (lp0[22] && lp0[9:0] == lpf_tag) lp0[22] <= 1'b0;
            if (lp1[22] && lp1[9:0] == lpf_tag) lp1[22] <= 1'b0;
            if (lp2[22] && lp2[9:0] == lpf_tag) lp2[22] <= 1'b0;
            if (lp3[22] && lp3[9:0] == lpf_tag) lp3[22] <= 1'b0;
        end

        // TLB write / refill / dirty-bit upgrade
        if (tlbregs_write_do && tlbregs_write_is_4mb) begin
            case (lp_target)
                2'd0: lp0 <= lp_write_data;
                2'd1: lp1 <= lp_write_data;
                2'd2: lp2 <= lp_write_data;
                2'd3: lp3 <= lp_write_data;
            endcase
            if (!(lp_wm0 || lp_wm1 || lp_wm2 || lp_wm3))
                lp_rr <= lp_rr + 2'd1;
        end else if (tlbregs_write_do) begin
            case (target_way)
                2'd0: begin way0[wset] <= write_data; plru[wset][0] <= 1'b1; plru[wset][1] <= 1'b1; end
                2'd1: begin way1[wset] <= write_data; plru[wset][0] <= 1'b1; plru[wset][1] <= 1'b0; end
                2'd2: begin way2[wset] <= write_data; plru[wset][0] <= 1'b0; plru[wset][2] <= 1'b1; end
                2'd3: begin way3[wset] <= write_data; plru[wset][0] <= 1'b0; plru[wset][2] <= 1'b0; end
            endcase
        end else if (hit0) begin
            plru[rset][0] <= 1'b1; plru[rset][1] <= 1'b1;
        end else if (hit1) begin
            plru[rset][0] <= 1'b1; plru[rset][1] <= 1'b0;
        end else if (hit2) begin
            plru[rset][0] <= 1'b0; plru[rset][2] <= 1'b1;
        end else if (hit3) begin
            plru[rset][0] <= 1'b0; plru[rset][2] <= 1'b0;
        end
    end
end

endmodule
