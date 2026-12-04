`timescale 1ns/1ps
// P1 triangle scan converter. Same integer samples/top-left rule as rasterizer.
// Divide only three times per triangle, in parallel, to obtain Q16.16 depth
// origin and gradients. Increment edge functions and depth at one sample/clock.
// Truncation of the gradients changes inverse depth by at most one integer unit
// over a 320x240 viewport; covered pixels are exact and independent of stalls.
module rasterizer_fast(
 input wire clk_sys,rst,in_valid,output wire in_ready,input wire cull_backface,
 input wire signed [10:0] x0,y0,x1,y1,x2,y2,input wire [15:0] q0,q1,q2,tri_color,
 output wire frag_valid,input wire frag_ready,output wire [8:0] frag_x,output wire [7:0] frag_y,
 output wire [16:0] frag_addr,output wire [15:0] frag_q,frag_color,output wire busy,output reg done
);
 localparam IDLE=0,AREA_MUL=1,AREA_SUB=2,NORMALIZE=3,EDGES=4,EDGE_MUL=5,EDGE_SUB=6,
            Q_MUL=7,Q_SUM=8,Q_TOTAL=9,DIV_LOAD=10,DIVIDE=11,DIV_PACK=12,SCAN=13,FINISH=14;
 reg [3:0] state;
 reg signed [10:0] vx[0:2],vy[0:2];reg [15:0] vq[0:2];
 reg signed [11:0] ax1,ay1,ax2,ay2;
 reg signed [23:0] area_p0,area_p1,area_raw;
 reg [23:0] area;
 reg cull;
 reg [15:0] color;
 reg [8:0] min_x,max_x,cur_x;reg [7:0] min_y,max_y,cur_y;
 reg signed [10:0] bx0,bx1,by0,by1;
 reg signed [11:0] edx[0:2],edy[0:2],ox[0:2],oy[0:2];
 reg signed [23:0] ep0[0:2],ep1[0:2],erow[0:2],ecur[0:2];
 reg [2:0] top_left;
 reg signed [41:0] products[0:8];reg signed [42:0] sums[0:2];
 reg signed [63:0] numerator[0:2],gradient_x,gradient_y,qrow,qcur;
 reg [63:0] div_num[0:2],div_quot[0:2];reg [24:0] div_rem[0:2];reg [2:0] div_sign;
 reg [5:0] div_bit;
 reg [25:0] shifted_rem;
 integer i,a,b;
 assign in_ready=state==IDLE;assign busy=state!=IDLE;
 wire inside_triangle=(ecur[0]>0||(ecur[0]==0&&top_left[0])) &&
             (ecur[1]>0||(ecur[1]==0&&top_left[1])) &&
             (ecur[2]>0||(ecur[2]==0&&top_left[2]));
 assign frag_valid=state==SCAN && inside_triangle;
 assign frag_x=cur_x;assign frag_y=cur_y;
 assign frag_addr={1'b0,cur_y,8'd0}+{3'd0,cur_y,6'd0}+{8'd0,cur_x};
 assign frag_q=qcur[63]?16'd0:(|qcur[62:32])?16'hffff:qcur[31:16];
 assign frag_color=color;
 always @(posedge clk_sys)begin
  if(rst)begin
   state<=IDLE;done<=0;cull<=0;color<=0;area<=0;area_p0<=0;area_p1<=0;area_raw<=0;
   ax1<=0;ay1<=0;ax2<=0;ay2<=0;min_x<=0;max_x<=0;min_y<=0;max_y<=0;cur_x<=0;cur_y<=0;
   top_left<=0;gradient_x<=0;gradient_y<=0;qrow<=0;qcur<=0;div_bit<=0;div_sign<=0;
   for(i=0;i<3;i=i+1)begin vx[i]<=0;vy[i]<=0;vq[i]<=0;edx[i]<=0;edy[i]<=0;ox[i]<=0;oy[i]<=0;ep0[i]<=0;ep1[i]<=0;erow[i]<=0;ecur[i]<=0;sums[i]<=0;numerator[i]<=0;div_num[i]<=0;div_quot[i]<=0;div_rem[i]<=0;end
   for(i=0;i<9;i=i+1)products[i]<=0;
  end else begin
   done<=0;
   case(state)
    IDLE:if(in_valid)begin
     vx[0]<=x0;vx[1]<=x1;vx[2]<=x2;vy[0]<=y0;vy[1]<=y1;vy[2]<=y2;vq[0]<=q0;vq[1]<=q1;vq[2]<=q2;
     ax1<=$signed(x1)-$signed(x0);ay1<=$signed(y1)-$signed(y0);ax2<=$signed(x2)-$signed(x0);ay2<=$signed(y2)-$signed(y0);
     cull<=cull_backface;color<=tri_color;state<=AREA_MUL;
    end
    AREA_MUL:begin area_p0<=ax1*ay2;area_p1<=ay1*ax2;state<=AREA_SUB;end
    AREA_SUB:begin area_raw<=area_p0-area_p1;state<=NORMALIZE;end
    NORMALIZE:begin
     if(area_raw==0 || (area_raw<0 && cull))state<=FINISH;
     else begin
      area<=area_raw<0?-area_raw:area_raw;
      if(area_raw<0)begin vx[1]<=vx[2];vx[2]<=vx[1];vy[1]<=vy[2];vy[2]<=vy[1];vq[1]<=vq[2];vq[2]<=vq[1];end
      bx0=vx[0];bx1=vx[0];by0=vy[0];by1=vy[0];
      for(i=1;i<3;i=i+1)begin if(vx[i]<bx0)bx0=vx[i];if(vx[i]>bx1)bx1=vx[i];if(vy[i]<by0)by0=vy[i];if(vy[i]>by1)by1=vy[i];end
      if(bx1<0||bx0>319||by1<0||by0>239)state<=FINISH;
      else begin
       min_x<=bx0<0?0:bx0;max_x<=bx1>319?319:bx1;min_y<=by0<0?0:by0;max_y<=by1>239?239:by1;state<=EDGES;
      end
     end
    end
    EDGES:begin
     for(i=0;i<3;i=i+1)begin
      a=i==0?1:i==1?2:0;b=i==0?2:i==1?0:1;
      edx[i]<=$signed(vx[b])-$signed(vx[a]);edy[i]<=$signed(vy[b])-$signed(vy[a]);
      ox[i]<=$signed({3'd0,min_x})-$signed(vx[a]);oy[i]<=$signed({4'd0,min_y})-$signed(vy[a]);
      top_left[i]<=vy[b]<vy[a] || (vy[b]==vy[a] && vx[b]>vx[a]);
     end
     cur_x<=min_x;cur_y<=min_y;state<=EDGE_MUL;
    end
    EDGE_MUL:begin for(i=0;i<3;i=i+1)begin ep0[i]<=edx[i]*oy[i];ep1[i]<=edy[i]*ox[i];end state<=EDGE_SUB;end
    EDGE_SUB:begin for(i=0;i<3;i=i+1)begin erow[i]<=ep0[i]-ep1[i];ecur[i]<=ep0[i]-ep1[i];end state<=Q_MUL;end
    Q_MUL:begin
     for(i=0;i<3;i=i+1)begin
      products[i]<=erow[i]*$signed({1'b0,vq[i]});
      products[3+i]<=(-$signed(edy[i]))*$signed({1'b0,vq[i]});
      products[6+i]<=edx[i]*$signed({1'b0,vq[i]});
     end
     state<=Q_SUM;
    end
    Q_SUM:begin for(i=0;i<3;i=i+1)sums[i]<=products[i*3]+products[i*3+1];state<=Q_TOTAL;end
    Q_TOTAL:begin for(i=0;i<3;i=i+1)numerator[i]<=($signed(sums[i])+$signed(products[i*3+2]))<<<16;state<=DIV_LOAD;end
    DIV_LOAD:begin
     for(i=0;i<3;i=i+1)begin div_sign[i]<=numerator[i][63];div_num[i]<=numerator[i][63]?-numerator[i]:numerator[i];div_rem[i]<=0;div_quot[i]<=0;end
     div_bit<=0;state<=DIVIDE;
    end
    DIVIDE:begin
     for(i=0;i<3;i=i+1)begin
      shifted_rem={div_rem[i],div_num[i][63]};div_num[i]<=div_num[i]<<1;
      if(shifted_rem>={2'd0,area})begin div_rem[i]<=shifted_rem-{2'd0,area};div_quot[i]<={div_quot[i][62:0],1'b1};end
      else begin div_rem[i]<=shifted_rem[24:0];div_quot[i]<={div_quot[i][62:0],1'b0};end
     end
     if(div_bit==63)state<=DIV_PACK;else div_bit<=div_bit+1'b1;
    end
    DIV_PACK:begin
     qrow<=div_sign[0]?-$signed(div_quot[0]):$signed(div_quot[0]);qcur<=div_sign[0]?-$signed(div_quot[0]):$signed(div_quot[0]);
     gradient_x<=div_sign[1]?-$signed(div_quot[1]):$signed(div_quot[1]);gradient_y<=div_sign[2]?-$signed(div_quot[2]):$signed(div_quot[2]);state<=SCAN;
    end
    SCAN:if(!inside_triangle || frag_ready)begin
     if(cur_x==max_x)begin
      if(cur_y==max_y)state<=FINISH;
      else begin
       cur_x<=min_x;cur_y<=cur_y+1'b1;qrow<=qrow+gradient_y;qcur<=qrow+gradient_y;
       for(i=0;i<3;i=i+1)begin erow[i]<=erow[i]+edx[i];ecur[i]<=erow[i]+edx[i];end
      end
     end else begin cur_x<=cur_x+1'b1;qcur<=qcur+gradient_x;for(i=0;i<3;i=i+1)ecur[i]<=ecur[i]-edy[i];end
    end
    FINISH:begin done<=1;state<=IDLE;end
    default:state<=IDLE;
   endcase
  end
 end
endmodule
