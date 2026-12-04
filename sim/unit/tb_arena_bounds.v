`timescale 1ns/1ps
module tb_arena_bounds;
 reg signed [23:0] x=0,y=0;wire signed [23:0] contained_x,contained_y;wire hit_x,hit_y;
 arena_bounds dut(.*);integer i;
 task check;begin #1;
  if(contained_x-614< -16384||contained_x+614>16384||contained_y-614< -16384||contained_y+614>16384)
   $fatal(1,"whole ball can cross the enclosure");
  if(!hit_x&&contained_x!==x || !hit_y&&contained_y!==y)$fatal(1,"interior coordinate altered");
  if(hit_x!==(x!=contained_x)||hit_y!==(y!=contained_y))$fatal(1,"boundary contact flag");
 end endtask
 initial begin
  x=-15770;y=15770;check;if(hit_x||hit_y)$fatal(1,"legal edge is blocked");
  x=-15771;y=15771;check;if(contained_x!=-15770||contained_y!=15770)$fatal(1,"corner gap");
  for(i=0;i<2000;i=i+1)begin x=$urandom_range(0,131072)-65536;y=$urandom_range(0,131072)-65536;check;end
  $display("PASS tb_arena_bounds: all four edges, corners, large overshoots, whole-ball containment and interior motion");$finish;
 end
endmodule
