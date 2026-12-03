module mode_controller(
 input wire clk_sys,rst,input wire [15:0] sw,input wire [4:0] press,
 input wire center_short,center_long,input wire [2:0] scene_state,
 input wire pose_valid,pose_hold,input wire remote_mode_write,input wire [1:0] remote_mode,
 input wire remote_view_write,input wire signed [15:0] remote_yaw,remote_pitch,
 input wire remote_game_write,input wire [1:0] remote_game_action,input wire remote_pause,
 input wire remote_calibrate,
 output reg [1:0] mode,output reg signed [15:0] view_yaw_cdeg,view_pitch_cdeg,
 output reg scene_abort,pause_req,resume_req,restart_req,calibrate,
 output reg [1:0] edit_parameter
);
 reg [1:0] old_page;
 function signed [15:0] yaw_step;input signed [15:0] old;input positive;reg signed [31:0] n;begin n=old+(positive?500:-500);yaw_step=n>18000?-18000:n< -18000?18000:n;end endfunction
 always @(posedge clk_sys)begin
  if(rst)begin old_page<=0;mode<=0;view_yaw_cdeg<=0;view_pitch_cdeg<=0;scene_abort<=0;pause_req<=0;resume_req<=0;restart_req<=0;calibrate<=0;edit_parameter<=0;end
  else begin
   old_page<=sw[1:0];scene_abort<=0;pause_req<=0;resume_req<=0;restart_req<=0;calibrate<=0;
   if(sw[1:0]!=old_page)begin mode<=sw[1:0];scene_abort<=1;pause_req<=1;end
   else if(remote_mode_write)begin mode<=remote_mode;scene_abort<=1;pause_req<=1;end
   if(press[1])edit_parameter<=edit_parameter+1'b1;
   else if(press[2])edit_parameter<=edit_parameter-1'b1;
   if(!sw[3] && (press[3] || press[4]))begin
    if(sw[4])begin
     if(press[4] && view_pitch_cdeg<4500)view_pitch_cdeg<=view_pitch_cdeg+500;
     else if(press[3] && view_pitch_cdeg> -4500)view_pitch_cdeg<=view_pitch_cdeg-500;
    end else view_yaw_cdeg<=yaw_step(view_yaw_cdeg,press[4]);
   end else if(remote_view_write)begin view_yaw_cdeg<=remote_yaw;view_pitch_cdeg<=remote_pitch;end
   if(center_short)begin
    if(mode==1)case(scene_state)
     0,2:if(pose_valid)resume_req<=1;
     1:pause_req<=1;
     default:restart_req<=1;
    endcase
   end else if(remote_pause)pause_req<=1;
   else if(remote_game_write)case(remote_game_action)
    0:pause_req<=1;1:if(pose_valid)resume_req<=1;2:restart_req<=1;default:begin end
   endcase
   if((center_long || remote_calibrate) && pose_valid && !pose_hold && (mode!=1 || scene_state!=1))calibrate<=1;
  end
 end
endmodule
