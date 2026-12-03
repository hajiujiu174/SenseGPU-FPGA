module ble_probe_top(
 input wire CLK100MHZ,CPU_RESETN,UART_TXD_IN,BLE_RXD,
 output wire UART_RXD_OUT,BLE_TXD,BLE_CTS_N,BLE_RESET_N,BLE_CONFIG_N,
 output wire [3:0] VGA_R,VGA_G,VGA_B,output wire VGA_HS,VGA_VS,output wire [2:0] LED
);
 vga_step1_top display(.CLK100MHZ(CLK100MHZ),.CPU_RESETN(CPU_RESETN),
 .VGA_R(VGA_R),.VGA_G(VGA_G),.VGA_B(VGA_B),.VGA_HS(VGA_HS),.VGA_VS(VGA_VS),.LED(LED));
 assign BLE_TXD=UART_TXD_IN;assign UART_RXD_OUT=BLE_RXD;assign BLE_CTS_N=1'b0;
 assign BLE_RESET_N=CPU_RESETN;assign BLE_CONFIG_N=1'b1;
endmodule
