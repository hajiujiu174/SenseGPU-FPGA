`timescale 1ns/1ps
module tb_collision_pipeline;
 reg clk=0,rst=1;always #5 clk=~clk;
 reg signed [23:0] x=0,y=0;wire hit;
 collision_pipeline dut(clk,rst,x,y,24'sd0,24'sd4096,24'sd0,24'sd4096,hit);
 task vector;input integer px,py;input expected;begin
  @(negedge clk);x=px;y=py;repeat(4)@(negedge clk);
  if(hit!==expected)$fatal(1,"pipeline collision %d %d",px,py);
 end endtask
 initial begin repeat(3)@(negedge clk);rst=0;
  vector(2048,2048,1);vector(-614,2048,0);vector(-613,2048,1);
  vector(-500,-500,0);vector(-400,-400,1);vector(8388607,8388607,0);vector(-8388608,0,0);
  $display("PASS tb_collision_pipeline");$finish;
 end
endmodule
