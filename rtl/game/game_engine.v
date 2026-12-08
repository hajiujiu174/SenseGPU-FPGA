`timescale 1ns/1ps
module game_engine #(parameter integer CLK_HZ=100000000)(
 input wire clk_sys,rst,input wire tick,input wire enabled,input wire input_valid,
 input wire signed [15:0] game_x,game_y,
 input wire pause_req,resume_req,restart_req,
 output reg scene_update,output reg signed [23:0] scene_ball_x,scene_ball_y,
 output wire [15:0] scene_level,output reg [2:0] scene_state,
 output reg [31:0] scene_time_ms,output reg [15:0] scene_collisions,
 output reg result_valid,output reg [31:0] result_id
);
 localparam READY=0,RUNNING=1,PAUSED=2,WIN=3;
 assign scene_level=0;
 // Velocity has four fractional bits; position keeps the frozen Q12 format.
 reg signed [12:0] vxi,vyi;
 wire signed [8:0] vx=vxi>>>4,vy=vyi>>>4;
 reg [3:0] fraction_x,fraction_y;
 reg [1:0] extra_x,extra_y;
 reg allow_x,allow_y;
 reg signed [23:0] dx,dy,px,py,cx,cy;
 reg [3:0] wall;reg [2:0] step;reg [3:0] phase;reg touched;reg [5:0] goal_ticks;
 reg signed [5:0] control_x,control_y;
 reg [2:0] collision_wait;
 wire signed [23:0] xmin,xmax,ymin,ymax;
 level_rom walls(.index(wall),.xmin(xmin),.xmax(xmax),.ymin(ymin),.ymax(ymax));
 wire hit;collision_pipeline collision(.clk_sys(clk_sys),.rst(rst),.x(cx),.y(cy),.xmin(xmin),.xmax(xmax),.ymin(ymin),.ymax(ymax),.hit(hit));
 function signed [5:0] acceleration;
  input signed [15:0] u;reg signed [5:0] control;
  begin
   // Compare signed thresholds directly, avoiding the wide absolute-value
   // carry chain whose unused sum output Vivado 2024.2 failed to route.
   if(u>=16'sd1803 || u<= -16'sd1803)control=8;else if(u>=16'sd1563 || u<= -16'sd1563)control=7;
   else if(u>=16'sd1323 || u<= -16'sd1323)control=6;else if(u>=16'sd1083 || u<= -16'sd1083)control=5;
   else if(u>=16'sd843 || u<= -16'sd843)control=4;else if(u>=16'sd603 || u<= -16'sd603)control=3;
   else if(u>=16'sd363 || u<= -16'sd363)control=2;else if(u>=16'sd123 || u<= -16'sd123)control=1;else control=0;
   acceleration=u<0?-control:control;
  end
 endfunction
 function signed [12:0] velocity;
  input signed [12:0] v;input signed [5:0] control;
  reg signed [14:0] magnitude,damping,next;
  begin
   magnitude=v<0?-$signed({v[12],v}):$signed({v[12],v});
   damping=(magnitude+15'sd31)>>>5;if(v<0)damping=-damping;
   next=v+control*15'sd16-damping;
   velocity=next>3280?13'sd3280:next< -3280?-13'sd3280:next[12:0];
  end
 endfunction
 wire signed [12:0] nvx=velocity(vxi,control_x),nvy=velocity(vyi,control_y);
 wire signed [13:0] move_x=$signed({vxi[12],vxi})+$signed({10'd0,fraction_x});
 wire signed [13:0] move_y=$signed({vyi[12],vyi})+$signed({10'd0,fraction_y});
 wire signed [23:0] step_dx=allow_x?dx+(step<extra_x?24'sd1:24'sd0):24'sd0;
 wire signed [23:0] step_dy=allow_y?dy+(step<extra_y?24'sd1:24'sd0):24'sd0;
 wire signed [23:0] bounded_x,bounded_y;wire edge_x,edge_y;
 arena_bounds air_walls(.x(px+step_dx),.y(py+step_dy),.contained_x(bounded_x),.contained_y(bounded_y),.hit_x(edge_x),.hit_y(edge_y));
 always @(posedge clk_sys)begin
  if(rst)begin scene_ball_x<=-14336;scene_ball_y<=-14336;vxi<=0;vyi<=0;fraction_x<=0;fraction_y<=0;extra_x<=0;extra_y<=0;allow_x<=0;allow_y<=0;control_x<=0;control_y<=0;collision_wait<=0;dx<=0;dy<=0;px<=0;py<=0;cx<=0;cy<=0;wall<=0;step<=0;phase<=0;touched<=0;goal_ticks<=0;scene_state<=READY;scene_time_ms<=0;scene_collisions<=0;scene_update<=0;result_valid<=0;result_id<=0;end
  else begin
   scene_update<=0;result_valid<=0;
   if(restart_req)begin scene_ball_x<=-14336;scene_ball_y<=-14336;vxi<=0;vyi<=0;fraction_x<=0;fraction_y<=0;extra_x<=0;extra_y<=0;allow_x<=0;allow_y<=0;phase<=0;goal_ticks<=0;scene_state<=READY;scene_time_ms<=0;scene_collisions<=0;scene_update<=1;end
   else if(pause_req || !enabled || !input_valid)begin
    if(scene_state==RUNNING)begin scene_state<=PAUSED;scene_update<=1;end
    phase<=0;vxi<=0;vyi<=0;fraction_x<=0;fraction_y<=0;extra_x<=0;extra_y<=0;allow_x<=0;allow_y<=0;
   end else if(resume_req && (scene_state==READY || scene_state==PAUSED))begin scene_state<=RUNNING;scene_update<=1;end
   else if(scene_state==RUNNING)begin
    case(phase)
     0:if(tick)begin
      control_x<=acceleration(game_x);control_y<=acceleration(game_y);px<=scene_ball_x;py<=scene_ball_y;
      step<=0;touched<=0;scene_time_ms<=scene_time_ms+10;phase<=7;
     end
     7:begin vxi<=nvx;vyi<=nvy;phase<=8;end
     // Four collision substeps add up to the full displacement, including +/-1.
     8:begin dx<=move_x>>>6;dy<=move_y>>>6;extra_x<=move_x[5:4];extra_y<=move_y[5:4];fraction_x<=move_x[3:0];fraction_y<=move_y[3:0];allow_x<=1;allow_y<=1;phase<=1;end
     1:begin
      cx<=bounded_x;cy<=py;wall<=0;collision_wait<=3;phase<=2;
      if(edge_x)begin vxi<=0;allow_x<=0;fraction_x<=0;touched<=1;end
     end
     2:if(collision_wait!=0)collision_wait<=collision_wait-1'b1;else begin
      if(hit)begin cx<=px;vxi<=0;dx<=0;allow_x<=0;fraction_x<=0;touched<=1;end
      if(wall==6)phase<=3;else begin wall<=wall+1'b1;collision_wait<=3;end
     end
     3:begin
      px<=cx;cy<=bounded_y;wall<=0;collision_wait<=3;phase<=4;
      if(edge_y)begin vyi<=0;allow_y<=0;fraction_y<=0;touched<=1;end
     end
     4:if(collision_wait!=0)collision_wait<=collision_wait-1'b1;else begin
      if(hit)begin cy<=py;vyi<=0;dy<=0;allow_y<=0;fraction_y<=0;touched<=1;end
      if(wall==6)phase<=5;else begin wall<=wall+1'b1;collision_wait<=3;end
     end
     5:begin py<=cy;if(step==3)phase<=6;else begin step<=step+1'b1;phase<=1;end end
     6:begin
      scene_ball_x<=px;scene_ball_y<=py;scene_update<=1;phase<=0;
      if(touched && scene_collisions!=65535)scene_collisions<=scene_collisions+1'b1;
      if(px>12288 && py>12288 && vx<24'sd32 && vx> -24'sd32 && vy<24'sd32 && vy> -24'sd32)begin
       if(goal_ticks==29)begin scene_state<=WIN;result_valid<=1;result_id<=result_id+1'b1;end
       else goal_ticks<=goal_ticks+1'b1;
      end else goal_ticks<=0;
     end
     default:phase<=0;
    endcase
   end
  end
 end
endmodule
