module ble_protocol(
 input wire clk_sys,rst,ms_tick,link_error,
 input wire rx_valid,output wire rx_ready,input wire [7:0] rx_byte,
 output reg req_valid,input wire req_ready,output reg [7:0] req_type,req_seq,req_len,
 output reg [383:0] req_payload,output reg [31:0] error_count,
 input wire rsp_valid,output wire rsp_ready,input wire [7:0] rsp_type,rsp_seq,rsp_len,
 input wire [383:0] rsp_payload,output wire tx_valid,input wire tx_ready,output reg [7:0] tx_byte
);
 function [15:0] crc16;input [15:0] seed;input [7:0] b;reg [15:0] c;integer i;begin c=seed^{b,8'd0};for(i=0;i<8;i=i+1)c=c[15]?(c<<1)^16'h1021:c<<1;crc16=c;end endfunction
 reg [3:0] rx_state;reg [7:0] position,age,crc_low;reg [15:0] rx_crc;
 assign rx_ready=!req_valid;
 reg sending;reg [7:0] tx_pos,tx_len,tx_type,tx_seq;reg [383:0] payload;reg [15:0] tx_crc;
 assign rsp_ready=!sending;assign tx_valid=sending;
 always @* begin
  case(tx_pos)
   0:tx_byte=8'ha5;1:tx_byte=8'h5a;2:tx_byte=1;3:tx_byte=tx_type;4:tx_byte=tx_seq;5:tx_byte=tx_len;
   default:if(tx_pos<tx_len+6)tx_byte=payload[(tx_pos-6)*8+:8];else if(tx_pos==tx_len+6)tx_byte=tx_crc[7:0];else tx_byte=tx_crc[15:8];
  endcase
 end
 always @(posedge clk_sys)begin
  if(rst)begin rx_state<=0;position<=0;age<=0;crc_low<=0;rx_crc<=16'hffff;req_valid<=0;req_type<=0;req_seq<=0;req_len<=0;req_payload<=0;error_count<=0;sending<=0;tx_pos<=0;tx_len<=0;tx_type<=0;tx_seq<=0;payload<=0;tx_crc<=16'hffff;end
  else begin
   if(req_valid && req_ready)req_valid<=0;
   if(ms_tick && rx_state!=0)begin if(age==99)begin rx_state<=0;age<=0;error_count<=error_count+1'b1;end else age<=age+1'b1;end
   if(link_error)begin rx_state<=0;error_count<=error_count+1'b1;end
   else if(rx_valid && rx_ready)begin age<=0;case(rx_state)
    0:if(rx_byte==8'ha5)rx_state<=1;
    1:if(rx_byte==8'h5a)begin rx_state<=2;rx_crc<=16'hffff;req_payload<=0;end else if(rx_byte!=8'ha5)rx_state<=0;
    2:if(rx_byte==1)begin rx_crc<=crc16(rx_crc,rx_byte);rx_state<=3;end else begin rx_state<=0;error_count<=error_count+1'b1;end
    3:begin req_type<=rx_byte;rx_crc<=crc16(rx_crc,rx_byte);rx_state<=4;end
    4:begin req_seq<=rx_byte;rx_crc<=crc16(rx_crc,rx_byte);rx_state<=5;end
    5:if(rx_byte<=48)begin req_len<=rx_byte;rx_crc<=crc16(rx_crc,rx_byte);position<=0;rx_state<=rx_byte==0?7:6;end else begin rx_state<=0;error_count<=error_count+1'b1;end
    6:begin req_payload[position*8+:8]<=rx_byte;rx_crc<=crc16(rx_crc,rx_byte);position<=position+1'b1;if(position+1==req_len)rx_state<=7;end
    7:begin crc_low<=rx_byte;rx_state<=8;end
    8:begin rx_state<=0;if({rx_byte,crc_low}==rx_crc)req_valid<=1;else error_count<=error_count+1'b1;end
    default:rx_state<=0;
   endcase end
   if(rsp_valid && rsp_ready)begin sending<=1;tx_pos<=0;tx_len<=rsp_len;tx_type<=rsp_type;tx_seq<=rsp_seq;payload<=rsp_payload;tx_crc<=16'hffff;end
   if(tx_valid && tx_ready)begin
    if(tx_pos>=2 && tx_pos<tx_len+6)tx_crc<=crc16(tx_crc,tx_byte);
    if(tx_pos==tx_len+7)begin sending<=0;tx_pos<=0;end else tx_pos<=tx_pos+1'b1;
   end
  end
 end
endmodule
