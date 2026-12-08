module command_router(
 input wire clk_sys,rst,ms_tick,input wire [31:0] ms,
 input wire remote_enable,local_action,input wire [1:0] mode,input wire [2:0] scene_state,
 input wire [15:0] sense_flags,input wire signed [15:0] roll,pitch,env_temp,board_temp,
 input wire [15:0] env_rh,fps,input wire [31:0] scene_time_ms,input wire [15:0] scene_collisions,
 input wire result_valid,input wire [31:0] result_id,
 input wire req_valid,output wire req_ready,input wire [7:0] req_type,req_seq,req_len,input wire [383:0] req_payload,
 output reg rsp_valid,input wire rsp_ready,output reg [7:0] rsp_type,rsp_seq,rsp_len,output reg [383:0] rsp_payload,
 output reg online,output reg lost_remote_pause,
 output reg mode_write,output reg [1:0] requested_mode,
 output reg view_write,output reg signed [15:0] requested_yaw,requested_pitch,
 output reg game_write,output reg [1:0] game_action,output reg calibrate,
 output reg phone_active,output wire phone_valid,
 output reg signed [15:0] phone_x,phone_y,
 output reg cfg_write,output reg signed [15:0] cfg_temp_high,cfg_temp_clear,
 output reg [15:0] cfg_rh_high,cfg_rh_clear,input wire cfg_accepted,cfg_rejected,
 output reg [31:0] dropped_results,dropped_events
);
 reg [2:0] state;reg [7:0] kind,seq,len;reg [383:0] data;
 reg [31:0] heartbeat,session;reg remote_play;
 reg [7:0] rate,async_seq;reg [15:0] telemetry_age,cfg_age;
 reg [7:0] cache_valid;reg [2:0] cache_next;
 reg [7:0] key_seq[0:7],key_type[0:7],key_len[0:7],cached_type[0:7],cached_len[0:7];
 reg [383:0] key_data[0:7],cached_data[0:7];reg [31:0] cache_ms[0:7];
 integer j,k,match;reg conflict;
 reg [7:0] lookup_candidate,lookup_header,cache_matches,cache_conflicts;
 reg [5:0] lookup_chunks[0:7];
 reg [103:0] results[0:3];reg [1:0] rh,rt;reg [2:0] rc;
 reg event_pending;reg [55:0] event_data;reg old_alarm;
 reg [8:0] phone_age;
 assign phone_valid=phone_active && phone_age<400 && online && remote_enable;
 wire [15:0] ble_flags={6'd0,phone_valid,phone_active,remote_enable,online,sense_flags[5:0]};
 // Pipeline degree conversion with matching metadata, keeping each snapshot atomic.
 reg signed [22:0] roll_product,pitch_product;
 reg [119:0] status_meta;
 reg [151:0] status_data;
 function signed [15:0] rounded_cdeg;input signed [22:0] n;
 begin rounded_cdeg=(n+(n<0?23'sd63:23'sd64))>>>7;end endfunction
 always @(posedge clk_sys)begin
  if(rst)begin roll_product<=0;pitch_product<=0;status_meta<=0;status_data<=0;end
  else begin
   roll_product<=$signed(roll)*23'sd100;pitch_product<=$signed(pitch)*23'sd100;
   status_meta<={fps,board_temp,env_rh,env_temp,ble_flags,{6'd0,mode},ms};
   status_data<={status_meta[119:56],rounded_cdeg(pitch_product),rounded_cdeg(roll_product),status_meta[55:0]};
  end
 end
 wire [15:0] telemetry_interval=rate==1?16'd1000:rate==5?16'd200:16'd100;
 wire take_result=state==0 && !rsp_valid && !req_valid && online && rc!=0;
 wire put_result=result_valid && (rc<4 || take_result);
 wire [7:0] event_code=sense_flags[14]?8'd2:sense_flags[13]?8'd1:sense_flags[4]!=old_alarm?(sense_flags[4]?8'd3:8'd4):8'd0;
 assign req_ready=state==0 && !rsp_valid;
 always @* begin
  match=-1;conflict=|cache_conflicts;
  for(j=0;j<8;j=j+1)if(cache_matches[j])match=j;
 end
 task reply;
  input [7:0] response_type,response_length;input [383:0] response_data;
  begin
   rsp_valid<=1;rsp_type<=response_type;rsp_seq<=seq;rsp_len<=response_length;rsp_payload<=response_data;state<=0;
   cache_valid[cache_next]<=1;key_seq[cache_next]<=seq;key_type[cache_next]<=kind;key_len[cache_next]<=len;key_data[cache_next]<=data;
   cache_ms[cache_next]<=ms;cached_type[cache_next]<=response_type;cached_len[cache_next]<=response_length;cached_data[cache_next]<=response_data;cache_next<=cache_next+1'b1;
  end
 endtask
 task ack;input [7:0] code;begin reply(8'h80,8'd2,{368'd0,code,kind});end endtask
 wire signed [15:0] view_yaw=data[15:0],view_pitch=data[31:16];
 wire signed [15:0] axis_x=data[23:8],axis_y=data[39:24];
 wire signed [15:0] th=data[15:0],tc=data[31:16];wire [15:0] hh=data[47:32],hc=data[63:48];
 always @(posedge clk_sys)begin
  if(rst)begin
   state<=0;kind<=0;seq<=0;len<=0;data<=0;rsp_valid<=0;rsp_type<=0;rsp_seq<=0;rsp_len<=0;rsp_payload<=0;
   online<=0;heartbeat<=0;session<=0;remote_play<=0;lost_remote_pause<=0;rate<=0;async_seq<=0;telemetry_age<=0;cfg_age<=0;
   phone_active<=0;phone_age<=400;phone_x<=0;phone_y<=0;
   mode_write<=0;requested_mode<=0;view_write<=0;requested_yaw<=0;requested_pitch<=0;game_write<=0;game_action<=0;calibrate<=0;
   cfg_write<=0;cfg_temp_high<=0;cfg_temp_clear<=0;cfg_rh_high<=0;cfg_rh_clear<=0;cache_valid<=0;cache_next<=0;
   rh<=0;rt<=0;rc<=0;event_pending<=0;event_data<=0;old_alarm<=0;dropped_results<=0;dropped_events<=0;
   lookup_candidate<=0;lookup_header<=0;cache_matches<=0;cache_conflicts<=0;
   for(k=0;k<8;k=k+1)lookup_chunks[k]<=0;
  end else begin
   mode_write<=0;view_write<=0;game_write<=0;calibrate<=0;cfg_write<=0;lost_remote_pause<=0;old_alarm<=sense_flags[4];
   if(rsp_valid && rsp_ready)rsp_valid<=0;
   if(local_action)remote_play<=0;
   // Local control and authorization always reclaim the board immediately.
   if(phone_active && (local_action || !remote_enable || !online || mode!=1))begin
    phone_active<=0;phone_age<=400;phone_x<=0;phone_y<=0;lost_remote_pause<=1;
   end
   if(put_result)begin results[rt]<={result_id,8'd1,scene_collisions,scene_time_ms,16'd0};rt<=rt+1'b1;end
   else if(result_valid)dropped_results<=dropped_results+1'b1;
   if(take_result)rh<=rh+1'b1;
   case({put_result,take_result})2'b10:rc<=rc+1'b1;2'b01:rc<=rc-1'b1;default:begin end endcase
   if(event_code!=0)begin
    if(event_pending)dropped_events<=dropped_events+1'b1;
    event_pending<=1;event_data<={ms,ble_flags,event_code};
   end
   if(ms_tick)begin
    if(phone_active && phone_age<400)begin
     phone_age<=phone_age+1'b1;
     if(phone_age==399)begin phone_x<=0;phone_y<=0;lost_remote_pause<=1;end
    end
    if(online)begin
     if(heartbeat==2999)begin online<=0;rate<=0;cache_valid<=0;remote_play<=0;phone_active<=0;phone_age<=400;phone_x<=0;phone_y<=0;if(remote_play || phone_active)lost_remote_pause<=1;end
     else heartbeat<=heartbeat+1'b1;
    end
    if(rate!=0 && telemetry_age<1000)telemetry_age<=telemetry_age+1'b1;
    if(state==2)cfg_age<=cfg_age+1'b1;
   end
   case(state)
    0:if(req_valid && req_ready)begin kind<=req_type;seq<=req_seq;len<=req_len;data<=req_payload;state<=3;end
      else if(!rsp_valid && online)begin
       if(rc!=0)begin rsp_valid<=1;rsp_type<=8'h82;rsp_seq<=async_seq;rsp_len<=13;rsp_payload<={280'd0,results[rh]};async_seq<=async_seq+1'b1;end
       else if(event_pending)begin rsp_valid<=1;rsp_type<=8'h83;rsp_seq<=async_seq;rsp_len<=7;rsp_payload<={328'd0,event_data};async_seq<=async_seq+1'b1;if(event_code==0)event_pending<=0;end
       else if(rate!=0 && telemetry_age>=telemetry_interval)begin rsp_valid<=1;rsp_type<=8'h81;rsp_seq<=async_seq;rsp_len<=19;rsp_payload<={232'd0,status_data};async_seq<=async_seq+1'b1;telemetry_age<=0;end
      end
    // Split the full 48-byte dedup comparison before the response mux.
    3:begin
     for(k=0;k<8;k=k+1)begin
      lookup_candidate[k]<=cache_valid[k] && ms-cache_ms[k]<1000 && key_seq[k]==seq;
      lookup_header[k]<=key_type[k]==kind && key_len[k]==len;
      lookup_chunks[k]<={key_data[k][383:320]==data[383:320],key_data[k][319:256]==data[319:256],
       key_data[k][255:192]==data[255:192],key_data[k][191:128]==data[191:128],
       key_data[k][127:64]==data[127:64],key_data[k][63:0]==data[63:0]};
     end
     state<=4;
    end
    4:begin
     for(k=0;k<8;k=k+1)begin
      cache_matches[k]<=lookup_candidate[k] && lookup_header[k] && (&lookup_chunks[k]);
      cache_conflicts[k]<=lookup_candidate[k] && !(lookup_header[k] && (&lookup_chunks[k]));
     end
     state<=1;
    end
    1:if(online && match>=0)begin rsp_valid<=1;rsp_type<=cached_type[match];rsp_seq<=seq;rsp_len<=cached_len[match];rsp_payload<=cached_data[match];state<=0;end
      else if(online && conflict)begin rsp_valid<=1;rsp_type<=8'h80;rsp_seq<=seq;rsp_len<=2;rsp_payload<={368'd0,8'd1,kind};state<=0;end
      else if(kind==1)begin
       if(len!=0)ack(1);
       else begin online<=1;heartbeat<=0;session<=session+1'b1;rate<=0;remote_play<=0;phone_active<=0;phone_age<=400;phone_x<=0;phone_y<=0;if(phone_active || remote_play)lost_remote_pause<=1;cache_valid<=0;reply(8'h84,7,{328'd0,(session+32'd1),16'h001f,8'd1});end
      end
      else if(!online)ack(3);
      else case(kind)
       8'h02:if(len==0)reply(8'h81,19,{232'd0,status_data});else ack(1);
       8'h16:if(len==4)begin heartbeat<=0;reply(8'h16,4,{352'd0,data[31:0]});end else ack(1);
       8'h15:if(len==1 && (data[7:0]==0 || data[7:0]==1 || data[7:0]==5 || data[7:0]==10))begin rate<=data[7:0];telemetry_age<=0;ack(0);end else ack(1);
       8'h10,8'h11,8'h12,8'h13,8'h14,8'h17:begin
        if(!remote_enable)ack(3);else if(local_action)ack(2);
        else case(kind)
         8'h10:if(len==1 && data[7:0]<4)begin mode_write<=1;requested_mode<=data[1:0];ack(0);end else ack(1);
         8'h11:if(len!=0)ack(1);else if(!sense_flags[1] || sense_flags[2] || sense_flags[11] || (mode==1 && scene_state==1))ack(2);else begin calibrate<=1;ack(0);end
         8'h12:if(len==4 && view_yaw>=-18000 && view_yaw<=18000 && view_pitch>=-4500 && view_pitch<=4500)begin view_write<=1;requested_yaw<=view_yaw;requested_pitch<=view_pitch;ack(0);end else ack(1);
         8'h13:if(len==1 && data[7:0]<3)begin game_write<=1;game_action<=data[1:0];remote_play<=data[7:0]!=0;ack(0);end else ack(1);
         // PHONE_INPUT: action 0=release, 1=sample, 2=explicit takeover.
         // Ordinary samples cannot retake control after a local action/revoke.
         8'h17:if(len!=5 || data[7:0]>2 || axis_x< -4096 || axis_x>4096 || axis_y< -4096 || axis_y>4096)ack(1);
          else if((data[7:0]!=0 && mode!=1) || (data[7:0]==1 && !phone_active))ack(2);
          else begin
           phone_active<=data[7:0]!=0;phone_age<=data[7:0]!=0?0:400;
           phone_x<=data[7:0]!=0?axis_x:16'sd0;phone_y<=data[7:0]!=0?axis_y:16'sd0;
           if(data[7:0]==0 && phone_active)lost_remote_pause<=1;
           ack(0);
          end
         8'h14:if(len==8 && th>=-4000 && th<=12500 && tc>=-4000 && tc<th && hh<=10000 && hc<hh)begin cfg_temp_high<=th;cfg_temp_clear<=tc;cfg_rh_high<=hh;cfg_rh_clear<=hc;cfg_write<=1;cfg_age<=0;state<=2;end else ack(1);
         default:ack(1);
        endcase
       end
       default:ack(1);
      endcase
    2:if(cfg_accepted)ack(0);else if(cfg_rejected)ack(1);else if(cfg_age>=10)ack(2);
    default:state<=0;
   endcase
  end
 end
endmodule
