set root [file normalize [file join [file dirname [info script]] ..]]
set output [file join $root build vivado]
file mkdir $output
read_verilog [glob -directory [file join $root rtl] *.v]
read_verilog [glob -directory [file join $root board] *.v]
cd $root
read_xdc board/nexys_a7_100t.xdc
cd $output
synth_design -top sense_a_demo -part xc7a100tcsg324-1 -flatten_hierarchy none
opt_design
place_design
route_design
report_utilization -file utilization.rpt
report_timing_summary -check_timing_verbose -file timing.rpt
report_drc -file drc.rpt
foreach delay_type {max min} {
    set path [get_timing_paths -delay_type $delay_type -max_paths 1]
    if {![llength $path] || [get_property SLACK $path] < 0} {
        error "Routed $delay_type timing check failed; see timing.rpt"
    }
}
write_bitstream -force sense_a_demo.bit
