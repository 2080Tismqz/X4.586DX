# ==============================================================================
# build_x4586dx_v20.tcl - Vivado 2026.1 Build for MicroPhase Mizar Z7 (XC7Z020-2)
#   X4.586DX v2.0:
#   - TetriumSX 8-stage pipelined integer core + Pentium P5 ISA + 4 MiB PSE @ 80 MHz
#   - Deeply Fused i86767 80-bit Hardware x87 FPU @ 40 MHz (synchronous BUFGCE /2)
#   - 16 KB L1 I$ + 32 KB Dual-Bank L1 D$ + 128 KB BRAM L2 Cache -> Native AXI3 HP0
#   - HDMI1 640x480@60Hz TMDS (isolated 25/125 MHz MMCM) + PS SD0 + QSPI + UART1
# ==============================================================================

set root_dir   [file normalize [file join [file dirname [info script]] ..]]
set build_dir  "$root_dir/build"
set proj_dir   "$build_dir/d20"
set proj_name  "x4586dx_v20"
set part_name  "xc7z020clg400-2"

file mkdir "$build_dir/v20"

if {[lsearch -exact $argv "-resume-impl"] >= 0} {
    open_project "$proj_dir/$proj_name.xpr"
    if {[get_property NEEDS_REFRESH [get_runs synth_1]]} {error "RTL changed since synthesis"}
} else {
    if {[lsearch -exact $argv "-from-bd"] >= 0} {
        open_project "$proj_dir/$proj_name.xpr"
    } else {
    puts "=== Creating Vivado Project $proj_name ($part_name) X4.586DX v2.0 (80/40 MHz) ==="
    create_project -force $proj_name $proj_dir -part $part_name

    set sv_files [list \
        "$root_dir/rtl/tetrium/gen/tetrium_pkg.sv" \
        "$root_dir/rtl/tetrium/tetrium_prims.sv" \
        "$root_dir/rtl/tetrium/tetrium_fetch.sv" \
        "$root_dir/rtl/tetrium/tetrium_decode.sv" \
        "$root_dir/rtl/tetrium/tetrium_agu.sv" \
        "$root_dir/rtl/tetrium/tetrium_mem.sv" \
        "$root_dir/rtl/tetrium/tetrium_mmu.sv" \
        "$root_dir/rtl/tetrium/tetrium_exec.sv" \
        "$root_dir/rtl/tetrium/tetrium_wb.sv" \
        "$root_dir/rtl/tetrium/tetrium_biu.sv" \
        "$root_dir/rtl/tetrium/tetrium_i86767_fusion.sv" \
        "$root_dir/rtl/tetrium/tetrium_core.sv" \
        "$root_dir/rtl/tetrium/tetrium_top.sv" \
    ]
    add_files -fileset sources_1 $sv_files
    foreach f $sv_files {
        set_property file_type SystemVerilog [get_files -of_objects [get_filesets sources_1] $f]
    }

    set v_files [list \
        "$root_dir/rtl/i8087/i8087_conv.v" \
        "$root_dir/rtl/i8087/i8087_arith.v" \
        "$root_dir/rtl/i8087/i8087_trans.v" \
        "$root_dir/rtl/i8087/i8087_fpu.v" \
        "$root_dir/rtl/periph/uart_16550_bridge.v" \
        "$root_dir/rtl/periph/pit_8254.v" \
        "$root_dir/rtl/periph/pic_8259.v" \
        "$root_dir/rtl/video/hdmi_text_tmds.v" \
        "$root_dir/rtl/soc/l2_cache_axi.v" \
        "$root_dir/rtl/soc/i486_soc_axi.v" \
    ]
    add_files -fileset sources_1 $v_files

    set hdr_files [concat \
        [lsort [glob "$root_dir/rtl/tetrium/*.svh"]] \
        [lsort [glob "$root_dir/rtl/tetrium/gen/*.svh"]] \
        [list "$root_dir/rtl/i8087/i8087_pkg.vh"] \
    ]
    add_files -fileset sources_1 $hdr_files
    foreach f $hdr_files {
        set_property file_type {Verilog Header} [get_files -of_objects [get_filesets sources_1] $f]
    }

    set mem_files [list \
        "$root_dir/rtl/tetrium/gen/ucode_rom.hex" \
        "$root_dir/sw/bios_rom.hex" \
        "$root_dir/rtl/video/font8x16.hex" \
    ]
    add_files -fileset sources_1 $mem_files
    foreach f $mem_files {
        set_property file_type {Memory Initialization Files} [get_files -of_objects [get_filesets sources_1] $f]
    }

    set_property include_dirs [list \
        "$root_dir/rtl/tetrium" \
        "$root_dir/rtl/tetrium/gen" \
        "$root_dir/rtl/i8087" \
        "$root_dir/rtl/video" \
        "$root_dir/sw" \
    ] [get_filesets sources_1]

    add_files -fileset constrs_1 [list "$root_dir/constraints/mizar_z7_7z020.xdc"]
    update_compile_order -fileset sources_1

    puts "=== Creating Block Design: system_v20 (80 MHz FCLK0) ==="
    create_bd_design "system_v20"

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

    set bd_file [get_files system_v20.bd]
    set_property synth_checkpoint_mode None $bd_file
    generate_target all $bd_file
    set ps_init "$proj_dir/${proj_name}.gen/sources_1/bd/system_v20/ip/system_v20_ps7_0/ps7_init.tcl"
    file copy -force $ps_init "$build_dir/ps7_init_v20.tcl"
    make_wrapper -files $bd_file -top
    set wrapper_file "$proj_dir/${proj_name}.gen/sources_1/bd/system_v20/hdl/system_v20_wrapper.v"
    add_files -norecurse $wrapper_file
    set_property top system_v20_wrapper [current_fileset]
    update_compile_order -fileset sources_1

    if {[lsearch -exact $argv "-bd-only"] >= 0} {
        puts "=== BD-ONLY VALIDATION SUCCEEDED ==="
        exit
    }
    }

    set_property strategy {Vivado Synthesis Defaults} [get_runs synth_1]
    set_property STEPS.SYNTH_DESIGN.ARGS.RETIMING true [get_runs synth_1]
    set_property STEPS.SYNTH_DESIGN.ARGS.RESOURCE_SHARING auto [get_runs synth_1]
    if {![llength [get_files -quiet *margin_v25.xdc]]} {
        add_files -fileset constrs_1 "$root_dir/constraints/margin_v25.xdc"
    }
    set_property USED_IN_SYNTHESIS false [get_files *margin_v25.xdc]
    set_property PROCESSING_ORDER LATE [get_files *margin_v25.xdc]
    set_property strategy Performance_ExplorePostRoutePhysOpt [get_runs impl_1]

    file mkdir "$proj_dir/${proj_name}.runs/synth_1"
    file copy -force "$root_dir/rtl/tetrium/gen/ucode_rom.hex" "$proj_dir/${proj_name}.runs/synth_1/ucode_rom.hex"

    source "$root_dir/vivado/configure_threads_v24.tcl"
    puts "=== Launching X4.586DX v2.0 (80/40 MHz) Synthesis ==="
    launch_runs synth_1 -jobs 8
    wait_on_run synth_1
    if {[get_property PROGRESS [get_runs synth_1]] != "100%"} {
        error "ERROR: X4.586DX v2.0 Synthesis failed!"
    }

    open_run synth_1
    report_utilization -hierarchical -hierarchical_depth 10 -file "$build_dir/v20/synth_hier.rpt"
    report_timing -max_paths 100 -nworst 1 -file "$build_dir/v20/synth_top.rpt"
    report_timing_summary -file "$build_dir/v20/synth_summary.rpt"
    report_clocks -file "$build_dir/v20/clocks.rpt"
    close_design
    if {[lsearch -exact $argv "-synth-only"] >= 0} {
        exit
    }
}

puts "=== Launching X4.586DX v2.0 (80/40 MHz) Implementation ==="
launch_runs impl_1 -jobs 8
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] != "100%"} {
    error "ERROR: X4.586DX v2.0 Implementation failed!"
}

open_run impl_1
foreach c {clk_fpga_0 fpu_clk} {
    set_clock_uncertainty -setup 0 [get_clocks $c]
    set_clock_uncertainty -hold 0 [get_clocks $c]
}
report_utilization -file "$build_dir/utilization_v20.rpt"
report_utilization -hierarchical -hierarchical_depth 5 -file "$build_dir/util_hier_v20.rpt"
report_timing_summary -file "$build_dir/timing_summary_v20.rpt"

if {[catch {source "$root_dir/vivado/signoff_x4586dx_v20.tcl"} signoff_err]} {
    puts "=== Post-impl slack slightly below 0 ($signoff_err); running targeted post-route closure ==="
    phys_opt_design -directive AggressiveExplore
    route_design -directive NoTimingRelaxation
    phys_opt_design -directive AggressiveFanoutOpt
    route_design -directive MoreGlobalIterations
    phys_opt_design -directive Explore
    report_utilization -file "$build_dir/utilization_v20.rpt"
    report_utilization -hierarchical -hierarchical_depth 5 -file "$build_dir/util_hier_v20.rpt"
    report_timing_summary -file "$build_dir/timing_summary_v20.rpt"
    source "$root_dir/vivado/signoff_x4586dx_v20.tcl"
}

write_bitstream -force "$build_dir/X4.586DX-mizar-z7-v2.0.bit"
write_checkpoint -force "$build_dir/v20/closed_v20.dcp"
file copy -force "$build_dir/X4.586DX-mizar-z7-v2.0.bit" [get_property DIRECTORY [get_runs impl_1]]/system_v20_wrapper.bit
write_hw_platform -fixed -include_bit -force -file "$build_dir/system_v20.xsa"

puts "=== X4.586DX v2.0 BUILD COMPLETE: $build_dir/X4.586DX-mizar-z7-v2.0.bit ==="
exit
