`timescale 1ns/1ps
module tb_edge_smooth;
 reg clk=0,pclk=0,rst=1,start=0,front=0,valid=0;always #5 clk=~clk;always #20 pclk=~pclk;
 reg [16:0] wa=0,ra=0;reg [15:0] wd=0;wire busy,done,we,ready;wire [16:0] addr;wire [15:0] data,readback,rd;
 edge_smooth dut(.clk_sys(clk),.rst(rst),.start(start),.busy(busy),.done(done),.write_pixel(we),.memory_addr(addr),.memory_data(data),.read_data(readback));
 framebuffer #(.VGA444_ONLY(1),.POSTFILTER(1)) fb(.clk_sys(clk),.rst_sys(rst),.back_page(1'b1),.swap_pending(1'b0),
 .wr_valid(valid),.wr_ready(ready),.wr_addr(wa),.wr_data(wd),.clk_pix(pclk),.front_page(front),.rd_addr(ra),.rd_data(rd),
 .aa_active(busy),.aa_write(we),.aa_addr(addr),.aa_data(data),.aa_read_data(readback));
 integer i,x,y,writes=0,cycles=0;reg seen[0:76799];
 always @(posedge clk)if(busy)begin
  cycles=cycles+1;
  if(addr>76799)$fatal(1,"AA out of bounds");
  if(ready)$fatal(1,"renderer can overwrite AA-owned page");
  if(we)begin
   if(seen[addr] || addr%320==0 || addr%320==319 || addr<320 || addr>=76480)$fatal(1,"duplicate AA write or border changed");
   seen[addr]=1;writes=writes+1;
  end
 end
 task check;input integer px,py;input [11:0] color;begin
  @(negedge pclk);ra=py*320+px;@(posedge pclk);#1;
  if({rd[15:12],rd[10:7],rd[4:1]}!==color)$fatal(1,"AA pixel %d,%d actual=%h expected=%h",px,py,{rd[15:12],rd[10:7],rd[4:1]},color);
 end endtask
 initial begin
  for(i=0;i<76800;i=i+1)seen[i]=0;
  repeat(3)@(negedge pclk);rst=0;
  for(i=0;i<76800;i=i+1)begin
   x=i%320;y=i/320;@(negedge clk);valid=1;wa=i;
   wd=((x<160&&y<160&&x>y)||(x>=200&&x<240&&y>=180&&y<220))?16'hffff:16'h0000;
  end
  @(negedge clk);valid=0;start=1;@(negedge clk);start=0;wait(done);@(negedge clk);front=1;
  if(writes!=75684 || cycles>400000)$fatal(1,"AA coverage or throughput %d / %d",writes,cycles);
  check(50,50,12'h444);check(51,50,12'hbbb); // Intermediate diagonal coverage.
  check(100,20,12'hfff);check(20,100,12'h000); // Flat interiors untouched.
  check(200,200,12'hfff);check(199,200,12'h000); // Straight vertical edge untouched.
  check(220,180,12'hfff);check(220,179,12'h000); // Straight horizontal edge untouched.
  check(0,0,12'h000);check(319,239,12'h000);
  $display("PASS tb_edge_smooth: real banked framebuffer, diagonal blending, flat/straight edges preserved, all interior pixels, bounds, ownership, %d cycles",cycles);$finish;
 end
 initial begin #10000000;$fatal(1,"AA timeout");end
endmodule
