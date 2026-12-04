`timescale 1ns/1ps
module tb_ethernet_video #(parameter W=4,H=3,ROW_BLANK=1000,LEASE=100000,TIMEOUT=5000000,TEST_NAME="tb_ethernet_video");
 reg clk=0,pclk=0,rst=1,dv=0,err=0,de=0;always #10 clk=~clk;always #20 pclk=~pclk;
 reg [1:0] rxd=0;reg [9:0] x=0,y=0;reg [11:0] rgb=0;
 wire txen,phy,active;wire [1:0] txd;wire [31:0] dropped,sent;
 ethernet_video #(.WIDTH(W),.HEIGHT(H),.RESET_CYCLES(8),.LEASE_CYCLES(LEASE)) dut(
  .clk_eth(clk),.rst_eth(rst),.phy_reset_n(phy),.rmii_crs_dv(dv),.rmii_rxerr(err),.rmii_rxd(rxd),.rmii_tx_en(txen),.rmii_txd(txd),
  .clk_pix(pclk),.rst_pix(rst),.pixel_de(de),.pixel_x(x),.pixel_y(y),.pixel_rgb(rgb),.peer_active(active),.dropped_lines(dropped),.sent_lines(sent));
 reg [7:0] request[0:63],received[0:2047];integer receive_count=0,phase=0,packets=0;reg [7:0] shift=0;reg was_en=0;
 reg [31:0] crc;integer i,j,n,checksum_carry;reg [15:0] checksum;
 function [31:0] crc_add;input [31:0] c;input [7:0] b;integer k;reg [31:0] v;begin
  v=c^{24'd0,b};for(k=0;k<8;k=k+1)v=v[0]?(v>>1)^32'hedb88320:v>>1;crc_add=v;
 end endfunction
 always @(posedge clk)begin
  if(txen)begin
   shift={txd,shift[7:2]};phase=phase+1;
   if(phase==4)begin received[receive_count]=shift;receive_count=receive_count+1;phase=0;end
  end
  if(!txen && was_en)begin
   if(phase!=0 || received[7]!=8'hd5)$fatal(1,"RMII framing");
   crc=32'hffffffff;for(j=8;j<receive_count;j=j+1)crc=crc_add(crc,received[j]);
   if(crc!=32'hdebb20e3)$fatal(1,"Ethernet FCS packet %d residue %h",packets,crc);
   if(packets==0)begin
    if(receive_count!=72 || received[21]!=6 || received[29]!=2 || {received[8],received[9],received[10],received[11],received[12],received[13]}!=48'hcc28aa1b498b)$fatal(1,"ARP response");
   end else begin
    if(receive_count!=68+2*W || {received[50],received[51],received[52],received[53]}!="SGE1")$fatal(1,"UDP line header");
    if({received[62],received[63]}!=packets-1)$fatal(1,"row ordering");
    for(j=0;j<W;j=j+1)if({received[64+2*j],received[65+2*j]}!=((16'h0123+(packets-1)*W+j)&4095))$fatal(1,"RGB, RAM latency or byte order row=%d x=%d data=%h%h",packets-1,j,received[64+2*j],received[65+2*j]);
    checksum=0;for(j=22;j<42;j=j+2)begin {checksum_carry,checksum}=checksum+{received[j],received[j+1]};checksum=checksum+checksum_carry;end
    if(checksum!=16'hffff)$fatal(1,"IPv4 header checksum %h",checksum);
   end
   packets=packets+1;receive_count=0;
  end
  was_en=txen;
 end
 task rx_byte;input [7:0] b;integer k;begin
  for(k=0;k<4;k=k+1)begin @(negedge clk);dv=1;rxd=(b>>(2*k));end
 end endtask
 task send_packet;input integer corrupt;reg [31:0] c;integer k;begin
  repeat(7)rx_byte(8'h55);rx_byte(8'hd5);c=32'hffffffff;
  for(k=0;k<60;k=k+1)begin rx_byte(request[k]);c=crc_add(c,request[k]);end
  c=~c;if(corrupt)c=c^1;for(k=0;k<4;k=k+1)rx_byte(c>>(8*k));
  @(negedge clk);dv=0;rxd=0;repeat(20)@(negedge clk);
 end endtask
 task source;begin
  for(i=0;i<64;i=i+1)request[i]=0;
  {request[6],request[7],request[8],request[9],request[10],request[11]}=48'hcc28aa1b498b;
 end endtask
 initial begin
  repeat(5)@(negedge clk);rst=0;wait(phy);source;
  for(i=0;i<6;i=i+1)request[i]=255;
  {request[12],request[13]}=16'h0806;
  {request[14],request[15],request[16],request[17],request[18],request[19],request[20],request[21]}=64'h0001080006040001;
  {request[22],request[23],request[24],request[25],request[26],request[27]}=48'hcc28aa1b498b;
  {request[28],request[29],request[30],request[31]}=32'ha9feb139;
  {request[38],request[39],request[40],request[41]}=32'ha9fe2a2a;
  send_packet(1);if(dut.arp_pending)$fatal(1,"bad FCS accepted");send_packet(0);wait(packets==1);
  source;{request[0],request[1],request[2],request[3],request[4],request[5]}=48'h025347505501;
  {request[12],request[13],request[14]}=24'h080045;{request[16],request[17]}=32;request[23]=17;
  {request[26],request[27],request[28],request[29]}=32'ha9feb139;
  {request[30],request[31],request[32],request[33]}=32'ha9fe2a2a;
  {request[34],request[35],request[36],request[37],request[38],request[39]}=48'hb798b798000c;
  {request[42],request[43],request[44],request[45]}="VIEW";
  send_packet(1);if(active)$fatal(1,"bad request FCS accepted");send_packet(0);wait(active);repeat(4)@(negedge pclk);
  for(n=0;n<H;n=n+1)begin
   for(i=0;i<2*W;i=i+1)begin @(negedge pclk);de=1;x=i;y=n*2;rgb=i%2?12'hfff:12'h123+n*W+i/2;end
   @(negedge pclk);de=0;repeat(ROW_BLANK)@(negedge pclk);
  end
  wait(packets==H+1);if(dropped!=0||sent!=H)$fatal(1,"line counters");
  wait(!active);$display("PASS %s: ARP, rejected bad FCS, VIEW lease, exact RGB444, IP checksum, Ethernet CRC, %d complete lines",TEST_NAME,H);$finish;
 end
 initial begin #TIMEOUT;$fatal(1,"timeout packets=%d state=%d active=%b rxlen=%d rxcrc=%h",packets,dut.tx_state,active,dut.rx_length,dut.rx_crc);end
endmodule
