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
report_utilization -hierarchical -file $out/synth_utilization.rpt
source $root/scripts/hud_cdc.tcl
constrain_hud_cdc u_hud
# Preserve synthesis so implementation can resume independently.
write_checkpoint -force $out/system_synth.dcp
source $root/scripts/implement-system.tcl
