set root [file normalize [file join [file dirname [info script]] ..]]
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
set_property PROGRAM.FILE $root/build/ble_probe/ble_probe.bit $dev
program_hw_devices $dev
refresh_hw_device $dev
if {[get_property REGISTER.CONFIG_STATUS.BIT14_DONE_PIN $dev] ne "1" ||
    [get_property REGISTER.CONFIG_STATUS.BIT00_CRC_ERROR $dev] ne "0"} {error "Configuration failed"}
puts "PASS_BLE_PROBE_PROGRAMMED"
close_hw_manager
