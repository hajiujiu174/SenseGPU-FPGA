`timescale 1ns/1ps
module tb_seg_display;
 reg clk=0,rst=1;always #5 clk=~clk;wire [7:0] an;wire [6:0] seg;wire dp;integer i;
 seg_display #(.SCAN_DIV(4)) dut(clk,rst,32'h11111111,8'hff,an,seg,dp);
 initial begin repeat(3)@(negedge clk);rst=0;for(i=0;i<40;i=i+1)begin @(negedge clk);if(seg!=7'b1111001||dp||($countones(~an)!=1))$fatal(1,"seven segment polarity/multiplex");end
  $display("PASS tb_seg_display");$finish;
 end
endmodule
