module orientation_matrix(
 input wire clk_sys,rst,start,input wire signed [15:0] roll,pitch,
 output wire busy,output reg done,
 output reg signed [17:0] r00,r01,r02,r10,r11,r12,r20,r21,r22
);
 reg [2:0] state;reg signed [15:0] angle_r,ap;reg signed [17:0] cr,sr,cp,sp;
 wire in_ready,out_valid;wire signed [17:0] c,s;wire error;
 wire request=(state==1 || state==3) && in_ready;
 cordic #(.OUTPUT_PIPELINE(1)) math(.clk_sys(clk_sys),.rst(rst),.in_valid(request),.in_ready(in_ready),.rotate(1'b1),
  .x(17'sd0),.y(17'sd0),.angle(angle_r),.out_valid(out_valid),.out_ready(1'b1),
  .atan_angle(),.cos_value(c),.sin_value(s),.error(error));
 assign busy=state!=0;
 function signed [17:0] mul;input signed [17:0] a,b;reg signed [35:0] p;begin p=a*b;mul=p>>>16;end endfunction
 always @(posedge clk_sys)begin
  if(rst)begin state<=0;done<=0;angle_r<=0;ap<=0;cr<=0;sr<=0;cp<=0;sp<=0;r00<=65536;r01<=0;r02<=0;r10<=0;r11<=65536;r12<=0;r20<=0;r21<=0;r22<=65536;end
  else begin done<=0;case(state)
   0:if(start)begin angle_r<=roll;ap<=pitch;state<=1;end
   1:if(in_ready)state<=2;
   2:if(out_valid)begin cr<=c;sr<=s;angle_r<=ap;state<=3;end
   3:if(in_ready)state<=4;
   4:if(out_valid)begin cp<=c;sp<=s;state<=5;end
   5:begin r00<=cp;r01<=mul(sp,sr);r02<=mul(sp,cr);r10<=0;r11<=cr;r12<=-sr;r20<=-sp;r21<=mul(cp,sr);r22<=mul(cp,cr);done<=1;state<=0;end
   default:state<=0;
  endcase end
 end
endmodule
