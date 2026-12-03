set root [file normalize [file join [file dirname [info script]] ..]]
set out $root/build/system
if {![file exists $out/system_top.bit] || ![file exists $out/timing.rpt]} {error "Build system_top successfully first"}
set f [open $out/timing.rpt r]
set timing [read $f]
close $f
if {![string match {*All user specified timing constraints are met.*} $timing]} {error "Refusing to load a design without passing timing"}
open_hw_manager
connect_hw_server -url localhost:3121
set targets [get_hw_targets]
if {[llength $targets]!=1} {error "Expected exactly one board"}
current_hw_target [lindex $targets 0]
open_hw_target
set devices [get_hw_devices -filter {PART =~ xc7a100t*}]
if {[llength $devices]!=1} {error "Expected one xc7a100t"}
set dev [lindex $devices 0]
current_hw_device $dev
set_property PROGRAM.FILE $out/system_top.bit $dev
program_hw_devices $dev
refresh_hw_device $dev
puts "SYSTEM_DONE=[get_property REGISTER.CONFIG_STATUS.BIT14_DONE_PIN $dev]"
puts "SYSTEM_CRC_ERROR=[get_property REGISTER.CONFIG_STATUS.BIT00_CRC_ERROR $dev]"
if {[get_property REGISTER.CONFIG_STATUS.BIT14_DONE_PIN $dev] ne "1" || [get_property REGISTER.CONFIG_STATUS.BIT00_CRC_ERROR $dev] ne "0"} {error "Configuration failed"}
puts "PASS_SYSTEM_PROGRAMMED"
close_hw_manager
