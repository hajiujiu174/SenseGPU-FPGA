set root [file normalize [file join [file dirname [info script]] ..]]
set output [file join $root build hud]
file mkdir $output
cd $output
read_verilog [list [file join $root rtl hud_overlay.v] [file join $root sim synth hud_timing_harness.v]]
synth_design -top hud_timing_harness -part xc7a100tcsg324-1 -mode out_of_context -flatten_hierarchy none
create_clock -name clk_sys -period 10.000 [get_ports clk_sys]
create_clock -name clk_pix -period 40.000 [get_ports clk_pix]
# Only the harness exterior is untimed. All HUD paths between real registered
# drivers/loads, including the two-clock mailbox, are checked below.
set_false_path -from [get_ports {rst rst_pix flags[*] env_temp[*] board_temp[*] env_rh[*] mode[*] scene_state[*] scene_time_ms[*] render_fps_centi[*] vblank_start hud_x[*] hud_y[*] hud_base_rgb[*] hud_de hud_hs hud_vs}]
set_false_path -to [all_outputs]
source [file join $root scripts hud_cdc.tcl]
constrain_hud_cdc u_hud
opt_design
place_design
route_design
report_utilization -file utilization.rpt
report_timing_summary -check_timing_verbose -file timing.rpt
report_cdc -details -file cdc.rpt
report_bus_skew -file bus_skew.rpt
report_drc -file drc.rpt
foreach delay_type {max min} {
    set path [get_timing_paths -delay_type $delay_type -max_paths 1]
    if {![llength $path] || [get_property SLACK $path] < 0} {
        error "HUD routed $delay_type timing check failed; see timing.rpt"
    }
}
set skew_file [open bus_skew.rpt r]
set skew_report [read $skew_file]
close $skew_file
if {[string match {*VIOLATED*} $skew_report] || ![string match {*Slack (MET)*} $skew_report]} {
    error "HUD routed bus skew validation failed; see bus_skew.rpt"
}
write_checkpoint -force hud_overlay.dcp
puts "PASS HUD out-of-context implementation"
