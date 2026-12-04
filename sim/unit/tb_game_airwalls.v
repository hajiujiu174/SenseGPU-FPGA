`timescale 1ns/1ps
module tb_game_airwalls;
 reg clk_sys=0,rst=1,tick=0,resume_req=0;always #5 clk_sys=~clk_sys;
 reg signed [15:0] game_x=-4096,game_y=-4096;
 wire signed [23:0] scene_ball_x,scene_ball_y;wire scene_update;wire [15:0] scene_collisions;
 game_engine dut(.clk_sys(clk_sys),.rst(rst),.tick(tick),.enabled(1'b1),.input_valid(1'b1),.game_x(game_x),.game_y(game_y),
 .pause_req(1'b0),.resume_req(resume_req),.restart_req(1'b0),.scene_update(scene_update),.scene_ball_x(scene_ball_x),.scene_ball_y(scene_ball_y),.scene_collisions(scene_collisions));
 always @(posedge clk_sys)if(!rst && scene_update && (scene_ball_x< -15770||scene_ball_x>15770||scene_ball_y< -15770||scene_ball_y>15770))$fatal(1,"published ball left the arena");
 task step;begin @(negedge clk_sys);tick=1;@(negedge clk_sys);tick=0;repeat(300)@(negedge clk_sys);end endtask
 initial begin
  repeat(3)@(negedge clk_sys);rst=0;resume_req=1;@(negedge clk_sys);resume_req=0;
  repeat(500)step;
  if(scene_ball_x!=-15770||scene_ball_y!=-15770||scene_collisions==0)$fatal(1,"outer corner not sealed");
  game_x=4096;game_y=0;repeat(100)step;
  if(scene_ball_x< -15000||scene_ball_y!=-15770)$fatal(1,"ball cannot leave the air wall after reversal");
  $display("PASS tb_game_airwalls: sustained maximum diagonal force stays enclosed, no corner escape, reversed input releases ball");$finish;
 end
 initial begin #10000000;$fatal(1,"air wall game timeout");end
endmodule
