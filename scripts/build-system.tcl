set root [file normalize [file join [file dirname [info script]] ..]]
set out $root/build/system
file mkdir $out
set_param general.maxThreads 8
foreach dir {rtl rtl/top rtl/display rtl/graphics rtl/game rtl/control rtl/comm} {
 read_verilog [glob $root/$dir/*.v]
}
read_verilog $root/board/uart_tx.v
read_xdc $root/constraints/system.xdc
synth_design -top system_top -part xc7a100tcsg324-1 -flatten_hierarchy none
source $root/scripts/hud_cdc.tcl
constrain_hud_cdc u_hud
opt_design
place_design
phys_opt_design -directive AggressiveExplore
route_design
phys_opt_design -directive AggressiveExplore
report_timing_summary -check_timing_verbose -file $out/timing.rpt
report_utilization -hierarchical -file $out/utilization.rpt
report_drc -file $out/drc.rpt
report_cdc -details -file $out/cdc.rpt
report_bus_skew -file $out/bus_skew.rpt
write_checkpoint -force $out/system_top.dcp
foreach type {max min} {
 set p [get_timing_paths -delay_type $type -max_paths 1]
 if {![llength $p] || [get_property SLACK $p]<0} {error "System timing failed: $type"}
}
write_bitstream -force $out/system_top.bit
puts "PASS_BUILD_SYSTEM"
