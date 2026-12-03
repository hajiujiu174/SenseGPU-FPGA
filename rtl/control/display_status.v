// Decimal formatter for the eight-digit display. Values are hundredths,
// game time is milliseconds with the final BCD digit omitted.
module display_status(
 input wire clk_sys,rst,ms_tick,input wire [31:0] ms,scene_time_ms,
 input wire [1:0] mode,edit_parameter,input wire edit_mode,input wire [15:0] flags,
 input wire signed [15:0] env_temp,board_temp,temp_high,temp_clear,
 input wire [15:0] env_rh,rh_high,rh_clear,
 output reg [31:0] digits,output reg [7:0] decimal_points
);
 reg active;reg [5:0] bitno;reg [31:0] binary,bcd;reg [31:0] adjusted;
 reg [3:0] label;reg negative,valid_value,time_value;integer i;
 reg signed [16:0] selected;reg [3:0] selected_label;reg selected_valid;
 always @* begin
  selected=env_temp;selected_label=10;selected_valid=flags[3];
  if(edit_mode)case(edit_parameter)
   0:begin selected=temp_high;selected_label=10;selected_valid=1;end
   1:begin selected=temp_clear;selected_label=10;selected_valid=1;end
   2:begin selected={1'b0,rh_high};selected_label=12;selected_valid=1;end
   3:begin selected={1'b0,rh_clear};selected_label=12;selected_valid=1;end
  endcase
  else case(ms[12:11])
   1:begin selected={1'b0,env_rh};selected_label=12;selected_valid=flags[3];end
   2:begin selected=board_temp;selected_label=11;selected_valid=flags[5];end
   default:begin end
  endcase
  adjusted=bcd;
  for(i=0;i<8;i=i+1)if(bcd[i*4+:4]>=5)adjusted[i*4+:4]=bcd[i*4+:4]+4'd3;
 end
 always @(posedge clk_sys)begin
  if(rst)begin active<=0;bitno<=0;binary<=0;bcd<=0;digits<=32'hffffffff;decimal_points<=0;label<=0;negative<=0;valid_value<=0;time_value<=0;end
  else if(!active)begin
   if(ms_tick)begin active<=1;bitno<=0;bcd<=0;time_value<=mode==1&&!edit_mode;
    if(mode==1&&!edit_mode)begin binary<=scene_time_ms>99999990?99999990:scene_time_ms;label<=13;negative<=0;valid_value<=1;end
    else begin binary<=selected<0?-$signed(selected):selected;label<=selected_label;negative<=selected<0;valid_value<=selected_valid;end
   end
  end else begin
   bcd<={adjusted[30:0],binary[31]};binary<={binary[30:0],1'b0};bitno<=bitno+1'b1;
   if(bitno==32)begin
    active<=0;decimal_points<=8'b00000100;
    if(!valid_value)digits<={label,28'heeeeeee};
    else if(time_value)digits<={label,bcd[31:4]};
    else digits<={label,4'hf,(negative?4'he:4'hf),bcd[19:0]};
   end
  end
 end
endmodule
