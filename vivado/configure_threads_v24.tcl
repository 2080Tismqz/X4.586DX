set hook [file normalize [file join [file dirname [info script]] threads_v24.tcl]]
source $hook
add_files -norecurse -fileset utils_1 $hook
foreach run [get_runs -filter {IS_SYNTHESIS == 1}] {
    set_property STEPS.SYNTH_DESIGN.TCL.PRE $hook $run
}
foreach step {OPT_DESIGN PLACE_DESIGN PHYS_OPT_DESIGN ROUTE_DESIGN POST_ROUTE_PHYS_OPT_DESIGN} {
    set_property STEPS.$step.TCL.PRE $hook [get_runs impl_1]
}
