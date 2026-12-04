// Invisible outer enclosure in the board's own Q12 coordinates. With radius
// 614, the ball center stays within +/-15770 and the entire ball within +/-4.
module arena_bounds #(parameter signed [23:0] HALF_SIZE=24'sd16384,RADIUS=24'sd614)(
 input wire signed [23:0] x,y,output wire signed [23:0] contained_x,contained_y,
 output wire hit_x,hit_y
);
 localparam signed [23:0] LIMIT=HALF_SIZE-RADIUS;
 assign hit_x=x>LIMIT || x< -LIMIT;assign hit_y=y>LIMIT || y< -LIMIT;
 assign contained_x=x>LIMIT?LIMIT:x< -LIMIT?-LIMIT:x;
 assign contained_y=y>LIMIT?LIMIT:y< -LIMIT?-LIMIT:y;
endmodule
