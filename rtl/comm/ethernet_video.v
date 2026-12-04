`timescale 1ns/1ps
// Local direct-link viewer. 100 Mb/s RMII, ARP, IPv4 UDP request/reply.
// A VIEW keepalive to 169.254.42.42:47000 leases the video stream for 2 seconds.
// Each UDP payload: SGE1, width:u16be, height:u16be, frame:u32be, row:u16be,
// followed by width RGB444 words (u16be). Only complete frames are displayed.
module ethernet_video #(
 parameter [47:0] MAC=48'h025347505501,
 parameter [31:0] IP=32'ha9fe2a2a,
 parameter integer WIDTH=320, HEIGHT=240,
 parameter integer RESET_CYCLES=5000000, LEASE_CYCLES=100000000
)(
 input wire clk_eth,rst_eth,output wire phy_reset_n,
 input wire rmii_crs_dv,rmii_rxerr,input wire [1:0] rmii_rxd,
 output reg rmii_tx_en,output reg [1:0] rmii_txd,
 input wire clk_pix,rst_pix,pixel_de,input wire [9:0] pixel_x,pixel_y,
 input wire [11:0] pixel_rgb,output wire peer_active,
 output reg [31:0] dropped_lines,sent_lines
);
 (* IOB="TRUE" *) reg rx_dv_q,rx_error_q;
 (* IOB="TRUE" *) reg [1:0] rx_data_q;
 always @(posedge clk_eth)begin rx_dv_q<=rmii_crs_dv;rx_error_q<=rmii_rxerr;rx_data_q<=rmii_rxd;end
 reg tx_enable;reg [1:0] tx_dibit;
 // Launch data half a cycle before the PHY samples REFCLK rising edge.
 always @(negedge clk_eth)begin rmii_tx_en<=tx_enable;rmii_txd<=tx_dibit;end
 localparam UDP_LEN=8+14+2*WIDTH,IP_LEN=20+UDP_LEN,PACKET_LEN=14+IP_LEN;
 reg [22:0] reset_count;
 assign phy_reset_n=reset_count==RESET_CYCLES;
 always @(posedge clk_eth)if(rst_eth)reset_count<=0;else if(!phy_reset_n)reset_count<=reset_count+1'b1;
 reg [26:0] lease;
 reg [47:0] peer_mac,arp_mac;
 reg [31:0] peer_ip,arp_ip;
 reg [15:0] peer_port;
 reg arp_pending,arp_consume;
 assign peer_active=lease!=0;

 function [31:0] crc_byte;
  input [31:0] c;input [7:0] b;reg [31:0] v;integer i;
  begin v=c^{24'd0,b};for(i=0;i<8;i=i+1)v=v[0]?(v>>1)^32'hedb88320:v>>1;crc_byte=v;end
 endfunction
 // Decode SFD at dibit granularity. CRS_DV can precede valid preamble data.
 reg [7:0] rx_mem[0:63];
 reg [31:0] rx_crc;
 reg [10:0] rx_length;
 reg [7:0] rx_shift;
 reg [1:0] rx_phase,rx_idle;
 reg [5:0] preamble_dibits;
 reg rx_frame,rx_bad;
 wire [7:0] received_byte={rx_data_q,rx_shift[7:2]};
 wire own_mac={rx_mem[0],rx_mem[1],rx_mem[2],rx_mem[3],rx_mem[4],rx_mem[5]}==MAC;
 wire [47:0] source_mac={rx_mem[6],rx_mem[7],rx_mem[8],rx_mem[9],rx_mem[10],rx_mem[11]};
 wire [31:0] source_ip={rx_mem[26],rx_mem[27],rx_mem[28],rx_mem[29]};
 always @(posedge clk_eth)begin
  if(rst_eth||!phy_reset_n)begin
   rx_crc<=32'hffffffff;rx_length<=0;rx_shift<=0;rx_phase<=0;rx_idle<=0;
   preamble_dibits<=0;rx_frame<=0;rx_bad<=0;lease<=0;
   peer_mac<=0;peer_ip<=0;peer_port<=0;arp_pending<=0;arp_mac<=0;arp_ip<=0;
  end else begin
   if(lease!=0)lease<=lease-1'b1;
   if(arp_consume)arp_pending<=0;
   if(!rx_frame)begin
    if(rx_dv_q)begin
     if(rx_data_q==2'b01)begin if(preamble_dibits!=63)preamble_dibits<=preamble_dibits+1'b1;end
     else begin
      if(rx_data_q==2'b11 && preamble_dibits>=8)begin
       rx_frame<=1;rx_phase<=0;rx_length<=0;rx_crc<=32'hffffffff;rx_bad<=rx_error_q;rx_idle<=0;
      end
      preamble_dibits<=0;
     end
    end else preamble_dibits<=0;
   end else begin
    if(rx_error_q)rx_bad<=1;
    if(rx_dv_q)rx_idle<=0;else if(rx_idle!=3)rx_idle<=rx_idle+1'b1;
    if(!rx_dv_q && rx_idle==1)begin
     rx_frame<=0;rx_idle<=0;preamble_dibits<=0;
     if(!rx_bad && rx_length>=64 && rx_crc==32'hdebb20e3)begin
      // ARP request: Ethernet/IPv4, six-byte hardware/four-byte protocol addresses.
      if({rx_mem[12],rx_mem[13]}==16'h0806 &&
         {rx_mem[14],rx_mem[15],rx_mem[16],rx_mem[17],rx_mem[18],rx_mem[19],rx_mem[20],rx_mem[21]}==64'h0001080006040001 &&
         {rx_mem[38],rx_mem[39],rx_mem[40],rx_mem[41]}==IP && !arp_pending)begin
       arp_mac<=source_mac;arp_ip<={rx_mem[28],rx_mem[29],rx_mem[30],rx_mem[31]};arp_pending<=1;
      end
      // Small unfragmented IPv4 UDP VIEW request; Ethernet CRC protects received bytes.
      if(own_mac && {rx_mem[12],rx_mem[13]}==16'h0800 && rx_mem[14]==8'h45 &&
         rx_mem[23]==17 && {rx_mem[16],rx_mem[17]}==32 &&
         {rx_mem[20][5:0],rx_mem[21]}==0 &&
         {rx_mem[30],rx_mem[31],rx_mem[32],rx_mem[33]}==IP &&
         {rx_mem[36],rx_mem[37],rx_mem[38],rx_mem[39]}==32'hb798000c &&
         {rx_mem[42],rx_mem[43],rx_mem[44],rx_mem[45]}==32'h56494557)begin
       peer_mac<=source_mac;peer_ip<=source_ip;peer_port<={rx_mem[34],rx_mem[35]};lease<=LEASE_CYCLES;
      end
     end
    end else begin
     rx_shift<=received_byte;rx_phase<=rx_phase+1'b1;
     if(rx_phase==3)begin
      rx_crc<=crc_byte(rx_crc,received_byte);
      if(rx_length<64)rx_mem[rx_length[5:0]]<=received_byte;
      if(rx_length!=2047)rx_length<=rx_length+1'b1;else rx_bad<=1;
     end
    end
   end
  end
 end

 // Two independent line banks. Published metadata remains stable until TX acknowledgment.
 (* ram_style="block" *) reg [11:0] lines[0:1023];
 reg [1:0] ready_toggle,ack_toggle;
 (* ASYNC_REG="TRUE" *) reg [1:0] ack_meta,ack_sync,ready_meta,ready_sync;
 (* ASYNC_REG="TRUE" *) reg [1:0] active_sync;
 reg [31:0] line_frame[0:1];
 reg [15:0] line_row[0:1];
 reg [31:0] capture_frame;
 reg capture_line,capture_bank;
 wire [8:0] sample_x=pixel_x[9:1];
 wire bank=pixel_y[1];
 wire first_sample=pixel_de && pixel_y<2*HEIGHT && !pixel_y[0] && pixel_x==0;
 wire bank_free=ready_toggle[bank]==ack_sync[bank];
 wire write_sample=pixel_de && !pixel_y[0] && !pixel_x[0] && pixel_x<2*WIDTH && pixel_y<2*HEIGHT &&
    ((first_sample && active_sync[1] && bank_free) || (!first_sample && capture_line));
 wire write_bank=first_sample?bank:capture_bank;
 always @(posedge clk_pix)if(!rst_pix && write_sample)lines[{write_bank,sample_x}]<=pixel_rgb;
 always @(posedge clk_pix)begin
  if(rst_pix)begin
   ready_toggle<=0;ack_meta<=0;ack_sync<=0;active_sync<=0;capture_frame<=0;
   capture_line<=0;capture_bank<=0;line_frame[0]<=0;line_frame[1]<=0;line_row[0]<=0;line_row[1]<=0;dropped_lines<=0;
  end else begin
   ack_meta<=ack_toggle;ack_sync<=ack_meta;active_sync<={active_sync[0],peer_active};
   if(pixel_de && pixel_x==0 && pixel_y==0)capture_frame<=capture_frame+1'b1;
   if(first_sample)begin
    capture_line<=active_sync[1] && bank_free;capture_bank<=bank;
    if(active_sync[1] && !bank_free)dropped_lines<=dropped_lines+1'b1;
   end
   if(write_sample && sample_x==WIDTH-1)begin
    line_frame[write_bank]<=capture_frame;
    line_row[write_bank]<={7'd0,pixel_y[9:1]};
    ready_toggle[write_bank]<=!ready_toggle[write_bank];capture_line<=0;
   end
  end
 end

 function [15:0] ip_checksum;
  input [31:0] target;reg [19:0] sum;reg [16:0] folded;
  begin
   sum=20'h4500+IP_LEN+20'h4011+IP[31:16]+IP[15:0]+target[31:16]+target[15:0];
   folded={1'b0,sum[15:0]}+sum[19:16];folded={1'b0,folded[15:0]}+folded[16];ip_checksum=~folded[15:0];
  end
 endfunction
 reg tx_bank,tx_arp;
 reg [47:0] tx_mac;
 reg [31:0] tx_ip,tx_frame;
 reg [15:0] tx_port,tx_row,tx_checksum;
 reg [2:0] tx_state;
 reg [1:0] tx_phase;
 reg [10:0] byte_index;
 reg [7:0] tx_byte;
 reg [31:0] tx_crc,fcs;
 reg [5:0] gap_count;
 wire [10:0] next_index=byte_index+1'b1;
 wire [10:0] next_offset=next_index-56;
 wire [8:0] read_x=byte_index<55?9'd0:next_offset[9:1];
 reg [11:0] read_word;
 always @(posedge clk_eth)read_word<=lines[{tx_bank,read_x}];
 function [7:0] packet_byte;
  input [10:0] n;reg [10:0] o;reg [15:0] color;
  begin
   packet_byte=0;o=n-56;color={4'd0,read_word};
   if(n<6)packet_byte=tx_mac>>(8*(5-n));
   else if(n<12)packet_byte=MAC>>(8*(11-n));
   else if(tx_arp)begin
    case(n)
     12:packet_byte=8'h08;13:packet_byte=8'h06;
     15:packet_byte=1;16:packet_byte=8'h08;18:packet_byte=6;19:packet_byte=4;21:packet_byte=2;
     22,23,24,25,26,27:packet_byte=MAC>>(8*(27-n));
     28,29,30,31:packet_byte=IP>>(8*(31-n));
     32,33,34,35,36,37:packet_byte=tx_mac>>(8*(37-n));
     38,39,40,41:packet_byte=tx_ip>>(8*(41-n));
    endcase
   end else begin
    case(n)
     12:packet_byte=8'h08;13:packet_byte=0;14:packet_byte=8'h45;
     16:packet_byte=IP_LEN>>8;17:packet_byte=IP_LEN;
     22:packet_byte=64;23:packet_byte=17;24:packet_byte=tx_checksum[15:8];25:packet_byte=tx_checksum[7:0];
     26,27,28,29:packet_byte=IP>>(8*(29-n));30,31,32,33:packet_byte=tx_ip>>(8*(33-n));
     34:packet_byte=8'hb7;35:packet_byte=8'h98;36:packet_byte=tx_port[15:8];37:packet_byte=tx_port[7:0];
     38:packet_byte=UDP_LEN>>8;39:packet_byte=UDP_LEN;
     42:packet_byte="S";43:packet_byte="G";44:packet_byte="E";45:packet_byte="1";
     46:packet_byte=WIDTH>>8;47:packet_byte=WIDTH;48:packet_byte=HEIGHT>>8;49:packet_byte=HEIGHT;
     50,51,52,53:packet_byte=tx_frame>>(8*(53-n));54:packet_byte=tx_row[15:8];55:packet_byte=tx_row[7:0];
     default:if(n>=56)packet_byte=o[0]?color[7:0]:color[15:8];
    endcase
   end
  end
 endfunction
 localparam IDLE=0,PREAMBLE=1,BODY=2,FCS=3,GAP=4;
 always @(posedge clk_eth)begin
  if(rst_eth||!phy_reset_n)begin
   tx_enable<=0;tx_dibit<=0;ready_meta<=0;ready_sync<=0;ack_toggle<=0;
   tx_bank<=0;tx_arp<=0;tx_mac<=0;tx_ip<=0;tx_port<=0;tx_frame<=0;tx_row<=0;tx_checksum<=0;
   tx_state<=IDLE;tx_phase<=0;byte_index<=0;tx_byte<=0;tx_crc<=32'hffffffff;fcs<=0;gap_count<=0;arp_consume<=0;sent_lines<=0;
  end else begin
   ready_meta<=ready_toggle;ready_sync<=ready_meta;arp_consume<=0;
   case(tx_state)
    IDLE:begin
     tx_enable<=0;tx_dibit<=0;
     if(arp_pending || ready_sync!=ack_toggle)begin
      tx_arp<=arp_pending;
      if(arp_pending)begin tx_mac<=arp_mac;tx_ip<=arp_ip;arp_consume<=1;end
      else begin
       tx_bank<=(ready_sync[0]!=ack_toggle[0])?0:1;tx_mac<=peer_mac;tx_ip<=peer_ip;tx_port<=peer_port;tx_checksum<=ip_checksum(peer_ip);
       tx_frame<=line_frame[(ready_sync[0]!=ack_toggle[0])?0:1];tx_row<=line_row[(ready_sync[0]!=ack_toggle[0])?0:1];
      end
      tx_state<=PREAMBLE;byte_index<=0;tx_phase<=0;tx_byte<=8'h55;tx_crc<=32'hffffffff;
     end
    end
    PREAMBLE:begin
     tx_enable<=1;tx_dibit<=tx_byte[1:0];tx_byte<={2'b00,tx_byte[7:2]};tx_phase<=tx_phase+1'b1;
     if(tx_phase==3)begin
      if(byte_index==7)begin byte_index<=0;tx_byte<=packet_byte(0);tx_state<=BODY;end
      else begin byte_index<=next_index;tx_byte<=byte_index==6?8'hd5:8'h55;end
     end
    end
    BODY:begin
     tx_enable<=1;tx_dibit<=tx_byte[1:0];tx_byte<={2'b00,tx_byte[7:2]};tx_phase<=tx_phase+1'b1;
     // Reconstruct the current byte independently because tx_byte shifts during serialization.
     if(tx_phase==0)tx_crc<=crc_byte(tx_crc,packet_byte(byte_index));
     if(tx_phase==3)begin
      if(byte_index==(tx_arp?59:PACKET_LEN-1))begin
       fcs<=~tx_crc;tx_byte<=~tx_crc[7:0];tx_state<=FCS;byte_index<=0;
      end else begin byte_index<=next_index;tx_byte<=packet_byte(next_index);end
     end
    end
    FCS:begin
     tx_enable<=1;tx_dibit<=tx_byte[1:0];tx_byte<={2'b00,tx_byte[7:2]};tx_phase<=tx_phase+1'b1;
     if(tx_phase==3)begin
      if(byte_index==3)begin
       tx_state<=GAP;gap_count<=0;
       if(!tx_arp)begin ack_toggle[tx_bank]<=ready_sync[tx_bank];sent_lines<=sent_lines+1'b1;end
      end else begin byte_index<=next_index;fcs<=fcs>>8;tx_byte<=fcs[15:8];end
     end
    end
    GAP:begin tx_enable<=0;tx_dibit<=0;if(gap_count==47)tx_state<=IDLE;else gap_count<=gap_count+1'b1;end
    default:tx_state<=IDLE;
   endcase
  end
 end
endmodule
