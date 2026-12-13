# ==============================================================================
# mizar_z7_7z020.xdc - MicroPhase Mizar Z7 (XC7Z020-2CLG400I) v2.0 PL Constraints
# Verified against Mizar_Z7_7010_7020_原理图_V1.1.pdf (Pages 5, 12, 14, 15)
# and Mizar_Z7_7Z020.xdc.
# ==============================================================================

# 50 MHz PL Oscillator (Page 15, H16, Bank 35 3.3V)
set_property PACKAGE_PIN H16 [get_ports pl_clk_50m]
set_property IOSTANDARD LVCMOS33 [get_ports pl_clk_50m]
create_clock -period 20.000 -name pl_clk_50m [get_ports pl_clk_50m]

# PL_KEY1 Active-Low Reset Button (Page 14, R19, Bank 34 3.3V)
set_property PACKAGE_PIN R19 [get_ports pl_key1]
set_property IOSTANDARD LVCMOS33 [get_ports pl_key1]
set_false_path -from [get_ports pl_key1]

# PL_LED1..4 Active-Low Status LEDs (Page 14)
set_property PACKAGE_PIN G14 [get_ports pl_led1]
set_property IOSTANDARD LVCMOS33 [get_ports pl_led1]
set_property PACKAGE_PIN C20 [get_ports pl_led2]
set_property IOSTANDARD LVCMOS33 [get_ports pl_led2]
set_property PACKAGE_PIN B20 [get_ports pl_led3]
set_property IOSTANDARD LVCMOS33 [get_ports pl_led3]
set_property PACKAGE_PIN H17 [get_ports pl_led4]
set_property IOSTANDARD LVCMOS33 [get_ports pl_led4]
set_false_path -to [get_ports {pl_led1 pl_led2 pl_led3 pl_led4}]

# HDMI1 TX TMDS Differential Output (Page 12, Bank 35 3.3V)
set_property PACKAGE_PIN K17 [get_ports hdmi_clk_p]
set_property PACKAGE_PIN K18 [get_ports hdmi_clk_n]
set_property PACKAGE_PIN G19 [get_ports hdmi_d0_p]
set_property PACKAGE_PIN G20 [get_ports hdmi_d0_n]
set_property PACKAGE_PIN F19 [get_ports hdmi_d1_p]
set_property PACKAGE_PIN F20 [get_ports hdmi_d1_n]
set_property PACKAGE_PIN D19 [get_ports hdmi_d2_p]
set_property PACKAGE_PIN D20 [get_ports hdmi_d2_n]
set_property IOSTANDARD TMDS_33 [get_ports {hdmi_clk_p hdmi_clk_n hdmi_d0_p hdmi_d0_n hdmi_d1_p hdmi_d1_n hdmi_d2_p hdmi_d2_n}]

set_property PACKAGE_PIN M20 [get_ports hdmi_out_en]
set_property IOSTANDARD LVCMOS33 [get_ports hdmi_out_en]
set_false_path -to [get_ports hdmi_out_en]

# Synchronous divide-by-2 clock for 80-bit x87 FPU via BUFGCE (80 MHz / 2 = 40 MHz, 25 ns)
create_generated_clock -name fpu_clk -source [get_pins -hier *u_fpu_bufgce/I] -edges {1 2 5} [get_pins -hier *u_fpu_bufgce/O]

# Asynchronous clock groups between Zynq FCLK0 (80 MHz + fpu_clk) and PL 50 MHz / MMCM pixel clocks
set_clock_groups -asynchronous -group [get_clocks -include_generated_clocks clk_fpga_0] -group [get_clocks -include_generated_clocks pl_clk_50m]
