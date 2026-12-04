`timescale 1ns/1ps
// A read-only tap of the final VGA stream. One immutable downsampled snapshot
// crosses through dual-clock RAM; rendering, HUD and page swapping run normally.
// USB request: ASCII F. Response: SGPU, version=1, codec=1, width/height u16,
// frame_seq u32, reserved u16 (all LE), then (length u16, RGB444 u16) RLE pairs.
// A zero length terminates the frame; its color word is CRC16/CCITT-FALSE over
// the 16-byte header and every nonzero run. One outstanding request is allowed.
module usb_frame_preview #(
 parameter integer WIDTH=320, HEIGHT=240, CLKS_PER_BIT=100
)(
 input wire clk_sys,rst_sys,clk_pix,rst_pix,enable,
 input wire usb_rxd,output wire usb_txd,output wire busy,
 input wire pixel_de,input wire [9:0] pixel_x,pixel_y,
 input wire [11:0] pixel_rgb
);
 localparam integer PIXELS=WIDTH*HEIGHT;
 reg [16:0] index,read_addr;reg read_enable;
 // Four-bit planes use the deep BRAM configuration; preserve every VGA bit.
 wire [3:0] snapshot_r,snapshot_g,snapshot_b;
 reg request_toggle,done_toggle;
 (* ASYNC_REG="TRUE" *) reg [1:0] request_sync,done_sync;
 reg request_seen,done_seen,armed,capturing;
 reg [16:0] capture_addr;
 wire selected_pixel=pixel_de && !pixel_x[0] && !pixel_y[0];
 wire first_pixel=armed && pixel_x==0 && pixel_y==0;
 wire [16:0] capture_write_addr=first_pixel?17'd0:capture_addr;
 // Exactly one write address/enable is required for dual-clock BRAM inference.
 wire snapshot_write=!rst_pix && selected_pixel && (capturing || first_pixel);
 banked_pixel_ram #(.WORDS(PIXELS)) snapshot_red(.wr_clk(clk_pix),.wr_enable(snapshot_write),.wr_addr(capture_write_addr),.wr_data(pixel_rgb[11:8]),.rd_clk(clk_sys),.rd_enable(read_enable),.rd_addr(read_addr),.rd_data(snapshot_r));
 banked_pixel_ram #(.WORDS(PIXELS)) snapshot_green(.wr_clk(clk_pix),.wr_enable(snapshot_write),.wr_addr(capture_write_addr),.wr_data(pixel_rgb[7:4]),.rd_clk(clk_sys),.rd_enable(read_enable),.rd_addr(read_addr),.rd_data(snapshot_g));
 banked_pixel_ram #(.WORDS(PIXELS)) snapshot_blue(.wr_clk(clk_pix),.wr_enable(snapshot_write),.wr_addr(capture_write_addr),.wr_data(pixel_rgb[3:0]),.rd_clk(clk_sys),.rd_enable(read_enable),.rd_addr(read_addr),.rd_data(snapshot_b));
 always @(posedge clk_pix)begin
  if(rst_pix)begin request_sync<=0;request_seen<=0;done_toggle<=0;armed<=0;capturing<=0;capture_addr<=0;end
  else begin
   request_sync<={request_sync[0],request_toggle};
   if(!armed && !capturing && request_sync[1]!=request_seen)begin
    request_seen<=request_sync[1];armed<=1;
   end
   if(pixel_de && !pixel_x[0] && !pixel_y[0])begin
    if(armed && pixel_x==0 && pixel_y==0)begin
     armed<=0;
     if(PIXELS==1)begin done_toggle<=!done_toggle;capturing<=0;end
     else begin capturing<=1;capture_addr<=1;end
    end else if(capturing)begin
     if(capture_addr==PIXELS-1)begin capturing<=0;done_toggle<=!done_toggle;end
     else capture_addr<=capture_addr+1'b1;
    end
   end
  end
 end

 wire rx_valid,rx_error;wire [7:0] rx_data;
 uart_rx #(.CLKS_PER_BIT(CLKS_PER_BIT)) request_receiver(
  .clk_sys(clk_sys),.rst(rst_sys),.rxd(usb_rxd),.valid(rx_valid),.data(rx_data),.error(rx_error));
 reg tx_start;reg [7:0] tx_data;wire tx_busy;
 uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) transmitter(
  .clk(clk_sys),.rst(rst_sys),.tx_start(tx_start),.tx_data(tx_data),.tx_busy(tx_busy),.txd(usb_txd));
 wire tx_ready=!tx_busy && !tx_start;
 localparam IDLE=0,WAIT_CAPTURE=1,HEADER=2,FETCH=3,READ_WAIT=4,COMPARE=5,
            FLUSH=6,RECORD=7,TRAILER=8,DRAIN=9;
 reg [3:0] state,header_pos;reg [1:0] byte_pos;
 reg [31:0] frame_seq;
 wire [11:0] read_pixel;
 reg [11:0] run_color,pending_color;
 reg [15:0] run_length,crc;
 reg have_run,pending_last,final_record;
 assign busy=state!=IDLE;
 assign read_pixel={snapshot_r,snapshot_g,snapshot_b};
 function [15:0] crc16;
  input [15:0] seed;input [7:0] value;reg [15:0] c;integer b;
  begin c=seed^{value,8'd0};for(b=0;b<8;b=b+1)c=c[15]?(c<<1)^16'h1021:c<<1;crc16=c;end
 endfunction
 function [7:0] header_byte;
  input [3:0] position;
  begin case(position)
   0:header_byte="S";1:header_byte="G";2:header_byte="P";3:header_byte="U";
   4:header_byte=1;5:header_byte=1;
   6:header_byte=WIDTH%256;7:header_byte=WIDTH/256;
   8:header_byte=HEIGHT%256;9:header_byte=HEIGHT/256;
   10:header_byte=frame_seq[7:0];11:header_byte=frame_seq[15:8];
   12:header_byte=frame_seq[23:16];13:header_byte=frame_seq[31:24];
   default:header_byte=0;
  endcase end
 endfunction
 reg [7:0] record_byte;
 always @*case(byte_pos)
  0:record_byte=run_length[7:0];1:record_byte=run_length[15:8];
  2:record_byte=run_color[7:0];default:record_byte={4'd0,run_color[11:8]};
 endcase
 always @(posedge clk_sys)begin
  if(rst_sys)begin
   state<=IDLE;request_toggle<=0;done_sync<=0;done_seen<=0;
   tx_start<=0;tx_data<=0;header_pos<=0;byte_pos<=0;frame_seq<=0;
   index<=0;read_addr<=0;read_enable<=0;run_color<=0;pending_color<=0;
   run_length<=0;crc<=16'hffff;have_run<=0;pending_last<=0;final_record<=0;
  end else begin
   done_sync<={done_sync[0],done_toggle};tx_start<=0;read_enable<=0;
   case(state)
    IDLE:if(enable && rx_valid && rx_data=="F")begin
     request_toggle<=!request_toggle;state<=WAIT_CAPTURE;
    end
    WAIT_CAPTURE:if(done_sync[1]!=done_seen)begin
     done_seen<=done_sync[1];frame_seq<=frame_seq+1'b1;header_pos<=0;
     crc<=16'hffff;have_run<=0;index<=0;state<=HEADER;
    end
    HEADER:if(tx_ready)begin
     tx_start<=1;tx_data<=header_byte(header_pos);crc<=crc16(crc,header_byte(header_pos));
     if(header_pos==15)state<=FETCH;else header_pos<=header_pos+1'b1;
    end
    FETCH:begin read_addr<=index;read_enable<=1;state<=READ_WAIT;end
    READ_WAIT:state<=COMPARE;
    COMPARE:begin
     if(!have_run)begin
      run_color<=read_pixel;run_length<=1;have_run<=1;
      if(index==PIXELS-1)state<=FLUSH;else begin index<=index+1'b1;state<=FETCH;end
     end else if(read_pixel==run_color && run_length!=16'hffff)begin
      run_length<=run_length+1'b1;
      if(index==PIXELS-1)state<=FLUSH;else begin index<=index+1'b1;state<=FETCH;end
     end else begin
      pending_color<=read_pixel;pending_last<=index==PIXELS-1;
      final_record<=0;byte_pos<=0;state<=RECORD;
     end
    end
    FLUSH:begin final_record<=1;byte_pos<=0;state<=RECORD;end
    RECORD:if(tx_ready)begin
     tx_start<=1;tx_data<=record_byte;crc<=crc16(crc,record_byte);
     if(byte_pos==3)begin
      byte_pos<=0;
      if(final_record)state<=TRAILER;
      else begin
       run_color<=pending_color;run_length<=1;
       if(pending_last)state<=FLUSH;else begin index<=index+1'b1;state<=FETCH;end
      end
     end else byte_pos<=byte_pos+1'b1;
    end
    TRAILER:if(tx_ready)begin
     tx_start<=1;tx_data<=byte_pos==2?crc[7:0]:byte_pos==3?crc[15:8]:8'd0;
     if(byte_pos==3)state<=DRAIN;else byte_pos<=byte_pos+1'b1;
    end
    DRAIN:if(tx_ready)state<=IDLE;
    default:state<=IDLE;
   endcase
  end
 end
endmodule
