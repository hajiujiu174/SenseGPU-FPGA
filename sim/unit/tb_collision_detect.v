`timescale 1ns/1ps
module tb_collision_detect;
 reg signed [23:0] x,y;wire hit;
 collision_detect dut(x,y,24'sd0,24'sd4096,24'sd0,24'sd4096,hit);
 initial begin
  x=2048;y=2048;#1;if(!hit)$fatal(1,"inside wall");
  x=-614;y=2048;#1;if(hit)$fatal(1,"tangent");x=-613;#1;if(!hit)$fatal(1,"side overlap");
  x=-500;y=-500;#1;if(hit)$fatal(1,"corner false positive");x=-400;y=-400;#1;if(!hit)$fatal(1,"corner overlap");
  $display("PASS tb_collision_detect");$finish;
 end
endmodule
