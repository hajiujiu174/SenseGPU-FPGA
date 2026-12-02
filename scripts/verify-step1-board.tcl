open_hw_manager
connect_hw_server -url localhost:3121
open_hw_target
set dev [lindex [get_hw_devices -filter {PART =~ xc7a100t*}] 0]
current_hw_device $dev
refresh_hw_device $dev
set done [get_property REGISTER.CONFIG_STATUS.BIT14_DONE_PIN $dev]
set crc [get_property REGISTER.CONFIG_STATUS.BIT00_CRC_ERROR $dev]
puts "FINAL_DONE=$done"
puts "FINAL_CRC_ERROR=$crc"
report_property $dev
if {$done ne "1" || $crc ne "0"} {error "Configuration failed"}
puts "PASS_FINAL_HARDWARE_CONFIGURATION"
close_hw_manager
