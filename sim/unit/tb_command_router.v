`timescale 1ns/1ps
module tb_command_router;
 reg clk=0,rst=1,ms_tick=0,remote_enable=0,local_action=0;reg [31:0] ms=0;always #5 clk=~clk;
 reg req_valid=0,rsp_ready=0;reg [7:0] kind=0,seq=0,len=0;reg [383:0] data=0;
 wire req_ready,rsp_valid,online,lost,mode_write,view_write,game_write,calibrate,cfg_write;
 wire [7:0] rsp_type,rsp_seq,rsp_len;wire [383:0] payload;reg accepted=0,rejected=0;reg result=0;reg [15:0] flags=16'h002f;integer restarts=0;
 command_router dut(.clk_sys(clk),.rst(rst),.ms_tick(ms_tick),.ms(ms),.remote_enable(remote_enable),.local_action(local_action),.mode(2'd1),.scene_state(3'd2),
 .sense_flags(flags),.roll(16'sd3840),.pitch(-16'sd3840),.env_temp(16'sd2500),.board_temp(16'sd2700),.env_rh(16'd5000),.fps(16'd3000),.scene_time_ms(32'd12340),.scene_collisions(16'd7),.result_valid(result),.result_id(32'd1),
 .req_valid(req_valid),.req_ready(req_ready),.req_type(kind),.req_seq(seq),.req_len(len),.req_payload(data),.rsp_valid(rsp_valid),.rsp_ready(rsp_ready),.rsp_type(rsp_type),.rsp_seq(rsp_seq),.rsp_len(rsp_len),.rsp_payload(payload),
 .online(online),.lost_remote_pause(lost),.mode_write(mode_write),.requested_mode(),.view_write(view_write),.requested_yaw(),.requested_pitch(),.game_write(game_write),.game_action(),.calibrate(calibrate),.cfg_write(cfg_write),.cfg_temp_high(),.cfg_temp_clear(),.cfg_rh_high(),.cfg_rh_clear(),.cfg_accepted(accepted),.cfg_rejected(rejected),.dropped_results(),.dropped_events());
 always @(posedge clk)if(game_write)restarts=restarts+1;
 task request;input [7:0] t,s,l;input [383:0] p;begin
  wait(req_ready);@(negedge clk);kind=t;seq=s;len=l;data=p;req_valid=1;@(negedge clk);req_valid=0;
 end endtask
 task consume;begin wait(rsp_valid);@(negedge clk);rsp_ready=1;@(negedge clk);rsp_ready=0;end endtask
 task expect_ack;input [7:0] code;begin wait(rsp_valid);if(rsp_type!=8'h80||payload[15:8]!=code)$fatal(1,"ACK mismatch type %h code %h expected %h",rsp_type,payload[15:8],code);consume;end endtask
 task millis;input integer count;integer n;begin for(n=0;n<count;n=n+1)begin @(negedge clk);ms_tick=1;ms=ms+1;@(negedge clk);ms_tick=0;end end endtask
 initial begin
  repeat(3)@(negedge clk);rst=0;
  request(2,0,0,0);expect_ack(3);
  request(1,1,0,0);wait(rsp_valid);if(rsp_type!=8'h84||!online)$fatal(1,"HELLO");consume;
  request(2,2,0,0);wait(rsp_valid);if(rsp_type!=8'h81||rsp_len!=19||$signed(payload[71:56])!=3000||$signed(payload[87:72])!= -3000||payload[47:40]!=8'h6f)$fatal(1,"STATUS units/flags");consume;
  request('h13,3,1,2);expect_ack(3);
  remote_enable=1;
  request('h13,4,1,2);expect_ack(0);request('h13,4,1,2);expect_ack(0);
  if(restarts!=1)$fatal(1,"duplicate executed %d",restarts);
  request('h13,4,1,1);expect_ack(1);
  request('h12,5,4,384'h00004651);expect_ack(1);
  request('h14,6,8,{320'd0,16'd7500,16'd8000,16'd3300,16'd3500});
  wait(cfg_write);repeat(5)@(negedge clk);if(rsp_valid)$fatal(1,"ACK before sensor accepts");accepted=1;@(negedge clk);accepted=0;expect_ack(0);
  local_action=1;request('h10,7,1,0);expect_ack(2);local_action=0;
  request('h13,8,1,1);expect_ack(0);
  millis(3000);if(online)$fatal(1,"heartbeat timeout missing");
  request(2,9,0,0);expect_ack(3);
  request(1,10,0,0);consume;result=1;@(negedge clk);result=0;wait(rsp_valid);if(rsp_type!=8'h82||rsp_len!=13)$fatal(1,"result missing");consume;
  flags[13]=1;@(negedge clk);flags[13]=0;wait(rsp_valid);if(rsp_type!=8'h83||payload[7:0]!=1)$fatal(1,"calibration event missing");consume;
  $display("PASS tb_command_router");$finish;
 end
 initial begin #200000;$fatal(1,"timeout");end
endmodule
