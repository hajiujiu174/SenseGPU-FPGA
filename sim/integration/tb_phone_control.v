`timescale 1ns/1ps
module tb_phone_control;
 reg clk=0,rst=1,ms_tick=0,remote_enable=0,local_action=0,tick=0;
 always #5 clk=~clk;
 reg [31:0] ms=0;reg [1:0] mode=1;
 reg req=0,ready=0;reg [7:0] kind=0,seq=0,len=0;reg [383:0] data=0;
 wire req_ready,rsp_valid,online,lost,active,valid,game_write;wire [1:0] action;
 wire signed [15:0] x,y;wire [383:0] payload;wire [7:0] rsp_type;
 wire [2:0] scene;wire signed [23:0] ball_x,ball_y;
 command_router router(.clk_sys(clk),.rst(rst),.ms_tick(ms_tick),.ms(ms),.remote_enable(remote_enable),.local_action(local_action),
  .mode(mode),.scene_state(scene),.sense_flags(16'd0),.roll(16'd0),.pitch(16'd0),.env_temp(16'd0),.board_temp(16'd0),.env_rh(16'd0),.fps(16'd6000),
  .scene_time_ms(32'd0),.scene_collisions(16'd0),.result_valid(1'b0),.result_id(32'd0),
  .req_valid(req),.req_ready(req_ready),.req_type(kind),.req_seq(seq),.req_len(len),.req_payload(data),
  .rsp_valid(rsp_valid),.rsp_ready(ready),.rsp_type(rsp_type),.rsp_seq(),.rsp_len(),.rsp_payload(payload),
  .online(online),.lost_remote_pause(lost),.mode_write(),.requested_mode(),.view_write(),.requested_yaw(),.requested_pitch(),
  .game_write(game_write),.game_action(action),.calibrate(),.phone_active(active),.phone_valid(valid),.phone_x(x),.phone_y(y),
  .cfg_write(),.cfg_temp_high(),.cfg_temp_clear(),.cfg_rh_high(),.cfg_rh_clear(),.cfg_accepted(1'b0),.cfg_rejected(1'b0),.dropped_results(),.dropped_events());
 // Board pose is deliberately invalid throughout this test.
 game_engine game(.clk_sys(clk),.rst(rst),.tick(tick),.enabled(mode==1),.input_valid(active&&valid),.game_x(x),.game_y(y),
  .pause_req(lost||(game_write&&action==0)),.resume_req(game_write&&action==1&&valid),.restart_req(game_write&&action==2),
  .scene_update(),.scene_ball_x(ball_x),.scene_ball_y(ball_y),.scene_level(),.scene_state(scene),.scene_time_ms(),.scene_collisions(),.result_valid(),.result_id());
 task request;input [7:0] t,s,l;input [383:0] p;begin
  wait(req_ready);@(negedge clk);kind=t;seq=s;len=l;data=p;req=1;@(negedge clk);req=0;wait(rsp_valid);
 end endtask
 task consume;begin @(negedge clk);ready=1;@(negedge clk);ready=0;repeat(3)@(negedge clk);end endtask
 task ack;input [7:0] code;begin if(rsp_type!=8'h80 || payload[15:8]!=code)$fatal(1,"ACK %h expected %h",payload[15:8],code);consume;end endtask
 task millis;input integer n;integer i;begin for(i=0;i<n;i=i+1)begin @(negedge clk);ms_tick=1;ms=ms+1;@(negedge clk);ms_tick=0;end end endtask
 task input_frame;input [7:0] s,en;input signed [15:0] ax,ay;begin request('h17,s,5,{344'd0,ay,ax,en});ack(0);end endtask
 task game_tick;begin @(negedge clk);tick=1;@(negedge clk);tick=0;repeat(250)@(negedge clk);end endtask
 integer i,u,mag,expected;reg signed [23:0] before_x;
 initial begin
  for(u=-32768;u<=32767;u=u+1)begin
   mag=u<0?-u:u;
   expected=mag>=1803?8:mag>=1563?7:mag>=1323?6:mag>=1083?5:mag>=843?4:mag>=603?3:mag>=363?2:mag>=123?1:0;
   if(u<0)expected=-expected;
   if($signed(game.acceleration(u))!=expected)$fatal(1,"acceleration equivalence at %d",u);
  end
  repeat(4)@(negedge clk);rst=0;
  request(1,1,0,0);if(rsp_type!='h84||!payload[12])$fatal(1,"capability missing");consume;
  request('h17,2,5,{344'd0,16'd0,16'd1500,8'd1});ack(3);if(active)$fatal(1,"unauthorized");
  remote_enable=1;request('h17,3,5,{344'd0,16'd0,16'd4097,8'd1});ack(1);
  request('h17,4,4,0);ack(1);
  mode=0;request('h17,5,5,1);ack(2);mode=1;
  input_frame(6,2,1500,0);if(!active||!valid||x!=1500)$fatal(1,"input not accepted");
  request('h13,7,1,1);ack(0);if(scene!=1)$fatal(1,"phone cannot start without board pose");
  before_x=ball_x;for(i=0;i<20;i=i+1)game_tick;
  if(ball_x<=before_x)$fatal(1,"phone axis did not move ball");
  input_frame(8,1,-2000,1000);if(x!= -2000||y!=1000)$fatal(1,"signed axis");
  millis(399);if(!valid||scene!=1)$fatal(1,"lease expired early");
  millis(1);repeat(5)@(negedge clk);if(valid||scene!=2||x!=0||y!=0)$fatal(1,"stale input did not pause");
  // Cached replay must never refresh a stale motion lease.
  input_frame(8,1,-2000,1000);if(valid)$fatal(1,"duplicate renewed lease");
  input_frame(9,1,1000,0);if(!valid||scene!=2)$fatal(1,"recovery auto resumed");
  request('h13,10,1,1);ack(0);if(scene!=1)$fatal(1,"resume");
  remote_enable=0;repeat(5)@(negedge clk);if(active||valid||scene!=2)$fatal(1,"SW2 revoke");remote_enable=1;
  input_frame(11,2,500,0);request('h13,12,1,1);ack(0);
  local_action=1;repeat(5)@(negedge clk);local_action=0;if(active||scene!=2)$fatal(1,"local takeover");
  request('h17,22,5,{344'd0,16'd0,16'd500,8'd1});ack(2);if(active)$fatal(1,"sample stole local control");
  input_frame(13,2,500,0);request('h13,14,1,1);ack(0);
  input_frame(15,0,0,0);if(active||scene!=2)$fatal(1,"disable must pause");
  input_frame(16,2,500,0);request('h13,17,1,1);ack(0);
  request(1,18,0,0);consume;if(active||scene!=2)$fatal(1,"new session must disarm");
  input_frame(19,2,500,0);mode=0;repeat(5)@(negedge clk);if(active)$fatal(1,"mode exit");mode=1;
  input_frame(20,2,500,0);request('h13,21,1,1);ack(0);millis(3000);repeat(5)@(negedge clk);
  if(online||active||scene!=2)$fatal(1,"heartbeat timeout");
  $display("PASS tb_phone_control: movement, lease, replay, authorization, takeover, recovery");$finish;
 end
 initial begin #1000000;$fatal(1,"timeout");end
endmodule
