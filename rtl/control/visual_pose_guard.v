`timescale 1ns/1ps
// Display-only adaptive low-pass plus hysteresis, sampled once per frame.
// Four fractional guard bits prevent slow motion from sticking after rounding.
// Physics continues to use fresh gravity data on its independent input path.
module visual_pose_guard #(parameter integer DEADBAND=32,
 parameter integer FAST_THRESHOLD=512)(
 input wire clk_sys,rst,frame_sample,input wire signed [15:0] roll,pitch,
 output reg signed [15:0] display_roll,display_pitch,output reg sample_done
);
 reg initialized;
 reg [3:0] state;
 reg signed [20:0] filtered_roll,filtered_pitch;
 reg signed [21:0] raw_delta_roll,delta_roll,delta_pitch,step_roll,step_pitch,value_roll,value_pitch;
 reg signed [15:0] rounded_roll,rounded_pitch;
 reg signed [16:0] raw_dr,dr,dp;
 // Each stage contains at most one carry-chain addition. The whole transaction
 // is below 0.1 us at 100 MHz and finishes before the renderer clears its page.
 always @(posedge clk_sys)begin
  if(rst)begin
   initialized<=0;state<=0;sample_done<=0;filtered_roll<=0;filtered_pitch<=0;display_roll<=0;display_pitch<=0;
   raw_delta_roll<=0;delta_roll<=0;delta_pitch<=0;step_roll<=0;step_pitch<=0;value_roll<=0;value_pitch<=0;
   rounded_roll<=0;rounded_pitch<=0;raw_dr<=0;dr<=0;dp<=0;
  end else begin
   sample_done<=0;
   case(state)
    0:if(frame_sample)begin
     initialized<=1;
     if(!initialized)begin
      filtered_roll<=$signed({roll,4'b0});filtered_pitch<=$signed({pitch,4'b0});
      display_roll<=roll;display_pitch<=pitch;sample_done<=1;
     end else begin
      raw_delta_roll<=$signed({roll[15],roll,4'b0})-$signed({filtered_roll[20],filtered_roll});
      delta_pitch<=$signed({pitch[15],pitch,4'b0})-$signed({filtered_pitch[20],filtered_pitch});state<=1;
     end
    end
    1:begin
     if(raw_delta_roll>22'sd368640)delta_roll<=raw_delta_roll-22'sd737280;
     else if(raw_delta_roll< -22'sd368640)delta_roll<=raw_delta_roll+22'sd737280;
     else delta_roll<=raw_delta_roll;
     state<=2;
    end
    2:begin
     // Small hand tremor: 1/8. Intentional large movements: 1/2.
     step_roll<=(delta_roll>=FAST_THRESHOLD*16 || delta_roll<=-FAST_THRESHOLD*16)?(delta_roll>>>1):(delta_roll>>>3);
     step_pitch<=(delta_pitch>=FAST_THRESHOLD*16 || delta_pitch<=-FAST_THRESHOLD*16)?(delta_pitch>>>1):(delta_pitch>>>3);state<=3;
    end
    3:begin
     value_roll<=$signed({filtered_roll[20],filtered_roll})+step_roll;
     value_pitch<=$signed({filtered_pitch[20],filtered_pitch})+step_pitch;state<=4;
    end
    4:begin
     if(value_roll>22'sd368640)filtered_roll<=value_roll-22'sd737280;
     else if(value_roll< -22'sd368640)filtered_roll<=value_roll+22'sd737280;
     else filtered_roll<=value_roll[20:0];
     filtered_pitch<=value_pitch[20:0];state<=5;
    end
    5:begin rounded_roll<=(filtered_roll+21'sd8)>>>4;rounded_pitch<=(filtered_pitch+21'sd8)>>>4;state<=6;end
    6:begin
     raw_dr<=$signed({rounded_roll[15],rounded_roll})-$signed({display_roll[15],display_roll});
     dp<=$signed({rounded_pitch[15],rounded_pitch})-$signed({display_pitch[15],display_pitch});state<=7;
    end
    7:begin
     if(raw_dr>17'sd23040)dr<=raw_dr-17'sd46080;
     else if(raw_dr< -17'sd23040)dr<=raw_dr+17'sd46080;
     else dr<=raw_dr;state<=8;
    end
    8:begin
     if(dr>=DEADBAND || dr<=-DEADBAND)display_roll<=rounded_roll;
     if(dp>=DEADBAND || dp<=-DEADBAND)display_pitch<=rounded_pitch;
     sample_done<=1;state<=0;
    end
    default:state<=0;
   endcase
  end
 end
endmodule
