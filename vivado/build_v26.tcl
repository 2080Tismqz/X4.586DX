# ==============================================================================
# build_v26.tcl - Vivado 2026.1 Build for Mizar Z7 (XC7Z020) rev 2.6:
#   - ao486 + P5 extensions @ 80 MHz: 4-way TLB + prefetch_fifo bypass cut + 64 KB L1I
#   - 128 KB Unified BRAM L2 Cache (34 BRAM) + 8-deep Posted Write Buffer + native AXI3 HP0
#   - Slimmed 80-bit Hardware x87 FPU @ 40 MHz (BUFGCE /2):
#       16-DSP 64x64 pipelined mult + 0-ULP Radix-4 FDIV/FSQRT + shared shifters
#   - HDMI1 640x480@60Hz TMDS (isolated 25/125 MHz MMCM) + PS SD0 + QSPI + UART1
# ==============================================================================

set root_dir   [file normalize [file join [file dirname [info script]] ..]]
set build_dir  "$root_dir/build"
set proj_dir   "$build_dir/d26"
set proj_name  "z26"
set part_name  "xc7z020clg400-2"

file mkdir $build_dir/v26

if {[lsearch -exact $argv "-resume-impl"] >= 0} {
    open_project "$proj_dir/$proj_name.xpr"
    if {[get_property NEEDS_REFRESH [get_runs synth_1]]} {error "RTL changed since synthesis"}
} else {
puts "=== Creating Vivado Project $proj_name ($part_name) rev 2.6 (80/40 MHz) ==="
create_project -force $proj_name $proj_dir -part $part_name

set rtl_files [list]
foreach f [lsort [glob "$root_dir/rtl/ao486_common/*.v"]] {
    lappend rtl_files $f
}
set fp [open "$root_dir/rtl/ao486/ao486.qip" r]
while {[gets $fp line] >= 0} {
    if {[regexp {\[file join \$::quartus\(qip_path\)\s+([^\s\]]+)} $line -> rel]} {
        lappend rtl_files "$root_dir/rtl/ao486/$rel"
    }
}
close $fp

lappend rtl_files \
    "$root_dir/rtl/i8087/i8087_pkg.vh" \
    "$root_dir/rtl/i8087/i8087_conv.v" \
    "$root_dir/rtl/i8087/i8087_arith.v" \
    "$root_dir/rtl/i8087/i8087_trans.v" \
    "$root_dir/rtl/i8087/i8087_fpu.v" \
    "$root_dir/rtl/periph/uart_16550_bridge.v" \
    "$root_dir/rtl/periph/pit_8254.v" \
    "$root_dir/rtl/periph/pic_8259.v" \
    "$root_dir/rtl/video/hdmi_text_tmds.v" \
    "$root_dir/rtl/soc/l2_cache_axi.v" \
    "$root_dir/rtl/soc/i486_soc_axi.v"

add_files -fileset sources_1 $rtl_files

set hdr_files [list \
    "$root_dir/rtl/ao486/defines.v" \
    "$root_dir/rtl/ao486/startup_default.v" \
]
foreach f [lsort [glob "$root_dir/rtl/ao486/autogen/*.v"]] {
    lappend hdr_files $f
}
add_files -fileset sources_1 $hdr_files
foreach f $hdr_files {
    set_property file_type {Verilog Header} [get_files -of_objects [get_filesets sources_1] $f]
}
set_property file_type {Verilog Header} [get_files -of_objects [get_filesets sources_1] *i8087_pkg.vh]

add_files -fileset sources_1 [list \
    "$root_dir/sw/bios_rom.hex" \
    "$root_dir/rtl/video/font8x16.hex" \
]
set_property file_type {Memory Initialization Files} [get_files -of_objects [get_filesets sources_1] *bios_rom.hex]
set_property file_type {Memory Initialization Files} [get_files -of_objects [get_filesets sources_1] *font8x16.hex]

set_property include_dirs [list \
    "$root_dir/rtl/ao486" \
    "$root_dir/rtl/ao486/autogen" \
    "$root_dir/rtl/ao486/commands" \
    "$root_dir/rtl/i8087" \
    "$root_dir/rtl/video" \
    "$root_dir/sw" \
] [get_filesets sources_1]

add_files -fileset constrs_1 [list "$root_dir/constraints/mizar_z7_7z020.xdc"]
update_compile_order -fileset sources_1

puts "=== Creating Block Design: system_v26 (80 MHz FCLK0) ==="
create_bd_design "system_v26"

create_bd_cell -type ip -vlnv xilinx.com:ip:processing_system7:5.5 ps7
set_property -dict [list \
    CONFIG.PCW_CRYSTAL_PERIPHERAL_FREQMHZ {33.333333} \
    CONFIG.PCW_PRESET_BANK0_VOLTAGE {LVCMOS 3.3V} \
    CONFIG.PCW_PRESET_BANK1_VOLTAGE {LVCMOS 1.8V} \
    CONFIG.PCW_UIPARAM_DDR_ENABLE {1} \
    CONFIG.PCW_UIPARAM_DDR_PARTNO {MT41J256M16 RE-125} \
    CONFIG.PCW_UIPARAM_DDR_BUS_WIDTH {32 Bit} \
    CONFIG.PCW_QSPI_PERIPHERAL_ENABLE {1} \
    CONFIG.PCW_QSPI_QSPI_IO {MIO 1 .. 6} \
    CONFIG.PCW_QSPI_GRP_SINGLE_SS_ENABLE {1} \
    CONFIG.PCW_QSPI_GRP_FBCLK_ENABLE {0} \
    CONFIG.PCW_SD0_PERIPHERAL_ENABLE {1} \
    CONFIG.PCW_SD0_SD0_IO {MIO 40 .. 45} \
    CONFIG.PCW_UART1_PERIPHERAL_ENABLE {1} \
    CONFIG.PCW_UART1_UART1_IO {MIO 48 .. 49} \
    CONFIG.PCW_UART1_BAUD_RATE {115200} \
    CONFIG.PCW_USE_M_AXI_GP0 {1} \
    CONFIG.PCW_USE_S_AXI_HP0 {1} \
    CONFIG.PCW_S_AXI_HP0_DATA_WIDTH {32} \
    CONFIG.PCW_EN_CLK0_PORT {1} \
    CONFIG.PCW_FPGA0_PERIPHERAL_FREQMHZ {80} \
    CONFIG.PCW_EN_RST0_PORT {1} \
] [get_bd_cells ps7]

make_bd_intf_pins_external [get_bd_intf_pins ps7/DDR]
set_property name DDR [get_bd_intf_ports DDR_0]
make_bd_intf_pins_external [get_bd_intf_pins ps7/FIXED_IO]
set_property name FIXED_IO [get_bd_intf_ports FIXED_IO_0]

create_bd_cell -type module -reference i486_soc_axi i486_soc_0
set_property -dict [list \
    CONFIG.BIOS_HEX_FILE "$root_dir/sw/bios_rom.hex" \
    CONFIG.FONT_HEX_FILE "$root_dir/rtl/video/font8x16.hex" \
] [get_bd_cells i486_soc_0]

create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:5.0 rst_ps7_80M

create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect:1.0 axi_smc_gp0
set_property -dict [list CONFIG.NUM_SI {1} CONFIG.NUM_MI {1}] [get_bd_cells axi_smc_gp0]


connect_bd_net [get_bd_pins ps7/FCLK_CLK0] \
    [get_bd_pins ps7/M_AXI_GP0_ACLK] \
    [get_bd_pins ps7/S_AXI_HP0_ACLK] \
    [get_bd_pins rst_ps7_80M/slowest_sync_clk] \
    [get_bd_pins axi_smc_gp0/aclk] \
    [get_bd_pins i486_soc_0/S_AXI_ACLK]

connect_bd_net [get_bd_pins ps7/FCLK_RESET0_N] [get_bd_pins rst_ps7_80M/ext_reset_in]
connect_bd_net [get_bd_pins rst_ps7_80M/peripheral_aresetn] \
    [get_bd_pins axi_smc_gp0/aresetn] \
    [get_bd_pins i486_soc_0/S_AXI_ARESETN]

connect_bd_intf_net [get_bd_intf_pins ps7/M_AXI_GP0]     [get_bd_intf_pins axi_smc_gp0/S00_AXI]
connect_bd_intf_net [get_bd_intf_pins axi_smc_gp0/M00_AXI] [get_bd_intf_pins i486_soc_0/S_AXI]


connect_bd_intf_net [get_bd_intf_pins i486_soc_0/M_AXI_MEM] [get_bd_intf_pins ps7/S_AXI_HP0]

foreach p {pl_clk_50m pl_key1 pl_led1 pl_led2 pl_led3 pl_led4 hdmi_clk_p hdmi_clk_n hdmi_d0_p hdmi_d0_n hdmi_d1_p hdmi_d1_n hdmi_d2_p hdmi_d2_n hdmi_out_en} {
    set dir [get_property DIR [get_bd_pins i486_soc_0/$p]]
    create_bd_port -dir $dir $p
    connect_bd_net [get_bd_ports $p] [get_bd_pins i486_soc_0/$p]
}

assign_bd_address -offset 0x43C00000 -range 128K -target_address_space [get_bd_addr_spaces ps7/Data] [get_bd_addr_segs i486_soc_0/S_AXI/reg0]
assign_bd_address -offset 0x00000000 -range 1G   -target_address_space [get_bd_addr_spaces i486_soc_0/M_AXI_MEM] [get_bd_addr_segs ps7/S_AXI_HP0/HP0_DDR_LOWOCM]

validate_bd_design
save_bd_design

set bd_file [get_files system_v26.bd]
set_property synth_checkpoint_mode None $bd_file
generate_target all $bd_file
set ps_init "$proj_dir/${proj_name}.gen/sources_1/bd/system_v26/ip/system_v26_ps7_0/ps7_init.tcl"
file copy -force $ps_init "$build_dir/ps7_init_v26.tcl"
make_wrapper -files $bd_file -top
set wrapper_file "$proj_dir/${proj_name}.gen/sources_1/bd/system_v26/hdl/system_v26_wrapper.v"
add_files -norecurse $wrapper_file
set_property top system_v26_wrapper [current_fileset]
update_compile_order -fileset sources_1

if {[lsearch -exact $argv "-bd-only"] >= 0} {exit}
set_property strategy {Vivado Synthesis Defaults} [get_runs synth_1]
set_property STEPS.SYNTH_DESIGN.ARGS.RESOURCE_SHARING auto [get_runs synth_1]
add_files -fileset constrs_1 "$root_dir/constraints/margin_v25.xdc"
set_property USED_IN_SYNTHESIS false [get_files *margin_v25.xdc]
set_property PROCESSING_ORDER LATE [get_files *margin_v25.xdc]
set_property strategy Performance_ExplorePostRoutePhysOpt [get_runs impl_1]

# Set process limits separately from the number of concurrent runs.
source "$root_dir/vivado/configure_threads_v24.tcl"
puts "=== Launching rev 2.6 (80/40 MHz) Synthesis ==="
launch_runs synth_1 -jobs 8
wait_on_run synth_1
if {[get_property PROGRESS [get_runs synth_1]] != "100%"} {
    error "ERROR: rev 2.6 Synthesis failed!"
}

open_run synth_1
report_utilization -hierarchical -hierarchical_depth 10 -file "$build_dir/v26/synth_b_hier.rpt"
report_timing -max_paths 100 -nworst 1 -file "$build_dir/v26/synth_b_top.rpt"
report_timing_summary -file "$build_dir/v26/synth_summary.rpt"
report_clocks -file "$build_dir/v26/clocks.rpt"
close_design
if {[lsearch -exact $argv "-synth-only"] >= 0} {
    exit
}
}
puts "=== Launching rev 2.6 (80/40 MHz) Implementation ==="

launch_runs impl_1 -jobs 8
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] != "100%"} {
    error "ERROR: rev 2.6 Implementation / write_bitstream failed!"
}

open_run impl_1
# Remove only the additional implementation guard band before reporting.
foreach c {clk_fpga_0 fpu_clk} {
    set_clock_uncertainty -setup 0 [get_clocks $c]
    set_clock_uncertainty -hold 0 [get_clocks $c]
}
report_utilization -file "$build_dir/utilization_v26.rpt"
report_utilization -hierarchical -hierarchical_depth 5 -file "$build_dir/util_hier_v26.rpt"
report_timing_summary -file "$build_dir/timing_summary_v26.rpt"

source "$root_dir/vivado/signoff_v26.tcl"
write_bitstream -force "$build_dir/i486_8087_soc_v26.bit"
# write_hw_platform looks up the .bit in the implementation run.
# Install only the gated bitstream, keeping its contents identical to JTAG.
file copy -force "$build_dir/i486_8087_soc_v26.bit" [get_property DIRECTORY [get_runs impl_1]]/system_v26_wrapper.bit
write_hw_platform -fixed -include_bit -force -file "$build_dir/system_v26.xsa"

puts "=== rev 2.6 BUILD COMPLETE: $build_dir/i486_8087_soc_v26.bit ==="
exit
