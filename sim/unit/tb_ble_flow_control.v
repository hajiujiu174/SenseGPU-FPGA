`timescale 1ns/1ps
module tb_ble_flow_control;
 reg clk=0,rst=1,send=0,ready=0,allowed=0;reg [7:0] data=0;
 always #5 clk=~clk;
 wire serial,valid,can_send,error,pause_rx;wire [7:0] received;wire [31:0] overflow;
 ble_link #(.CLKS_PER_BIT(8)) dut(.clk_sys(clk),.rst(rst),.rxd(serial),.tx_allowed(allowed),.txd(serial),
 .rx_valid(valid),.rx_ready(ready),.rx_byte(received),.rx_pause(pause_rx),.tx_valid(send),.tx_ready(can_send),.tx_byte(data),.link_error(error),.overflow_count(overflow));
 integer i,count=0;
 always @(posedge clk)if(valid&&ready)count=count+1;
 initial begin
  repeat(3)@(negedge clk);rst=0;send=1;data=8'h55;
  repeat(100)@(negedge clk);if(can_send||!serial||valid)$fatal(1,"RTS did not block new UART byte");send=0;allowed=1;
  for(i=0;i<64;i=i+1)begin wait(can_send);@(negedge clk);data=i;send=1;@(negedge clk);send=0;wait(!can_send);end
  repeat(100)@(negedge clk);if(!pause_rx||overflow!=0)$fatal(1,"CTS backpressure missing");
  ready=1;wait(count==64);repeat(5)@(negedge clk);if(pause_rx)$fatal(1,"CTS did not resume");
  allowed=0;repeat(5)@(negedge clk);if(can_send)$fatal(1,"RTS ready gate");
  $display("PASS tb_ble_flow_control: RTS stop, FIFO headroom, CTS recovery");$finish;
 end
 initial begin #300000;$fatal(1,"timeout");end
endmodule
