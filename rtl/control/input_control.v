`timescale 1ns/1ps
module input_control #(parameter integer CLK_HZ=100000000, DEBOUNCE=1000000)(
 input wire clk_sys,rst,input wire [4:0] buttons,input wire [15:0] switches,
 output reg [4:0] press,output reg center_short,center_long,output wire [15:0] sw
);
 (* ASYNC_REG="TRUE" *) reg [4:0] b1,b2;
 (* ASYNC_REG="TRUE" *) reg [15:0] s1,s2;
 reg [4:0] stable;reg [31:0] count[0:4];reg [31:0] held;reg long_sent;integer i;
 assign sw=s2;
 always @(posedge clk_sys) begin
  if(rst) begin b1<=0;b2<=0;s1<=0;s2<=0;stable<=0;press<=0;center_short<=0;center_long<=0;held<=0;long_sent<=0;for(i=0;i<5;i=i+1)count[i]<=0;end
  else begin
   b1<=buttons;b2<=b1;s1<=switches;s2<=s1;press<=0;center_short<=0;center_long<=0;
   for(i=0;i<5;i=i+1)begin
    if(b2[i]==stable[i])count[i]<=0;
    else if(count[i]==DEBOUNCE-1)begin
     count[i]<=0;stable[i]<=b2[i];if(b2[i])press[i]<=1;
     if(i==0 && !b2[i])begin if(!long_sent)center_short<=1;held<=0;long_sent<=0;end
    end else count[i]<=count[i]+1'b1;
   end
   if(stable[0] && !long_sent)begin
    if(held==CLK_HZ-1)begin center_long<=1;long_sent<=1;end else held<=held+1'b1;
   end
  end
 end
endmodule
