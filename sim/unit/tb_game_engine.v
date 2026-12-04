`timescale 1ns/1ps
module tb_game_engine;
 reg clk=0,rst=1,tick=0,valid=1,pause_req=0,resume_req=0,restart_req=0;reg signed [15:0] gx=0,gy=0;
 always #5 clk=~clk;
 wire signed [23:0] x,y;wire [2:0] state;wire [31:0] time_ms,result_id;wire [15:0] collisions;wire update,result;
 game_engine dut(.clk_sys(clk),.rst(rst),.tick(tick),.enabled(1'b1),.input_valid(valid),.game_x(gx),.game_y(gy),.pause_req(pause_req),.resume_req(resume_req),.restart_req(restart_req),.scene_update(update),.scene_ball_x(x),.scene_ball_y(y),.scene_level(),.scene_state(state),.scene_time_ms(time_ms),.scene_collisions(collisions),.result_valid(result),.result_id(result_id));
 task step;begin @(negedge clk);tick=1;@(negedge clk);tick=0;repeat(300)@(negedge clk);end endtask
 task resume_game;begin @(negedge clk);resume_req=1;@(negedge clk);resume_req=0;end endtask
 task go;input integer tx,ty;integer i,dx,dy,lastx,lasty,ux,uy;begin
  lastx=x;lasty=y;
  begin:drive
   for(i=0;i<3500;i=i+1)begin
    dx=tx-x;dy=ty-y;ux=dx*2-(x-lastx)*48;uy=dy*2-(y-lasty)*48;
    lastx=x;lasty=y;gx=ux>2048?2048:ux< -2048?-2048:ux;gy=uy>2048?2048:uy< -2048?-2048:uy;
    step;
    // Goal dwell can complete before the feedback driver settles on its exact waypoint.
    if(state==3 && tx>12288 && ty>12288)disable drive;
    if(dx<256 && dx> -256 && dy<256 && dy> -256 && dut.vx<8 && dut.vx> -8 && dut.vy<8 && dut.vy> -8)disable drive;
   end
   $fatal(1,"unreachable waypoint %d %d actual %d %d",tx,ty,x,y);
  end
 end endtask
 integer saved_time,saved_x;
 initial begin
  repeat(3)@(negedge clk);rst=0;resume_game;
  gx=2048;repeat(100)step; // Hit first wall; cannot cross it at y=-3.5.
  if(x> -8800 || collisions==0)$fatal(1,"wall penetration or collision missing");
  pause_req=1;@(negedge clk);pause_req=0;saved_time=time_ms;saved_x=x;repeat(4)step;
  if(time_ms!=saved_time || x!=saved_x || state!=2)$fatal(1,"pause advanced physics/time");
  restart_req=1;@(negedge clk);restart_req=0;gx=0;resume_game;
  go(-14336,12288);go(-3072,12288);go(-3072,-12288);go(6144,-12288);go(6144,14336);go(14336,14336);
  gx=0;gy=0;repeat(100)step;if(state!=3 || result_id!=1)$fatal(1,"goal failed");
  repeat(40)step;if(result_id!=1)$fatal(1,"duplicate win");
  restart_req=1;@(negedge clk);restart_req=0;resume_game;valid=0;step;if(state!=2)$fatal(1,"invalid input did not pause");valid=1;step;if(state!=2)$fatal(1,"resumed without local approval");
  $display("PASS tb_game_engine: wall, full serpentine level, pause, goal once, invalid input");$finish;
 end
 initial begin #100000000;$fatal(1,"timeout");end
endmodule
