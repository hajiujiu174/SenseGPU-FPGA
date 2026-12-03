`timescale 1ns/1ps
module tb_input_control;
 reg clk=0,rst=1;reg [4:0] buttons=0;reg [15:0] switches=0;always #5 clk=~clk;
 wire [4:0] press;wire short_press,long_press;wire [15:0] sw;integer short_count=0,long_count=0,up_count=0;
 input_control #(.CLK_HZ(20),.DEBOUNCE(3)) dut(clk,rst,buttons,switches,press,short_press,long_press,sw);
 always @(posedge clk)begin if(short_press)short_count=short_count+1;if(long_press)long_count=long_count+1;if(press[1])up_count=up_count+1;end
 initial begin repeat(3)@(negedge clk);rst=0;
  buttons[0]=1;@(negedge clk);buttons[0]=0;repeat(6)@(negedge clk);if(short_count||long_count)$fatal(1,"bounce triggered");
  buttons[0]=1;repeat(10)@(negedge clk);buttons[0]=0;repeat(8)@(negedge clk);if(short_count!=1||long_count)$fatal(1,"short press");
  buttons[0]=1;repeat(50)@(negedge clk);buttons[0]=0;repeat(8)@(negedge clk);if(short_count!=1||long_count!=1)$fatal(1,"long press repeated or short not suppressed");
  buttons[1]=1;repeat(20)@(negedge clk);if(up_count!=1)$fatal(1,"repeated press");switches=16'h8005;repeat(3)@(negedge clk);if(sw!=switches)$fatal(1,"switch sync");
  $display("PASS tb_input_control");$finish;
 end
endmodule
