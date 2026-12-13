// pit_8254.v - Minimal PC-compatible 8254 PIT (ports 0x40..0x43)
`timescale 1ns/1ps

module pit_8254 (
    input  wire       clk,       // 50 MHz
    input  wire       rst_n,
    input  wire       io_cs,
    input  wire [1:0] io_addr,
    input  wire       io_rd,
    input  wire       io_wr,
    input  wire [7:0] io_wdata,
    output reg  [7:0] io_rdata,
    output reg        irq0
);

// ~1.193182 MHz tick from 50 MHz (50e6 / 42 = 1.190476 MHz)
reg [5:0]  div_cnt;
wire       pit_tick = (div_cnt == 6'd41);

reg [15:0] reload [0:2];
reg [15:0] count  [0:2];
reg [15:0] latch  [0:2];
reg        latched[0:2];
reg [1:0]  rw_mode[0:2]; // 1=LSB, 2=MSB, 3=LSB/MSB
reg        wr_hi  [0:2];
reg        rd_hi  [0:2];
reg [2:0]  mode   [0:2];

integer ch;

always @(posedge clk) begin
    if (!rst_n) begin
        div_cnt  <= 6'd0;
        io_rdata <= 8'd0;
        irq0     <= 1'b0;
        for (ch = 0; ch < 3; ch = ch + 1) begin
            reload[ch]  <= 16'hFFFF;
            count[ch]   <= 16'hFFFF;
            latch[ch]   <= 16'h0000;
            latched[ch] <= 1'b0;
            rw_mode[ch] <= 2'd3;
            wr_hi[ch]   <= 1'b0;
            rd_hi[ch]   <= 1'b0;
            mode[ch]    <= 3'd3;
        end
    end else begin
        irq0 <= 1'b0;
        div_cnt <= pit_tick ? 6'd0 : (div_cnt + 6'd1);

        if (pit_tick) begin
            for (ch = 0; ch < 3; ch = ch + 1) begin
                if (count[ch] <= 16'd1) begin
                    count[ch] <= (reload[ch] == 16'd0) ? 16'hFFFF : reload[ch];
                    if (ch == 0) irq0 <= 1'b1;
                end else begin
                    count[ch] <= count[ch] - 16'd1;
                end
            end
        end

        if (io_cs && io_wr) begin
            if (io_addr == 2'd3) begin
                if (io_wdata[7:6] != 2'd3) begin
                    if (io_wdata[5:4] == 2'd0) begin
                        latch[io_wdata[7:6]]   <= count[io_wdata[7:6]];
                        latched[io_wdata[7:6]] <= 1'b1;
                        rd_hi[io_wdata[7:6]]   <= 1'b0;
                    end else begin
                        rw_mode[io_wdata[7:6]] <= io_wdata[5:4];
                        mode[io_wdata[7:6]]    <= io_wdata[3:1];
                        wr_hi[io_wdata[7:6]]   <= 1'b0;
                        rd_hi[io_wdata[7:6]]   <= 1'b0;
                    end
                end
            end else begin
                case (rw_mode[io_addr])
                    2'd1: begin
                        reload[io_addr][7:0] <= io_wdata;
                        count[io_addr][7:0]  <= io_wdata;
                    end
                    2'd2: begin
                        reload[io_addr][15:8] <= io_wdata;
                        count[io_addr][15:8]  <= io_wdata;
                    end
                    default: begin
                        if (!wr_hi[io_addr]) begin
                            reload[io_addr][7:0] <= io_wdata;
                            wr_hi[io_addr]       <= 1'b1;
                        end else begin
                            reload[io_addr][15:8] <= io_wdata;
                            count[io_addr]        <= {io_wdata, reload[io_addr][7:0]};
                            wr_hi[io_addr]        <= 1'b0;
                        end
                    end
                endcase
            end
        end

        if (io_cs && io_rd && io_addr != 2'd3) begin : blk_pit_rd
            reg [15:0] cur_v;
            cur_v = latched[io_addr] ? latch[io_addr] : count[io_addr];
            case (rw_mode[io_addr])
                2'd1: begin io_rdata <= cur_v[7:0]; latched[io_addr] <= 1'b0; end
                2'd2: begin io_rdata <= cur_v[15:8]; latched[io_addr] <= 1'b0; end
                default: begin
                    if (!rd_hi[io_addr]) begin
                        io_rdata       <= cur_v[7:0];
                        rd_hi[io_addr] <= 1'b1;
                    end else begin
                        io_rdata        <= cur_v[15:8];
                        rd_hi[io_addr]  <= 1'b0;
                        latched[io_addr]<= 1'b0;
                    end
                end
            endcase
        end
    end
end

endmodule
