// pic_8259.v - Minimal PC-compatible 8259A PIC (ports 0x20..0x21)
`timescale 1ns/1ps

module pic_8259 (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       io_cs,
    input  wire       io_addr,   // 0=0x20, 1=0x21
    input  wire       io_rd,
    input  wire       io_wr,
    input  wire [7:0] io_wdata,
    output reg  [7:0] io_rdata,

    input  wire [7:0] irq_in,
    output wire       intr,
    input  wire       inta,
    output reg  [7:0] inta_vec
);

reg [7:0] irr;
reg [7:0] isr;
reg [7:0] imr;
reg [7:0] icw2;
reg [1:0] init_state; // 0=ready, 1=expect ICW2, 2=expect ICW4
reg       need_icw4;
reg       read_isr;
reg [7:0] irq_prev;

wire [7:0] pending = irr & ~imr;
assign intr = |(pending & ~isr);

function automatic [2:0] prio_enc(input [7:0] v);
    integer k;
    reg found;
    begin
        prio_enc = 3'd7;
        found = 1'b0;
        for (k = 0; k < 8; k = k + 1) begin
            if (!found && v[k]) begin
                prio_enc = k[2:0];
                found = 1'b1;
            end
        end
    end
endfunction

wire [2:0] top_irq = prio_enc(pending);

always @(posedge clk) begin
    if (!rst_n) begin
        irr        <= 8'h00;
        isr        <= 8'h00;
        imr        <= 8'hFF; // Masked until software enables
        icw2       <= 8'h08; // Standard PC vector base 08h
        init_state <= 2'd0;
        need_icw4  <= 1'b0;
        read_isr   <= 1'b0;
        irq_prev   <= 8'h00;
        io_rdata   <= 8'h00;
        inta_vec   <= 8'h08;
    end else begin
        irq_prev <= irq_in;
        // Edge-triggered capture on rising edge of irq_in
        irr <= irr | (irq_in & ~irq_prev);

        if (inta) begin
            inta_vec <= {icw2[7:3], top_irq};
            irr[top_irq] <= 1'b0;
            isr[top_irq] <= 1'b1;
        end

        if (io_cs && io_wr) begin
            if (!io_addr) begin
                if (io_wdata[4]) begin
                    // ICW1
                    init_state <= 2'd1;
                    need_icw4  <= io_wdata[0];
                    imr        <= 8'h00;
                    isr        <= 8'h00;
                    irr        <= 8'h00;
                end else if (!io_wdata[3]) begin
                    // OCW2: EOI
                    if (io_wdata[7:5] == 3'b001) begin
                        // Non-specific EOI: clear highest priority ISR bit
                        if (isr != 8'h00)
                            isr[prio_enc(isr)] <= 1'b0;
                    end else if (io_wdata[7:5] == 3'b011) begin
                        // Specific EOI
                        isr[io_wdata[2:0]] <= 1'b0;
                    end
                end else begin
                    // OCW3
                    if (io_wdata[1]) read_isr <= io_wdata[0];
                end
            end else begin
                case (init_state)
                    2'd1: begin
                        icw2       <= io_wdata;
                        init_state <= need_icw4 ? 2'd2 : 2'd0;
                    end
                    2'd2: init_state <= 2'd0; // ICW4 (skip ICW3 since SNGL=1)
                    default: imr <= io_wdata; // OCW1
                endcase
            end
        end

        if (io_cs && io_rd) begin
            io_rdata <= io_addr ? imr : (read_isr ? isr : irr);
        end
    end
end

endmodule
