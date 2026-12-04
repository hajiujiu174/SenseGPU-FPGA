# Recovery only: RTL and constraints must match the saved synthesis checkpoint.
# After changing either, use build-system.tcl to synthesize again.
set root [file normalize [file join [file dirname [info script]] ..]]
set out $root/build/system
set_param general.maxThreads 8
open_checkpoint $out/system_synth.dcp
source $root/scripts/implement-system.tcl
