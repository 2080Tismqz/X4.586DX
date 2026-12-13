// Appended to the SoC testbench by build.py. No synthesis hooks.
`define W dut.u_cpu.pipeline_inst.write_inst
`define F dut.u_fpu
integer ticks=0;
reg retiring, micro;
reg [31:0] old_eip, target, issue_ip;
integer accepted_fp=0, completed_fp=0;
always @(posedge dut.fpu_clk)
    if (`F.cmd_valid && !dut.fpu_busy) accepted_fp <= accepted_fp + 1;

task automatic fp_snapshot;
    integer k;
    begin
        $write("%x %x %x",`F.dbg_sw,`F.dbg_cw,`F.dbg_tw);
        for(k=0;k<8;k=k+1) $write(" %x",`F.st_reg[(`F.top+k)&7]);
        $display("");
    end
endtask
reg [15:0] op;
reg [6:0] cmd;
reg [3:0] size;
wire [31:0] flags = {10'd0,`W.idflag,2'b00,`W.acflag,`W.vmflag,`W.rflag,
    1'b0,`W.ntflag,`W.iopl,`W.oflag,`W.dflag,`W.iflag,`W.tflag,`W.sflag,
    `W.zflag,1'b0,`W.aflag,1'b0,`W.pflag,1'b1,`W.cflag};
initial begin
    repeat (32) @(negedge clk);
    rst_n = 1;
end
always @(posedge clk) begin
    ticks <= ticks + 1;
    retiring <= `W.wr_finished && !`W.wr_reset;
    micro <= `W.wr_ready;
    if (`W.w_load)
        issue_ip <= dut.u_cpu.pipeline_inst.exe_eip - {28'd0,dut.u_cpu.pipeline_inst.exe_consumed};
    old_eip <= issue_ip;
    target <= `W.wr_eip;
    op <= `W.wr_decoder[15:0];
    cmd <= `W.wr_cmd;
    size <= `W.wr_consumed;
    if (`W.write_done && !`W.write_page_fault && !`W.write_ac_fault && !`W.wr_reset)
        $display("M %x %x %x %x",ticks,`W.write_address,`W.write_data,(1<<`W.write_length)-1);
    if (dut.u_cpu.exc_init)
        $display("X %x %x %x %x",ticks,dut.u_cpu.exc_vector,dut.u_cpu.exc_eip,dut.u_cpu.eip);
end

always @(negedge clk) begin
    if (!dut.fpu_busy && completed_fp < accepted_fp) begin
        completed_fp = completed_fp + 1;
        $write("F %x ",ticks);
        fp_snapshot();
    end
    if (retiring || (micro && $test$plusargs("micro"))) begin
        $write("%s %x %x %x %x %x %x %x ",retiring?"R":"U",ticks,old_eip,dut.u_cpu.eip,target,op,cmd,size);
        $write("%x %x %x %x %x %x %x %x %x ",`W.eax,`W.ecx,`W.edx,`W.ebx,`W.esp,`W.ebp,`W.esi,`W.edi,flags);
        $write("%x ",dut.fpu_busy||dut.fpu_cmd_pend||dut.fpu_cmd_valid);
        fp_snapshot();
    end
    if (((dut.post_code==8'haa || dut.post_code==8'hee) && retiring && op[7:0]==8'he6) || ticks>3000000) begin
        $display("END %x %x",ticks,dut.post_code);
        $finish;
    end
end
endmodule
