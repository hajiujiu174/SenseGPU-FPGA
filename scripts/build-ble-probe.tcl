set root [file normalize [file join [file dirname [info script]] ..]]
set out $root/build/ble_probe
file mkdir $out
read_verilog [list $root/rtl/top/clock_reset.v $root/rtl/top/vga_step1_top.v $root/rtl/display/vga_timing.v $root/rtl/top/ble_probe_top.v]
read_xdc $root/constraints/vga_step1.xdc
synth_design -top ble_probe_top -part xc7a100tcsg324-1
set_property -dict {PACKAGE_PIN C4 IOSTANDARD LVCMOS33} [get_ports UART_TXD_IN]
set_property -dict {PACKAGE_PIN D4 IOSTANDARD LVCMOS33} [get_ports UART_RXD_OUT]
set_property -dict {PACKAGE_PIN F6 IOSTANDARD LVCMOS33} [get_ports BLE_TXD]
set_property -dict {PACKAGE_PIN J2 IOSTANDARD LVCMOS33} [get_ports BLE_RXD]
set_property -dict {PACKAGE_PIN G6 IOSTANDARD LVCMOS33} [get_ports BLE_CTS_N]
set_property -dict {PACKAGE_PIN J3 IOSTANDARD LVCMOS33} [get_ports BLE_RESET_N]
set_property -dict {PACKAGE_PIN J4 IOSTANDARD LVCMOS33} [get_ports BLE_CONFIG_N]
set_max_delay -datapath_only 10 -from [get_ports UART_TXD_IN] -to [get_ports BLE_TXD]
set_max_delay -datapath_only 10 -from [get_ports BLE_RXD] -to [get_ports UART_RXD_OUT]
opt_design
place_design
route_design
write_bitstream -force $out/ble_probe.bit
