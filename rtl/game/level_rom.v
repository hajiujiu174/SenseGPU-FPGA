// Shared physical and rendered wall geometry, Q12 units. One fixed level.
module level_rom(input wire [3:0] index,
 output reg signed [23:0] xmin,xmax,ymin,ymax);
 always @* begin
  xmin=0;xmax=0;ymin=0;ymax=0;
  case(index)
   0:begin xmin=-17408;xmax=-16384;ymin=-17408;ymax=17408;end
   1:begin xmin=16384;xmax=17408;ymin=-17408;ymax=17408;end
   2:begin xmin=-16384;xmax=16384;ymin=-17408;ymax=-16384;end
   3:begin xmin=-16384;xmax=16384;ymin=16384;ymax=17408;end
   4:begin xmin=-8192;xmax=-7168;ymin=-16384;ymax=8192;end
   5:begin xmin=0;xmax=1024;ymin=-8192;ymax=16384;end
   6:begin xmin=8192;xmax=9216;ymin=-16384;ymax=8192;end
   default:begin end
  endcase
 end
endmodule
