# Called with root/out set and the current synthesized design open.
opt_design
place_design
report_timing -max_paths 8 -file $out/place_paths.rpt
phys_opt_design -directive AggressiveExplore
route_design
# Sign off routing before bitstream generation. Keep pre-route optimization;
# do not mutate a completed route after its timing/route checks.
report_route_status -file $out/route_status.rpt
report_timing_summary -check_timing_verbose -file $out/timing.rpt
report_utilization -hierarchical -file $out/utilization.rpt
report_drc -file $out/drc.rpt
report_cdc -details -file $out/cdc.rpt
report_bus_skew -file $out/bus_skew.rpt
foreach type {max min} {
 set p [get_timing_paths -delay_type $type -max_paths 1]
 if {![llength $p] || [get_property SLACK $p]<0} {error "System timing failed: $type"}
}
# Routed DCP serialization crashes this Vivado 2024.2 session. Generate the
# checked bitstream directly; system_synth.dcp is available for rebuilding.
write_bitstream -force $out/system_top.bit
puts "PASS_BUILD_SYSTEM"
