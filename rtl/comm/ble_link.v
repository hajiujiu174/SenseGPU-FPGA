// RN4871 transparent UART byte channel. Module setup is separately probed on hardware.
module ble_link #(parameter integer CLKS_PER_BIT=868)(
 input wire clk_sys,rst,rxd,input wire tx_allowed,
 output wire txd,output wire rx_valid,input wire rx_ready,output wire [7:0] rx_byte,
 output wire rx_pause,
 input wire tx_valid,output wire tx_ready,input wire [7:0] tx_byte,
 output reg link_error,output reg [31:0] overflow_count
);
 wire received,rx_error;wire [7:0] received_byte;wire tx_busy;
 reg tx_start;reg [7:0] tx_data;
 uart_rx #(.CLKS_PER_BIT(CLKS_PER_BIT)) receiver(.clk_sys(clk_sys),.rst(rst),.rxd(rxd),.valid(received),.data(received_byte),.error(rx_error));
 uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) sender(.clk(clk_sys),.rst(rst),.tx_start(tx_start),.tx_data(tx_data),.tx_busy(tx_busy),.txd(txd));
 reg [7:0] fifo[0:127];reg [6:0] head,tail;reg [7:0] count;
 wire pop=rx_valid && rx_ready;
 wire push=received && (count<128 || pop);
 assign rx_valid=count!=0;assign rx_byte=fifo[head];assign tx_ready=!tx_busy && !tx_start && tx_allowed;
 // Leave room for a full maximum-size packet plus in-flight UART bytes.
 assign rx_pause=count>=64;
 always @(posedge clk_sys)begin
  if(rst)begin head<=0;tail<=0;count<=0;tx_start<=0;tx_data<=0;link_error<=0;overflow_count<=0;end
  else begin
   tx_start<=0;link_error<=rx_error;
   if(tx_valid && tx_ready)begin tx_start<=1;tx_data<=tx_byte;end
   if(push)begin fifo[tail]<=received_byte;tail<=tail+1'b1;end
   if(pop)head<=head+1'b1;
   case({push,pop})2'b10:count<=count+1'b1;2'b01:count<=count-1'b1;default:begin end endcase
   if(received && !push)begin link_error<=1;overflow_count<=overflow_count+1'b1;end
  end
 end
endmodule
