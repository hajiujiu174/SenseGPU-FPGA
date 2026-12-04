`timescale 1ns/1ps
module tb_usb_frame_preview;
 reg clk=0,pclk=0,rst=1,enable=1,rxd=1,de=0;always #5 clk=~clk;always #20 pclk=~pclk;
 reg [9:0] x=0,y=0;reg [11:0] rgb=0;wire txd,busy;
 usb_frame_preview #(.WIDTH(4),.HEIGHT(3),.CLKS_PER_BIT(8)) dut(
 .clk_sys(clk),.rst_sys(rst),.clk_pix(pclk),.rst_pix(rst),.enable(enable),.usb_rxd(rxd),.usb_txd(txd),.busy(busy),.pixel_de(de),.pixel_x(x),.pixel_y(y),.pixel_rgb(rgb));
 wire valid,error;wire [7:0] data;reg [7:0] bytes[0:127];integer count=0;
 uart_rx #(.CLKS_PER_BIT(8)) monitor(.clk_sys(clk),.rst(rst),.rxd(txd),.valid(valid),.data(data),.error(error));
 always @(posedge clk)begin if(error)$fatal(1,"USB framing");if(valid)begin bytes[count]=data;count=count+1;end end
 task request;integer i;reg [7:0] value;begin
  value="F";@(negedge clk);rxd=0;repeat(8)@(negedge clk);
  for(i=0;i<8;i=i+1)begin rxd=value[i];repeat(8)@(negedge clk);end
  rxd=1;repeat(10)@(negedge clk);
 end endtask
 task video;input integer variant;integer row,col,p;begin
  de=0;repeat(4)@(negedge pclk);
  for(row=0;row<6;row=row+1)begin
   for(col=0;col<8;col=col+1)begin
    @(negedge pclk);de=1;x=col;y=row;p=(row/2)*4+col/2;
    rgb=(row%2||col%2)?12'hfff:variant?12'h456:p<5?12'h123:p<7?12'habc:12'hf00;
   end
   @(negedge pclk);de=0;repeat(2)@(negedge pclk);
  end
 end endtask
 task crc_check;input integer first,size;integer i,j;reg [15:0] c;begin
  c=16'hffff;
  for(i=first;i<first+size-4;i=i+1)begin c=c^{bytes[i],8'd0};for(j=0;j<8;j=j+1)c=c[15]?(c<<1)^16'h1021:c<<1;end
  if(c!=={bytes[first+size-1],bytes[first+size-2]})$fatal(1,"snapshot CRC");
 end endtask
 initial begin
  repeat(5)@(negedge pclk);rst=0;request;video(0);request;video(1);
  wait(!busy);repeat(10)@(negedge clk);
  if(count!=32||{bytes[0],bytes[1],bytes[2],bytes[3]}!="SGPU"||bytes[6]!=4||bytes[8]!=3||bytes[10]!=1)$fatal(1,"header or duplicate busy request");
  if(bytes[16]!=5||bytes[18]!=8'h23||bytes[19]!=1||bytes[20]!=2||bytes[22]!=8'hbc||bytes[23]!=10||bytes[24]!=5||bytes[26]!=0||bytes[27]!=15)$fatal(1,"RLE pixels, alignment or immutable snapshot");
  crc_check(0,32);
  request;video(1);wait(!busy);repeat(10)@(negedge clk);
  if(count!=56||bytes[42]!=2||bytes[48]!=12||bytes[50]!=8'h56||bytes[51]!=4)$fatal(1,"second snapshot");
  crc_check(32,24);enable=0;request;video(0);repeat(100)@(negedge clk);
  if(count!=56||busy)$fatal(1,"disabled preview accepted request");
  $display("PASS tb_usb_frame_preview: true pixels, 2x sampling, immutable snapshot, busy request, RLE, CRC, repeat, disable");$finish;
 end
 initial begin #200000;$fatal(1,"USB preview timeout state=%d bytes=%d",dut.state,count);end
endmodule
