open_hw_manager
connect_hw_server -url localhost:3121
open_hw_target
set d [lindex [get_hw_devices -filter {PART =~ xc7a100t*}] 0]
current_hw_device $d
create_hw_cfgmem -hw_device $d [lindex [get_cfgmem_parts s25fl128sxxxxxx0-spi-x1_x2_x4] 0]
set m [get_property PROGRAM.HW_CFGMEM $d]
report_property $m
puts [help readback_hw_cfgmem]
puts [help program_hw_cfgmem]
close_hw_manager
