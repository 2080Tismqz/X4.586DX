// tb_i486_soc.v - Full System Simulation of Mizar Z7 v2.0 (ao486 + 80-bit FPU + AXI4 DDR3 + HDMI)
`timescale 1ns/1ps

module tb_i486_soc;

reg clk = 1'b0;
reg pl_clk = 1'b0;
reg rst_n = 1'b0;
always #20 clk = ~clk;     // 25 MHz SoC clock
always #10 pl_clk = ~pl_clk; // 50 MHz PL oscillator

// AXI4-Lite Slave signals
reg  [16:0] s_awaddr = 17'd0;
reg         s_awvalid = 1'b0;
wire        s_awready;
reg  [31:0] s_wdata = 32'd0;
reg  [3:0]  s_wstrb = 4'hF;
reg         s_wvalid = 1'b0;
wire        s_wready;
wire [1:0]  s_bresp;
wire        s_bvalid;
reg         s_bready = 1'b0;
reg  [16:0] s_araddr = 17'd0;
reg         s_arvalid = 1'b0;
wire        s_arready;
wire [31:0] s_rdata;
wire [1:0]  s_rresp;
wire        s_rvalid;
reg         s_rready = 1'b0;

// AXI4 Master (DDR3) signals
wire [31:0] m_awaddr;
wire [3:0]  m_awlen;
wire [2:0]  m_awsize;
wire [1:0]  m_awburst;
wire [3:0]  m_awcache;
wire [2:0]  m_awprot;
wire        m_awvalid;
reg         m_awready = 1'b1;
wire [31:0] m_wdata;
wire [3:0]  m_wstrb;
wire        m_wlast;
wire        m_wvalid;
reg         m_wready = 1'b1;
reg  [1:0]  m_bresp = 2'b00;
reg         m_bvalid = 1'b0;
wire        m_bready;
wire [31:0] m_araddr;
wire [3:0]  m_arlen;
wire [2:0]  m_arsize;
wire [1:0]  m_arburst;
wire [3:0]  m_arcache;
wire [2:0]  m_arprot;
wire        m_arvalid;
reg         m_arready = 1'b1;
reg  [31:0] m_rdata = 32'd0;
reg  [1:0]  m_rresp = 2'b00;
reg         m_rlast = 1'b0;
reg         m_rvalid = 1'b0;
wire        m_rready;

wire pl_led1, pl_led2, pl_led3, pl_led4;
wire hdmi_clk_p, hdmi_clk_n, hdmi_d0_p, hdmi_d0_n, hdmi_d1_p, hdmi_d1_n, hdmi_d2_p, hdmi_d2_n, hdmi_out_en;

i486_soc_axi #(
`ifdef IPC_TEST
    .BIOS_HEX_FILE ("ipc.hex"),
`elsif P5_TEST
    .BIOS_HEX_FILE ("p5.hex"),
`elsif BENCH_TEST
    .BIOS_HEX_FILE ("smoke.hex"),
`else
    .BIOS_HEX_FILE ("../../sw/bios_rom.hex"),
`endif
    .FONT_HEX_FILE ("../../rtl/video/font8x16.hex")
) dut (
    .S_AXI_ACLK    (clk),
    .S_AXI_ARESETN (rst_n),
    .S_AXI_AWADDR  (s_awaddr), .S_AXI_AWPROT (3'd0), .S_AXI_AWVALID (s_awvalid), .S_AXI_AWREADY (s_awready),
    .S_AXI_WDATA   (s_wdata),  .S_AXI_WSTRB  (s_wstrb), .S_AXI_WVALID (s_wvalid), .S_AXI_WREADY (s_wready),
    .S_AXI_BRESP   (s_bresp),  .S_AXI_BVALID (s_bvalid), .S_AXI_BREADY (s_bready),
    .S_AXI_ARADDR  (s_araddr), .S_AXI_ARPROT (3'd0), .S_AXI_ARVALID (s_arvalid), .S_AXI_ARREADY (s_arready),
    .S_AXI_RDATA   (s_rdata),  .S_AXI_RRESP  (s_rresp), .S_AXI_RVALID (s_rvalid), .S_AXI_RREADY (s_rready),

    .M_AXI_MEM_RID(6'b0), .M_AXI_MEM_BID(6'b0),
    .M_AXI_MEM_AWADDR  (m_awaddr), .M_AXI_MEM_AWLEN   (m_awlen),   .M_AXI_MEM_AWSIZE  (m_awsize),
    .M_AXI_MEM_AWBURST (m_awburst),.M_AXI_MEM_AWCACHE (m_awcache), .M_AXI_MEM_AWPROT  (m_awprot),
    .M_AXI_MEM_AWVALID (m_awvalid),.M_AXI_MEM_AWREADY (m_awready),
    .M_AXI_MEM_WDATA   (m_wdata),  .M_AXI_MEM_WSTRB   (m_wstrb),   .M_AXI_MEM_WLAST   (m_wlast),
    .M_AXI_MEM_WVALID  (m_wvalid), .M_AXI_MEM_WREADY  (m_wready),
    .M_AXI_MEM_BRESP   (m_bresp),  .M_AXI_MEM_BVALID  (m_bvalid),  .M_AXI_MEM_BREADY  (m_bready),
    .M_AXI_MEM_ARADDR  (m_araddr), .M_AXI_MEM_ARLEN   (m_arlen),   .M_AXI_MEM_ARSIZE  (m_arsize),
    .M_AXI_MEM_ARBURST (m_arburst),.M_AXI_MEM_ARCACHE (m_arcache), .M_AXI_MEM_ARPROT  (m_arprot),
    .M_AXI_MEM_ARVALID (m_arvalid),.M_AXI_MEM_ARREADY (m_arready),
    .M_AXI_MEM_RDATA   (m_rdata),  .M_AXI_MEM_RRESP   (m_rresp),   .M_AXI_MEM_RLAST   (m_rlast),
    .M_AXI_MEM_RVALID  (m_rvalid), .M_AXI_MEM_RREADY  (m_rready),

    .pl_clk_50m (pl_clk), .pl_key1 (1'b1),
    .pl_led1 (pl_led1), .pl_led2 (pl_led2), .pl_led3 (pl_led3), .pl_led4 (pl_led4),
    .hdmi_clk_p (hdmi_clk_p), .hdmi_clk_n (hdmi_clk_n),
    .hdmi_d0_p  (hdmi_d0_p),  .hdmi_d0_n  (hdmi_d0_n),
    .hdmi_d1_p  (hdmi_d1_p),  .hdmi_d1_n  (hdmi_d1_n),
    .hdmi_d2_p  (hdmi_d2_p),  .hdmi_d2_n  (hdmi_d2_n),
    .hdmi_out_en(hdmi_out_en)
);

always @(posedge clk) if (rst_n) begin
    if (m_awvalid && {dut.M_AXI_MEM_AWID,dut.M_AXI_MEM_AWLOCK,m_awlen} !== 12'b0)
        $fatal(1,"HP0 write geometry");
    if (m_arvalid && {dut.M_AXI_MEM_ARID,dut.M_AXI_MEM_ARLOCK,m_arlen} !== 12'd7)
        $fatal(1,"HP0 read geometry");
    if (m_wvalid && {dut.M_AXI_MEM_WID,m_wlast} !== 7'd1)
        $fatal(1,"HP0 write ID or last");
end

// Behavioral 1 MB DDR3 AXI3 Slave Model (simulates DDR3 @ 0x0800_0000)
reg [31:0] ddr_mem [0:262143];
integer di;
initial for (di = 0; di < 262144; di = di + 1) ddr_mem[di] = 32'd0;

reg [31:0] aw_lat_addr, w_lat_data;
reg [3:0] w_lat_strb;
reg        rd_active = 1'b0;
reg got_aw, got_w;
wire aw_fire = m_awvalid && m_awready;
wire w_fire = m_wvalid && m_wready;
wire [35:0] wr_payload = got_w ? {w_lat_strb,w_lat_data} : {m_wstrb,m_wdata};
`ifdef HP_STALL
reg [15:0] noise = 16'hac5b;
reg [31:0] held_aw, held_ar;
reg [35:0] held_w;
reg stall_aw=0, stall_ar=0, stall_w=0;
reg logged_stalls=0;
integer addr_first=0, data_first=0, gaps=0;
wire send_beat = noise[7];
always @(posedge clk) if (rst_n) begin
    noise <= {noise[14:0],noise[15]^noise[13]^noise[12]^noise[10]};
    m_awready <= noise[0];
    m_wready <= noise[5];
    m_arready <= noise[9];
    if (stall_aw && (!m_awvalid || held_aw !== m_awaddr)) $fatal(1,"AW stall");
    if (stall_ar && (!m_arvalid || held_ar !== m_araddr)) $fatal(1,"AR stall");
    if (stall_w && (!m_wvalid || held_w !== {m_wstrb,m_wdata})) $fatal(1,"W stall");
    stall_aw <= m_awvalid && !m_awready;
    stall_ar <= m_arvalid && !m_arready;
    stall_w <= m_wvalid && !m_wready;
    held_aw <= m_awaddr;
    held_ar <= m_araddr;
    held_w <= {m_wstrb,m_wdata};
    if (aw_fire && !w_fire && !got_w) addr_first <= addr_first+1;
    if (w_fire && !aw_fire && !got_aw) data_first <= data_first+1;
    if (rd_active && !send_beat) gaps <= gaps+1;
    if (!logged_stalls && addr_first>=8 && data_first>=8 && gaps>=8) begin
        logged_stalls <= 1;
        $display("HP0 stalls covered AW-first=%d W-first=%d R gaps=%d",addr_first,data_first,gaps);
    end
end
`else
wire send_beat = 1'b1;
`endif
reg [31:0] ar_lat_addr;
reg [7:0]  ar_rem;

always @(posedge clk) begin
    if (!rst_n) begin
        got_aw <= 0;
        got_w <= 0;
        m_bvalid  <= 1'b0;
        m_rvalid  <= 1'b0;
        m_rlast   <= 1'b0;
        rd_active <= 1'b0;
    end else begin
        if (m_bvalid && m_bready) m_bvalid <= 1'b0;
        if (aw_fire) begin
            if (got_aw) $fatal(1,"duplicate AW");
            got_aw <= 1;
            aw_lat_addr <= m_awaddr;
        end
        if (w_fire) begin
            if (got_w) $fatal(1,"duplicate W");
            got_w <= 1;
            {w_lat_strb,w_lat_data} <= {m_wstrb,m_wdata};
        end
        if ((got_aw || aw_fire) && (got_w || w_fire)) begin : blk_ddr_wr
            reg [17:0] idx;
            integer lane;
            idx = got_aw ? aw_lat_addr[19:2] : m_awaddr[19:2];
            for (lane=0;lane<4;lane=lane+1)
                if (wr_payload[32+lane]) ddr_mem[idx][8*lane+:8] <= wr_payload[8*lane+:8];
            got_aw <= 0;
            got_w <= 0;
            m_bvalid <= 1'b1;
        end
        if (m_rvalid && !m_rready) begin
            if (m_arvalid && m_arready) $fatal(1,"overlapping reads");
        end else if (!rd_active) begin
            m_rvalid <= 1'b0;
            m_rlast  <= 1'b0;
            if (m_arvalid && m_arready) begin
                rd_active   <= 1'b1;
                ar_lat_addr <= m_araddr;
                ar_rem      <= m_arlen;
            end
        end else if (!send_beat) begin
            m_rvalid <= 0;
            m_rlast <= 0;
        end else begin
            m_rvalid <= 1'b1;
            m_rdata  <= ddr_mem[ar_lat_addr[19:2]];
            m_rlast  <= (ar_rem == 8'd0);
            if (ar_rem == 8'd0) begin
                rd_active <= 1'b0;
            end else begin
                ar_rem      <= ar_rem - 8'd1;
                ar_lat_addr <= ar_lat_addr + 32'd4;
            end
        end
    end
end

// AXI4-Lite helper tasks
task axi_read(input [16:0] addr, output [31:0] val);
    begin
        @(posedge clk);
        s_araddr  <= addr;
        s_arvalid <= 1'b1;
        s_rready  <= 1'b1;
        wait (s_arready);
        @(posedge clk);
        s_arvalid <= 1'b0;
        wait (s_rvalid);
        val = s_rdata;
        @(posedge clk);
        s_rready  <= 1'b0;
    end
endtask

`ifdef IPC_TEST
`define PIPE dut.u_cpu.pipeline_inst
`define IPCWB dut.u_cpu.pipeline_inst.write_inst
integer tick=0, start_tick=0, loops=0, stalls=0, bubbles=0;
always @(posedge clk) begin
    tick = tick + 1;
    if (`IPCWB.wr_ready && `IPCWB.wr_eip==32'h2a) begin
        loops = loops+1;
        if (loops==8) start_tick=tick;
        if (loops==128) $display("IPC: insns=1200 cycles=%0d rd_wait=%0d empty=%0d",tick-start_tick,stalls,bubbles);
    end
    if (loops>=8 && loops<128) begin
        if (`PIPE.read_inst.rd_waiting_all) stalls=stalls+1;
        if (`PIPE.rd_cmd==0) bubbles=bubbles+1;
        if (loops==9) $display("tick=%0d rd=%h stall=%b ex=%h wr=%h", tick,`PIPE.rd_cmd,`PIPE.read_inst.rd_waiting_all,`PIPE.exe_cmd,`IPCWB.wr_cmd);
    end
    if (dut.post_code==8'haa || dut.post_code==8'hee || tick>35000) begin
        if (dut.post_code===8'haa && loops==128) $display("=== ALL IPC TESTS PASSED ===");
        else $display("[FAIL] IPC EIP=%h AX=%h BX=%h loops=%0d",`IPCWB.wr_eip,`IPCWB.eax,`IPCWB.ebx,loops);
        $finish;
    end
end
`endif
`ifdef P5_TEST
`define WB dut.u_cpu.pipeline_inst.write_inst
integer overlap = 0; // issued, including 80 -> 40 MHz handoff
integer trace_left = 420;
reg queued = 0;
always @(posedge clk) begin
    if (dut.fpu_cmd_pend && dut.fpu_busy && !dut.fpu_cmd_sampled && dut.fpu_cmd_modrm_r == 8'he8)
        queued <= 1;
    if (`WB.wr_ready) begin
        if (trace_left > 0) begin
        trace_left = trace_left - 1;
        $display("exc=%h EIP=%h op=%h AX=%h DX=%h Z=%b busy=%b", dut.u_cpu.exc_vector, `WB.wr_eip, `WB.wr_decoder,
                 `WB.eax, `WB.edx, `WB.zflag, dut.fpu_busy);
        end
        if (`WB.wr_decoder[7:0] == 8'h43 && (dut.fpu_busy || dut.fpu_cmd_pend || dut.fpu_cmd_valid)) overlap = overlap + 1;
    end
    if (dut.post_code == 8'hee || dut.post_code == 8'haa) begin
        $display("POST=%h FDIV overlap=%0d/20 queued=%b",dut.post_code,overlap,queued);
        if (dut.post_code == 8'haa && overlap == 20 && queued) $display("=== ALL P5 TESTS PASSED ===");
        else $display("[FAIL] P5");
        $finish;
    end
end
initial begin repeat(30000) @(posedge clk); $display("[FAIL] watchdog"); $finish; end
`endif
`ifdef TRACE_X87
always @(posedge dut.fpu_clk)
    if (dut.fpu_cmd_pend && !dut.fpu_busy)
        $display("FPU %h %h ea=%h st=%h sw=%h",dut.fpu_cmd_op_r,dut.fpu_cmd_modrm_r,dut.fpu_cmd_ea_r,dut.dbg_st0,dut.dbg_sw);
`endif
reg [31:0] id_v, st_v, ch_v;
integer polls, nbytes;
`ifdef BENCH_TEST
reg [71:0] markers;
reg [63:0] stamp, previous;
integer received;
`endif

initial begin
    rst_n = 1'b0;
    repeat (20) @(posedge clk);
    rst_n = 1'b1;
    repeat (10) @(posedge clk);

    axi_read(17'h0002C, id_v);
    $display("[TB486] SoC ID = 0x%08x", id_v);
    if (id_v !== 32'h8048_6087) begin
        $display("[FAIL] Expected ID 0x80486087!");
        $finish;
    end

    nbytes = 0;
    for (polls = 0; polls < 40000; polls = polls + 1) begin
        axi_read(17'h00000, st_v);
`ifdef EXTRA_TEST
        if (st_v[31:24] == 8'hee) $fatal(1,"supplemental checksum failed, marker count %d",nbytes);
`endif
        if (st_v[0]) begin
            axi_read(17'h00004, ch_v);
`ifdef BENCH_TEST
            if (nbytes > 0 && nbytes <= 9) markers = {markers[63:0],ch_v[7:0]};
            if (nbytes >= 10) begin
                received = (nbytes-10) % 8;
                stamp[received*8 +: 8] = ch_v[7:0];
                if (received == 7) begin
                    $display("Benchmark boundary %0d TSC=%0d",(nbytes-10)/8,stamp);
                    if ((^stamp === 1'bx) || (nbytes > 17 && stamp <= previous)) $fatal(1,"TSC order");
                    previous = stamp;
                end
            end
            if (nbytes == 81) begin
                if (markers !== "12345678D") $fatal(1,"UART markers");
                $display("=== ALL BENCH TESTS PASSED ===");
                $finish;
            end
`else
            if (ch_v[7:0] != 8'd13) $write("%c", ch_v[7:0]);
`endif
            nbytes = nbytes + 1;
        end else begin
            repeat (10) @(posedge clk);
        end
        if (st_v[31:24] == 8'hAA && !st_v[0] && nbytes > 600) begin
            $display("\n[TB486] POST = 0x%02x, LED1 = %b, bytes = %0d", st_v[31:24], pl_led1, nbytes);
            $display("=== ALL tb_i486_soc TESTS PASSED ===");
            $finish;
        end
        if (st_v[31:24] == 8'hEE && !st_v[0] && nbytes > 200) begin
            $display("\n[FAIL] POST failed with 0xEE!");
            $finish;
        end
    end
    $display("\n[TIMEOUT] STATUS=0x%08x bytes=%0d", st_v, nbytes);
    $finish;
end

endmodule
