`timescale 1ns/1ps
module tb_ble_protocol;
 reg clk=0,rst=1,ms_tick=0,link_error=0,rx_valid=0,req_ready=0,rsp_valid=0,tx_ready=1;
 always #5 clk=~clk;
 reg [7:0] rx_byte=0;wire rx_ready,req_valid,rsp_ready,tx_valid;wire [7:0] kind,seq,len,tx_byte;wire [383:0] payload;wire [31:0] errors;
 ble_protocol dut(.clk_sys(clk),.rst(rst),.ms_tick(ms_tick),.link_error(link_error),.rx_valid(rx_valid),.rx_ready(rx_ready),.rx_byte(rx_byte),.req_valid(req_valid),.req_ready(req_ready),.req_type(kind),.req_seq(seq),.req_len(len),.req_payload(payload),.error_count(errors),
 .rsp_valid(rsp_valid),.rsp_ready(rsp_ready),.rsp_type(8'h84),.rsp_seq(8'd7),.rsp_len(8'd4),.rsp_payload(384'h5aa50001),.tx_valid(tx_valid),.tx_ready(tx_ready),.tx_byte(tx_byte));
 task byte_in;input [7:0] b;begin @(negedge clk);rx_valid=1;rx_byte=b;@(negedge clk);rx_valid=0;end endtask
 task hello;input bad;begin byte_in('ha5);byte_in('h5a);byte_in(1);byte_in(1);byte_in(0);byte_in(0);byte_in('h44);byte_in(bad?'hc4:'hc5);end endtask
 reg [7:0] bytes[0:63];integer n=0,i;reg [15:0] check;
 always @(posedge clk)if(tx_valid&&tx_ready)begin bytes[n]=tx_byte;n=n+1;end
 initial begin
  repeat(3)@(negedge clk);rst=0;
  if(dut.crc16(dut.crc16(16'hffff,8'h31),8'h32)!==16'h3dba)$fatal(1,"CRC reference mismatch");
  hello(1);if(errors!=1 || req_valid)$fatal(1,"bad CRC executed");
  hello(0);if(!req_valid||kind!=1||seq!=0||len!=0)$fatal(1,"HELLO not parsed");
  repeat(4)@(negedge clk);if(!req_valid||rx_ready)$fatal(1,"request backpressure broken");req_ready=1;@(negedge clk);req_ready=0;
  byte_in('ha5);byte_in('h5a);repeat(100)begin @(negedge clk);ms_tick=1;end @(negedge clk);ms_tick=0;
  if(errors!=2)$fatal(1,"timeout missing");
  byte_in('ha5);byte_in('h5a);byte_in(1);byte_in(1);byte_in(3);byte_in(49);if(errors!=3)$fatal(1,"length overflow accepted");
  @(negedge clk);rsp_valid=1;@(negedge clk);rsp_valid=0;tx_ready=0;
  repeat(5)@(negedge clk);if(!tx_valid || tx_byte!=8'ha5)$fatal(1,"TX stalled data changed");tx_ready=1;
  wait(!tx_valid);@(negedge clk);
  if(n!=12 || bytes[0]!=8'ha5 || bytes[1]!=8'h5a || bytes[3]!=8'h84 || bytes[6]!=1 || bytes[8]!=8'ha5 || bytes[9]!=8'h5a)$fatal(1,"TX framing failed");
  check=16'hffff;for(i=2;i<10;i=i+1)check=dut.crc16(check,bytes[i]);if({bytes[11],bytes[10]}!=check)$fatal(1,"TX CRC mismatch");
  $display("PASS tb_ble_protocol");$finish;
 end
 initial begin #100000;$fatal(1,"timeout");end
endmodule
