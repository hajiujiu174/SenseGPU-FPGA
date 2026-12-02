set root [file normalize [file join [file dirname [info script]] ..]]
set out $root/build/step1
open_hw_manager
connect_hw_server -url localhost:3121
set targets [get_hw_targets]
if {[llength $targets]!=1} {error "Expected one board"}
current_hw_target [lindex $targets 0]
open_hw_target
set devices [get_hw_devices -filter {PART =~ xc7a100t*}]
if {[llength $devices]!=1} {error "Expected one xc7a100t"}
set dev [lindex $devices 0]
current_hw_device $dev
create_hw_cfgmem -hw_device $dev [lindex [get_cfgmem_parts s25fl128sxxxxxx0-spi-x1_x2_x4] 0]
set mem [get_property PROGRAM.HW_CFGMEM $dev]
report_property $mem
create_hw_bitstream -hw_device $dev [get_property PROGRAM.HW_CFGMEM_BITFILE $dev]
program_hw_devices $dev
refresh_hw_device $dev
readback_hw_cfgmem -all -format bin -file $out/previous_flash_backup.bin $mem
puts "PASS_FLASH_BACKUP"
set_property PROGRAM.ADDRESS_RANGE entire_device $mem
set_property PROGRAM.ERASE 1 $mem
set_property PROGRAM.BLANK_CHECK 1 $mem
set_property PROGRAM.CFG_PROGRAM 0 $mem
set_property PROGRAM.VERIFY 0 $mem
program_hw_cfgmem $mem
puts "PASS_FLASH_ERASE_AND_BLANK_CHECK"
set_property PROGRAM.FILE $out/vga_step1.bit $dev
program_hw_devices $dev
refresh_hw_device $dev
if {![get_property REGISTER.CONFIG_STATUS.BIT14_DONE_PIN $dev]} {error "DONE not asserted"}
puts "PASS_VGA_STEP1_PROGRAMMED"
close_hw_manager
