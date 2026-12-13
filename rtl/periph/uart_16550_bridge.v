// uart_16550_bridge.v - PC COM1 (0x3F8..0x3FF) bridged to AXI FIFOs
// CPU side: 8-bit 16550-compatible I/O registers
// AXI side: 2048B TX FIFO (BRAM) + 256B RX FIFO
`timescale 1ns/1ps

module uart_16550_bridge (
    input  wire        clk,
    input  wire        rst_n,

    // 8086 I/O interface (0x3F8..0x3FF -> addr[2:0])
    input  wire        io_cs,
    input  wire [2:0]  io_addr,
    input  wire        io_rd,
    input  wire        io_wr,
    input  wire [7:0]  io_wdata,
    output reg  [7:0]  io_rdata,
    output wire        irq,

    // AXI bridge side
    input  wire        fifo_clr,
    input  wire        tx_pop,
    output reg  [7:0]  tx_pop_data,
    output reg         tx_pop_valid,
    output wire        tx_empty,
    output wire [11:0] tx_count,

    input  wire        rx_push,
    input  wire [7:0]  rx_push_data,
    output wire        rx_full,
    output wire [8:0]  rx_count,

    // Activity indicator pulse
    output wire        uart_act
);

// 16550 registers
reg [7:0] ier;
reg [7:0] lcr;
reg [7:0] mcr;
reg [7:0] scr;
reg [7:0] dll;
reg [7:0] dlm;
wire dlab = lcr[7];

// TX FIFO: 2048 x 8 (infers 1 BRAM18E1)
reg [7:0]  tx_mem [0:2047];
reg [10:0] tx_wptr;
reg [10:0] tx_rptr;
reg [11:0] tx_cnt;
wire       tx_full = (tx_cnt == 12'd2048);
assign     tx_empty = (tx_cnt == 12'd0);
assign     tx_count = tx_cnt;

// RX FIFO: 256 x 8
reg [7:0] rx_mem [0:255];
reg [7:0] rx_wptr;
reg [7:0] rx_rptr;
reg [8:0] rx_cnt;
wire      rx_empty = (rx_cnt == 9'd0);
assign    rx_full  = (rx_cnt == 9'd256);
assign    rx_count = rx_cnt;

wire cpu_tx_wr = io_cs && io_wr && (io_addr == 3'd0) && !dlab;
wire cpu_rx_rd = io_cs && io_rd && (io_addr == 3'd0) && !dlab;

wire do_tx_push = cpu_tx_wr && !tx_full;
wire do_tx_pop  = tx_pop && !tx_empty;
wire do_rx_push = rx_push && !rx_full;
wire do_rx_rd   = cpu_rx_rd && !rx_empty;

assign uart_act = do_tx_push | do_rx_push;

// Interrupt logic: RX data available (IER[0]) or THRE (IER[1])
wire irq_rx = ier[0] & ~rx_empty;
wire irq_tx = ier[1] & ~tx_full;
assign irq  = irq_rx | irq_tx;

wire [7:0] lsr = {1'b0, ~tx_full, ~tx_full, 1'b0, 1'b0, 1'b0, 1'b0, ~rx_empty};
wire [7:0] iir = irq_rx ? 8'h04 : (irq_tx ? 8'h02 : 8'h01);

always @(posedge clk) begin
    if (!rst_n) begin
        ier          <= 8'h00;
        lcr          <= 8'h03; // 8N1
        mcr          <= 8'h00;
        scr          <= 8'h00;
        dll          <= 8'h01;
        dlm          <= 8'h00;
        tx_wptr      <= 11'd0;
        tx_rptr      <= 11'd0;
        tx_cnt       <= 12'd0;
        tx_pop_data  <= 8'd0;
        tx_pop_valid <= 1'b0;
        rx_wptr      <= 8'd0;
        rx_rptr      <= 8'd0;
        rx_cnt       <= 9'd0;
        io_rdata     <= 8'h00;
    end else begin
        // Default AXI TX pop response
        tx_pop_valid <= 1'b0;

        if (fifo_clr) begin
            tx_wptr <= 11'd0;
            tx_rptr <= 11'd0;
            tx_cnt  <= 12'd0;
            rx_wptr <= 8'd0;
            rx_rptr <= 8'd0;
            rx_cnt  <= 9'd0;
        end else begin
            // TX FIFO push/pop
            if (do_tx_push) begin
                tx_mem[tx_wptr] <= io_wdata;
                tx_wptr <= tx_wptr + 11'd1;
            end
            if (tx_pop) begin
                tx_pop_valid <= !tx_empty;
                if (!tx_empty) begin
                    tx_pop_data <= tx_mem[tx_rptr];
                    tx_rptr     <= tx_rptr + 11'd1;
                end else begin
                    tx_pop_data <= 8'd0;
                end
            end
            tx_cnt <= tx_cnt + (do_tx_push ? 12'd1 : 12'd0) - (do_tx_pop ? 12'd1 : 12'd0);

            // RX FIFO push/pop
            if (do_rx_push) begin
                rx_mem[rx_wptr] <= rx_push_data;
                rx_wptr <= rx_wptr + 8'd1;
            end
            if (do_rx_rd) begin
                rx_rptr <= rx_rptr + 8'd1;
            end
            rx_cnt <= rx_cnt + (do_rx_push ? 9'd1 : 9'd0) - (do_rx_rd ? 9'd1 : 9'd0);
        end

        // CPU Register Writes
        if (io_cs && io_wr) begin
            case (io_addr)
                3'd0: if (dlab) dll <= io_wdata;
                3'd1: if (dlab) dlm <= io_wdata; else ier <= io_wdata & 8'h0F;
                3'd2: begin
                    // FCR: bit 1 clears RX FIFO, bit 2 clears TX FIFO
                    if (io_wdata[1]) begin rx_wptr <= 8'd0; rx_rptr <= 8'd0; rx_cnt <= 9'd0; end
                    if (io_wdata[2]) begin tx_wptr <= 11'd0; tx_rptr <= 11'd0; tx_cnt <= 12'd0; end
                end
                3'd3: lcr <= io_wdata;
                3'd4: mcr <= io_wdata;
                3'd7: scr <= io_wdata;
                default: ;
            endcase
        end

        // CPU Register Reads (1-cycle registered)
        if (io_cs && io_rd) begin
            case (io_addr)
                3'd0: io_rdata <= dlab ? dll : (rx_empty ? 8'h00 : rx_mem[rx_rptr]);
                3'd1: io_rdata <= dlab ? dlm : ier;
                3'd2: io_rdata <= iir;
                3'd3: io_rdata <= lcr;
                3'd4: io_rdata <= mcr;
                3'd5: io_rdata <= lsr;
                3'd6: io_rdata <= 8'hB0; // DCD/DSR/CTS active
                3'd7: io_rdata <= scr;
            endcase
        end
    end
end

endmodule
