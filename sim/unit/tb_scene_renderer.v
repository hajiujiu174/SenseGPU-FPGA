`timescale 1ns/1ps
module tb_scene_renderer;
 reg clk=0,rst=1,start=0,abort_frame=0,ready=1;always #5 clk=~clk;
 reg [1:0] mode=1;reg signed [23:0] bx=-14336,by=-14336;
 wire busy,done,valid;wire [16:0] address;wire [15:0] color;
 scene_renderer dut(.clk_sys(clk),.rst(rst),.frame_start(start),.scene_abort(abort_frame),.mode(mode),.roll(16'sd0),.pitch(16'sd0),.view_yaw_cdeg(16'sd0),.view_pitch_cdeg(16'sd0),.scene_ball_x(bx),.scene_ball_y(by),.busy(busy),.render_done(done),.pix_valid(valid),.pix_ready(ready),.pix_addr(address),.pix_color(color));
 reg [15:0] image[0:76799];reg [31:0] hash,first_hash;integer writes=0,i,fd;reg [16:0] held_address;reg [15:0] held_color;reg stalled=0;
 always @(posedge clk)begin
  if(stalled && !rst && !abort_frame && (address!==held_address||color!==held_color||!valid))$fatal(1,"fragment changed under backpressure");
  stalled=valid&&!ready;held_address=address;held_color=color;
  if(valid&&ready)begin if(address>76799)$fatal(1,"out of bounds fragment");image[address]=color;writes=writes+1;end
 end
 task launch;begin @(negedge clk);start=1;@(negedge clk);start=0;end endtask
 task checksum;begin hash=0;for(i=0;i<76800;i=i+1)hash=(hash<<1)^image[i]^(hash>>31);end endtask
 initial begin repeat(3)@(negedge clk);rst=0;launch;
  repeat(200)@(negedge clk);ready=0;repeat(5)@(negedge clk);ready=1;bx=14336;by=14336;
  wait(done);@(negedge clk);checksum;first_hash=hash;
  if(writes<78000)$fatal(1,"scene missing geometry");
  fd=$fopen("game_wireframe.ppm","w");$fwrite(fd,"P3\n320 240\n255\n");
  for(i=0;i<76800;i=i+1)$fwrite(fd,"%d %d %d\n",image[i][15:11]*255/31,image[i][10:5]*255/63,image[i][4:0]*255/31);$fclose(fd);
  bx=-14336;by=-14336;launch;wait(done);@(negedge clk);checksum;if(hash!=first_hash)$fatal(1,"frame snapshot not atomic");
  bx=14336;by=14336;launch;wait(done);@(negedge clk);checksum;if(hash==first_hash)$fatal(1,"ball position not rendered");
  launch;repeat(50)@(negedge clk);abort_frame=1;@(negedge clk);abort_frame=0;
  repeat(10)@(negedge clk);if(busy||done)$fatal(1,"abort failed");
  mode=0;launch;wait(done);@(negedge clk);
  $display("PASS tb_scene_renderer: full maze, moving ball, snapshot, backpressure, abort, TWIN");$finish;
 end
 initial begin #10000000;$fatal(1,"timeout");end
endmodule
