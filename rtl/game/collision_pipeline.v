// Three registered stages: closest-point distance, bounded square, compare.
module collision_pipeline(
 input wire clk_sys,rst,input wire signed [23:0] x,y,xmin,xmax,ymin,ymax,
 output reg hit
);
 wire signed [24:0] qx=x<xmin?xmin:x>xmax?xmax:x,qy=y<ymin?ymin:y>ymax?ymax:y;
 reg signed [24:0] dx,dy;reg [21:0] xx,yy;reg bounded;
 wire signed [10:0] sx=dx[10:0],sy=dy[10:0];
 always @(posedge clk_sys)begin
  if(rst)begin dx<=0;dy<=0;xx<=0;yy<=0;bounded<=0;hit<=0;end
  else begin
   dx<=$signed(x)-qx;dy<=$signed(y)-qy;
   bounded<=dx>=-614 && dx<=614 && dy>=-614 && dy<=614;
   xx<=sx*sx;yy<=sy*sy;
   hit<=bounded && ({1'b0,xx}+{1'b0,yy})<23'd376996;
  end
 end
endmodule
