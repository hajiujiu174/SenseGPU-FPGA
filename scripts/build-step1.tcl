set root [file normalize [file join [file dirname [info script]] ..]]
set out [file join $root build step1]
file mkdir $out
set_param general.maxThreads 8
read_verilog [list $root/rtl/top/clock_reset.v $root/rtl/top/vga_step1_top.v $root/rtl/display/vga_timing.v]
read_xdc $root/constraints/vga_step1.xdc
synth_design -top vga_step1_top -part xc7a100tcsg324-1
opt_design
place_design
route_design
report_timing_summary -check_timing_verbose -file $out/timing.rpt
report_utilization -file $out/utilization.rpt
report_drc -file $out/drc.rpt
report_cdc -details -file $out/cdc.rpt
foreach type {max min} {
    set p [get_timing_paths -delay_type $type -max_paths 1]
    if {![llength $p] || [get_property SLACK $p]<0} {error "Timing failed: $type"}
}
write_checkpoint -force $out/vga_step1.dcp
write_bitstream -force $out/vga_step1.bit
puts "PASS_BUILD_STEP1"
