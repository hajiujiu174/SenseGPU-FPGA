module uart_rx #(parameter integer CLKS_PER_BIT=868)(
 input wire clk_sys,rst,rxd,output reg valid,output reg [7:0] data,output reg error
);
 (* ASYNC_REG="TRUE" *) reg [1:0] sync;
 reg [1:0] state;reg [15:0] count;reg [2:0] bitno;reg [7:0] shift;
 always @(posedge clk_sys)begin
  if(rst)begin sync<=3;state<=0;count<=0;bitno<=0;shift<=0;data<=0;valid<=0;error<=0;end
  else begin sync<={sync[0],rxd};valid<=0;error<=0;case(state)
   0:if(!sync[1])begin count<=0;state<=1;end
   1:if(count==(CLKS_PER_BIT/2)-1)begin count<=0;if(!sync[1])begin state<=2;bitno<=0;end else state<=0;end else count<=count+1'b1;
   2:if(count==CLKS_PER_BIT-1)begin count<=0;shift[bitno]<=sync[1];if(bitno==7)state<=3;else bitno<=bitno+1'b1;end else count<=count+1'b1;
   3:if(count==CLKS_PER_BIT-1)begin count<=0;state<=0;if(sync[1])begin data<=shift;valid<=1;end else error<=1;end else count<=count+1'b1;
  endcase end
 end
endmodule
