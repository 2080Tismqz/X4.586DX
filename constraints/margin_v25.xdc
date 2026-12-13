# Implementation margin only, over the unchanged 80/40 MHz clock definitions.
set_clock_uncertainty -setup 0.200 [get_clocks clk_fpga_0]
set_clock_uncertainty -setup 0.250 [get_clocks fpu_clk]
set_clock_uncertainty -hold 0.065 [get_clocks clk_fpga_0]
set_clock_uncertainty -hold 0.065 [get_clocks fpu_clk]
