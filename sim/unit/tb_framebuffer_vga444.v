`timescale 1ns/1ps
module tb_framebuffer_vga444;
 reg clk=0,pclk=0,rst=1,back=1,front=0,pending=0,valid=0;always #5 clk=~clk;always #20 pclk=~pclk;
 reg [16:0] wa=0,ra=0;reg [15:0] wd=0;wire ready,oob;wire [15:0] rd;
 framebuffer #(.VGA444_ONLY(1)) dut(.clk_sys(clk),.rst_sys(rst),.back_page(back),.swap_pending(pending),.wr_valid(valid),.wr_ready(ready),
 .wr_addr(wa),.wr_data(wd),.oob_err(oob),.clk_pix(pclk),.front_page(front),.rd_addr(ra),.rd_data(rd));
 reg [15:0] colors[0:63];integer i;
 function [16:0] sample_address;input integer index;begin
  sample_address=index==0?8191:index==1?8192:index==2?76799:index*1200;
 end endfunction
 task write;input [16:0] address;input [15:0] color;begin @(negedge clk);valid=1;wa=address;wd=color;@(negedge clk);valid=0;end endtask
 task check;input [16:0] address;input [15:0] color;begin
  @(negedge pclk);ra=address;@(posedge pclk);#1;
  if({rd[15:12],rd[10:7],rd[4:1]}!=={color[15:12],color[10:7],color[4:1]})$fatal(1,"VGA bits or one-cycle latency mismatch addr=%d",address);
 end endtask
 initial begin
  repeat(3)@(negedge pclk);rst=0;
  for(i=0;i<64;i=i+1)begin colors[i]=$urandom;write(sample_address(i),colors[i]);end
  front=1;back=0;
  for(i=0;i<64;i=i+1)check(sample_address(i),colors[i]);
  write(8191,16'hffff);check(8191,colors[0]); // Back-page writes cannot leak onto front.
  pending=1;write(8191,16'h0000);if(ready)$fatal(1,"swap ownership ignored");pending=0;
  front=0;back=1;check(8191,16'hffff);
  @(negedge clk);wa=76800;valid=1;@(posedge clk);#1;if(!oob)$fatal(1,"range guard lost");
  $display("PASS tb_framebuffer_vga444: 64 colors preserve every VGA DAC bit, one-cycle reads, page isolation, pending guard, bounds");$finish;
 end
endmodule
