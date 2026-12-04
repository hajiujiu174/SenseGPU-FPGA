`timescale 1ns/1ps
module tb_game_response;
 reg clk=0,rst=1,tick=0,resume_req=0,restart=0;always #5 clk=~clk;
 reg signed [15:0] gx=0,gy=0;wire signed [23:0] x,y;wire [2:0] state;
 game_engine dut(.clk_sys(clk),.rst(rst),.tick(tick),.enabled(1'b1),.input_valid(1'b1),.game_x(gx),.game_y(gy),
 .pause_req(1'b0),.resume_req(resume_req),.restart_req(restart),.scene_ball_x(x),.scene_ball_y(y),.scene_state(state));
 task step;begin @(negedge clk);tick=1;@(negedge clk);tick=0;repeat(300)@(negedge clk);end endtask
 task reset_game;begin @(negedge clk);restart=1;@(negedge clk);restart=0;resume_req=1;@(negedge clk);resume_req=0;end endtask
 integer positive,negative,stopped,i,last_x;
 initial begin
  repeat(3)@(negedge clk);rst=0;reset_game;
  gx=122;repeat(100)step;if(x!=-14336)$fatal(1,"neutral deadzone drifts");
  gx=140;repeat(50)step;positive=x+14336;
  if(positive<400||positive>1300||y!=-14336)$fatal(1,"small positive tilt unresponsive or coupled %d",positive);
  reset_game;gx=-140;repeat(50)step;negative=-14336-x;
  if(negative<400||negative>1300||positive-negative>1||negative-positive>1)$fatal(1,"signed response asymmetry %d %d",positive,negative);
  gx=0;repeat(300)step;stopped=x;repeat(100)step;
  if(x!=stopped||dut.vxi!=0)$fatal(1,"neutral drag never stops");
  reset_game;gx=140;
  for(i=0;i<10;i=i+1)begin last_x=x;step;if(i==0 && x==last_x)$fatal(1,"fractional substep movement discarded");end
  $display("PASS tb_game_response: 122 neutral, 140 small tilt, signed symmetry, exact substeps, drag stops");$finish;
 end
 initial begin #10000000;$fatal(1,"response timeout");end
endmodule
