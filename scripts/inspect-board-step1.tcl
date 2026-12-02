open_hw_manager
connect_hw_server -url localhost:3121
set ts [get_hw_targets]
puts "TARGETS=$ts"
if {[llength $ts]!=1} {error "Expected exactly one board"}
current_hw_target [lindex $ts 0]
open_hw_target
set ds [get_hw_devices -filter {PART =~ xc7a100t*}]
if {[llength $ds]!=1} {error "Expected one xc7a100t"}
set dev [lindex $ds 0]
current_hw_device $dev
refresh_hw_device $dev
report_property $dev
puts "FLASH_PARTS=[get_cfgmem_parts *s25fl128*]"
help readback_hw_cfgmem
help program_hw_cfgmem
close_hw_manager
