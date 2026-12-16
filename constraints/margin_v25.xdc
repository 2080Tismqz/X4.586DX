# Implementation margin only, over the 1:1 80 MHz clock definition (covers both Tetrium CPU and i86767 FPU).
set_clock_uncertainty -setup 0.200 [get_clocks clk_fpga_0]
set_clock_uncertainty -hold 0.065 [get_clocks clk_fpga_0]
