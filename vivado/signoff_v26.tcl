# Source after opening the implemented design. Check only at nominal clock
# constraints, with the additional implementation guard band removed.
proc v26_path_slack {which args} {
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
if {$lut_count > 41496} {lappend reasons "LUT $lut_count > 41496"}
puts "V26 Slice LUTs $lut_count"
foreach {name period min_setup} {clk_fpga_0 12.5 0.0 fpu_clk 25.0 0.100} {
    set clk [get_clocks $name]
    if {[llength $clk] != 1 || abs([get_property PERIOD $clk]-$period) > 0.001} {
        error "Wrong or missing $name clock"
    }
    set setup [v26_path_slack max -to $clk]
    set hold [v26_path_slack min -to $clk]
    puts "V26 $name setup=$setup hold=$hold"
    if {$setup < $min_setup} {lappend reasons "$name setup $setup < $min_setup"}
    if {$hold < 0.05} {lappend reasons "$name hold $hold < 0.05"}
}
foreach {a b} {clk_fpga_0 fpu_clk fpu_clk clk_fpga_0} {
    foreach d {min max} {
        puts "V26 $a -> $b $d [v26_path_slack $d -from [get_clocks $a] -to [get_clocks $b]]"
    }
}
if {[v26_path_slack min] < 0 || [v26_path_slack max] < 0} {
    lappend reasons "negative global slack"
}
report_timing -delay_type max -max_paths 100 -nworst 1 -file "$build_dir/v26/top100.rpt"
report_route_status -file "$build_dir/v26/route_status.rpt"
report_utilization -hierarchical -hierarchical_depth 15 -file "$build_dir/v26/routed_hier.rpt"
report_clocks -file "$build_dir/v26/routed_clocks.rpt"
proc v26_read {path} {
    set f [open $path r]
    set contents [read $f]
    close $f
    return $contents
}
set routes [v26_read "$build_dir/v26/route_status.rpt"]
if {![regexp {# of routable nets[. ]+:\s*([0-9]+)} $routes -> total] ||
    ![regexp {# of fully routed nets[. ]+:\s*([0-9]+)} $routes -> routed] ||
    ![regexp {# of nets with routing errors[. ]+:\s*0\s*:} $routes] ||
    $total == 0 || $total != $routed} {
    lappend reasons "incomplete routing"
}
set timing [v26_read "$build_dir/timing_summary_v26.rpt"]
foreach test {no_clock constant_clock unconstrained_internal_endpoints multiple_clock generated_clocks loops latch_loops} {
    if {[string first "checking $test (0)" $timing] < 0} {lappend reasons "check $test"}
}
if {![regexp {All user specified timing constraints are met} $timing]} {
    lappend reasons "timing summary failed, including pulse width"
}
if {[llength $reasons]} {error "v2.6 hardware gate failed: [join $reasons {, }]"}
puts "V26 area and timing passed. Functional and board gates still pending."
