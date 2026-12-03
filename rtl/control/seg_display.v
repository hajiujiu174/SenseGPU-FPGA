module seg_display #(parameter integer SCAN_DIV=12500)(
 input wire clk_sys,rst,input wire [31:0] digits,input wire [7:0] decimal_points,
 output reg [7:0] an,output reg [6:0] seg,output reg dp
);
 reg [31:0] counter;reg [2:0] index;reg [3:0] nibble;
 reg [7:0] next_an;reg [6:0] next_seg;reg next_dp;
 always @(posedge clk_sys)if(rst)begin an<=8'hff;seg<=7'h7f;dp<=1;end else begin an<=next_an;seg<=next_seg;dp<=next_dp;end
 always @(posedge clk_sys)if(rst)begin counter<=0;index<=0;end else if(counter==SCAN_DIV-1)begin counter<=0;index<=index+1'b1;end else counter<=counter+1'b1;
 always @* begin
  next_an=~(8'b1<<index);next_dp=~decimal_points[index];nibble=(digits>>(index*4));
  case(nibble)
   0:next_seg=7'b1000000;1:next_seg=7'b1111001;2:next_seg=7'b0100100;3:next_seg=7'b0110000;
   4:next_seg=7'b0011001;5:next_seg=7'b0010010;6:next_seg=7'b0000010;7:next_seg=7'b1111000;
   8:next_seg=7'b0000000;9:next_seg=7'b0010000;10:next_seg=7'b0001000;11:next_seg=7'b0000011;
   12:next_seg=7'b1000110;13:next_seg=7'b0100001;14:next_seg=7'b0111111;default:next_seg=7'b1111111;
  endcase
 end
endmodule
