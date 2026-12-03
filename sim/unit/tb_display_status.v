`timescale 1ns/1ps
module tb_display_status;
 reg clk=0,rst=1,tick=0,edit=0;always #5 clk=~clk;
 reg [31:0] ms=0,time_ms=12340;reg [1:0] mode=0,param=0;reg [15:0] flags=16'h28;
 reg signed [15:0] temp=4250;wire [31:0] digits;wire [7:0] dots;
 display_status dut(clk,rst,tick,ms,time_ms,mode,param,edit,flags,temp,16'sd2500,16'sd3500,16'sd3300,16'd7500,16'd8000,16'd7500,digits,dots);
 task convert;input [31:0] expected;begin
  @(negedge clk);tick=1;@(negedge clk);tick=0;repeat(35)@(negedge clk);
  if(digits!==expected||dots!=4)$fatal(1,"decimal display got %h expected %h",digits,expected);
 end endtask
 initial begin repeat(3)@(negedge clk);rst=0;
  convert(32'haff04250);temp=-125;convert(32'hafe00125);
  temp=12500;convert(32'haff12500);ms=2048;convert(32'hcff07500);
  ms=4096;convert(32'hbff02500);mode=1;convert(32'hd0001234);
  time_ms=32'hffffffff;convert(32'hd9999999);edit=1;param=0;convert(32'haff03500);
  edit=0;mode=0;ms=0;flags=0;convert(32'haeeeeeee);
  $display("PASS tb_display_status");$finish;
 end
endmodule
