module collision_detect #(parameter integer RADIUS=614)(
 input wire signed [23:0] x,y,xmin,xmax,ymin,ymax,
 output wire hit
);
 wire signed [24:0] qx=x<xmin?xmin:x>xmax?xmax:x;
 wire signed [24:0] qy=y<ymin?ymin:y>ymax?ymax:y;
 wire signed [24:0] dx=$signed(x)-qx,dy=$signed(y)-qy;
 // Outside the radius slab the squared distance cannot intersect. This also
 // bounds both multipliers to eleven bits for the fixed P0 radius (<1024).
 localparam integer DIST_BITS=$clog2(RADIUS+1)+1;
 wire signed [DIST_BITS-1:0] small_x=dx[DIST_BITS-1:0],small_y=dy[DIST_BITS-1:0];
 wire [2*DIST_BITS-1:0] xx=small_x*small_x,yy=small_y*small_y;
 assign hit=(dx>=-RADIUS && dx<=RADIUS && dy>=-RADIUS && dy<=RADIUS) && ({1'b0,xx}+{1'b0,yy})<RADIUS*RADIUS;
endmodule
