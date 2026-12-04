`timescale 1ns/1ps
module tb_solid_occlusion;
 reg clk=0,rst=1,start=0,clear_z=0;always #5 clk=~clk;
 reg signed [23:0] tx=0,tz=-16384;reg [15:0] base=16'hf800;
 wire valid,done,busy;wire [16:0] address;wire [15:0] color;
 render_controller_solid dut(.clk_sys(clk),.rst(rst),.frame_start(start),.depth_clear(clear_z),.model_sel(2'd0),.base_color(base),
 .r00(18'sd32768),.r01(18'sd0),.r02(18'sd0),.r10(18'sd0),.r11(18'sd32768),.r12(18'sd0),.r20(18'sd0),.r21(18'sd0),.r22(18'sd32768),
 .tx(tx),.ty(24'sd0),.tz(tz),.pix_valid(valid),.pix_ready(1'b1),.pix_addr(address),.pix_color(color),.busy(busy),.render_done(done));
 reg [15:0] image[0:76799],first[0:76799];integer i,red,blue;
 always @(posedge clk)if(valid)begin if(address>76799)$fatal(1,"solid out of bounds");image[address]=color;end
 task clear_frame;begin
  for(i=0;i<76800;i=i+1)image[i]=0;
  @(negedge clk);clear_z=1;@(negedge clk);clear_z=0;wait(dut.z_clear_done);repeat(3)@(negedge clk);
 end endtask
 task draw;input integer near_object;begin
  @(negedge clk);tx=near_object?-1024:1024;tz=near_object?-16384:-24576;base=near_object?16'hf800:16'h001f;start=1;
  @(negedge clk);start=0;wait(done);@(negedge clk);
 end endtask
 initial begin
  repeat(3)@(negedge clk);rst=0;clear_frame;draw(1);draw(0);red=0;blue=0;
  for(i=0;i<76800;i=i+1)begin first[i]=image[i];if(image[i][15:11]!=0)red=red+1;if(image[i][4:0]!=0)blue=blue+1;end
  if(red<500||blue<50||image[120*320+160]!=16'hf800)$fatal(1,"expected near red surface occluding far blue");
  clear_frame;draw(0);draw(1);
  for(i=0;i<76800;i=i+1)if(first[i]!==image[i])$fatal(1,"3D depth depends on object order at %d",i);
  $display("PASS tb_solid_occlusion: indexed 3D cubes, B transform/projection/depth, both draw orders identical, near surface wins");$finish;
 end
 initial begin #20000000;$fatal(1,"solid occlusion timeout");end
endmodule
