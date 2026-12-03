`timescale 1ns/1ps
module tb_ble_link;
 reg clk=0,rst=1,send=0,ready=0;reg [7:0] data=0;always #5 clk=~clk;
 wire serial,valid,can_send,error;wire [7:0] received;wire [31:0] overflow;
 ble_link #(.CLKS_PER_BIT(8)) dut(.clk_sys(clk),.rst(rst),.rxd(serial),.tx_allowed(1'b1),.txd(serial),.rx_valid(valid),.rx_ready(ready),.rx_byte(received),.tx_valid(send),.tx_ready(can_send),.tx_byte(data),.link_error(error),.overflow_count(overflow));
 integer i,expected=0;
 always @(posedge clk)if(valid&&ready)begin if(received!==expected[7:0])$fatal(1,"UART/FIFO ordering error");expected=expected+1;end
 initial begin
  repeat(3)@(negedge clk);rst=0;
  for(i=0;i<16;i=i+1)begin wait(can_send);@(negedge clk);data=i;send=1;@(negedge clk);send=0;wait(!can_send);end
  repeat(100)@(negedge clk);ready=1;wait(expected==16);if(overflow!=0)$fatal(1,"unexpected UART overflow");
  @(negedge clk);ready=0;
  for(i=0;i<132;i=i+1)begin wait(can_send);@(negedge clk);data=i;send=1;@(negedge clk);send=0;wait(!can_send);end
  repeat(100)@(negedge clk);if(overflow!=4)$fatal(1,"FIFO full not counted %d",overflow);
  $display("PASS tb_ble_link");$finish;
 end
 initial begin #300000;$fatal(1,"timeout");end
endmodule
