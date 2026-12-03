`timescale 1ns/1ps
module tb_pixel_fetch;
 reg clk=0,rst=1;always #20 clk=~clk;
 reg [9:0] x=0,y=0;reg de=0,hs=1,vs=1,page=0;reg [15:0] data=16'hbeef;
 wire [16:0] addr;wire [9:0] hx,hy;wire hde,hhs,hvs;wire [15:0] rgb;
 pixel_fetch dut(clk,rst,x,y,de,hs,vs,page,data,addr,hx,hy,hde,hhs,hvs,rgb);
 initial begin repeat(3)@(negedge clk);rst=0;de=1;x=639;y=479;#1;
  if(addr!=76799 || rgb!=0)$fatal(1,"mapping or first frame gate");
  @(negedge clk);if(hx!=639||hy!=479||!hde||rgb!=0)$fatal(1,"pipeline");page=1;
  repeat(2)@(negedge clk);if(rgb!=16'hbeef)$fatal(1,"first swap not enabled");de=0;hs=0;vs=0;
  @(negedge clk);if(addr!=0||rgb!=0||hde||hhs||hvs)$fatal(1,"blanking");
  $display("PASS tb_pixel_fetch");$finish;
 end
endmodule
