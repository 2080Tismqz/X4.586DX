# signoff_x4586dx_v20.tcl - Strict Vivado 2026.1 hardware area & timing signoff for X4.586DX v2.0
proc v20_path_slack {which args} {
    set paths [get_timing_paths -delay_type $which -nworst 1 -max_paths 1 {*}$args]
    if {[llength $paths] != 1} {error "Missing timing paths for $which $args"}
    set slack [get_property SLACK [lindex $paths 0]]
    if {![string is double -strict $slack]} {error "Non-numeric slack for $args"}
    return $slack
}
set reasons {}
set util [report_utilization -return_string]
if {![regexp {\|\s*Slice LUTs\*?\s*\|\s*([0-9]+)\s*\|} $util -> lut_count]} {
    error "Cannot determine routed Slice LUT count"
}
if {$lut_count > 46800} {lappend reasons "LUT $lut_count > 46800"}
puts "X4.586DX v2.0 Slice LUTs: $lut_count / 53200"
foreach {name period min_setup} {clk_fpga_0 12.5 0.0} {
    set clk [get_clocks $name]
    if {[llength $clk] != 1 || abs([get_property PERIOD $clk]-$period) > 0.001} {
        error "Wrong or missing $name clock"
    }
    set setup [v20_path_slack max -to $clk]
    set hold [v20_path_slack min -to $clk]
    puts "X4.586DX $name (80 MHz 1:1 CPU+FPU) setup=$setup hold=$hold"
    if {$setup < $min_setup} {lappend reasons "$name setup $setup < $min_setup"}
    if {$hold < 0.05} {lappend reasons "$name hold $hold < 0.05"}
}
set fpu_seqs [get_cells -hierarchical -filter {NAME =~ *u_i86767* && IS_SEQUENTIAL}]
if {[llength $fpu_seqs] == 0} {
    error "Missing u_i86767 sequential cells"
}
set fpu_setup [v20_path_slack max -to $fpu_seqs]
set fpu_hold  [v20_path_slack min -to $fpu_seqs]
puts "X4.586DX u_i86767 (80 MHz 1:1) setup=$fpu_setup hold=$fpu_hold"
if {$fpu_setup < 0.0} {lappend reasons "u_i86767 setup $fpu_setup < 0.0"}
if {$fpu_hold < 0.05} {lappend reasons "u_i86767 hold $fpu_hold < 0.05"}
if {[v20_path_slack min] < 0 || [v20_path_slack max] < 0} {
    lappend reasons "negative global slack"
}
report_timing -delay_type max -max_paths 100 -nworst 1 -file "$build_dir/v20/top100.rpt"
report_route_status -file "$build_dir/v20/route_status.rpt"
report_utilization -hierarchical -hierarchical_depth 15 -file "$build_dir/v20/routed_hier.rpt"
report_clocks -file "$build_dir/v20/routed_clocks.rpt"
proc v20_read {path} {
    set f [open $path r]
    set contents [read $f]
    close $f
    return $contents
}
set routes [v20_read "$build_dir/v20/route_status.rpt"]
if {![regexp {# of routable nets[. ]+:\s*([0-9]+)} $routes -> total] ||
    ![regexp {# of fully routed nets[. ]+:\s*([0-9]+)} $routes -> routed] ||
    ![regexp {# of nets with routing errors[. ]+:\s*0\s*:} $routes] ||
    $total == 0 || $total != $routed} {
    lappend reasons "incomplete routing"
}
set timing [v20_read "$build_dir/timing_summary_v20.rpt"]
foreach test {no_clock constant_clock unconstrained_internal_endpoints multiple_clock generated_clocks loops latch_loops} {
    if {[string first "checking $test (0)" $timing] < 0} {lappend reasons "check $test"}
}
if {![regexp {All user specified timing constraints are met} $timing]} {
    lappend reasons "timing summary failed, including pulse width"
}
if {[llength $reasons]} {error "X4.586DX v2.0 hardware gate failed: [join $reasons {, }]"}
puts "X4.586DX v2.0 area and timing signoff PASSED (0 violations)."
