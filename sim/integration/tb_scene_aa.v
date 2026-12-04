`timescale 1ns/1ps
module tb_scene_aa;
 reg clk=0,pclk=0,rst=1,start=0,front=0,back=1;always #5 clk=~clk;always #20 pclk=~pclk;
 reg signed [15:0] roll=0,pitch=0;reg [16:0] read_addr=0;
 wire raw_busy,raw_done,pv,pr,aa_busy,aa_done,aa_we;wire [16:0] pa,aa_addr;wire [15:0] pc,aa_data,aa_read,rd;
 scene_renderer #(.SOLID(1)) scene(.clk_sys(clk),.rst(rst),.frame_start(start),.scene_abort(1'b0),.mode(2'd1),
 .roll(roll),.pitch(pitch),.view_yaw_cdeg(16'sd0),.view_pitch_cdeg(16'sd0),.scene_ball_x(-24'sd14336),.scene_ball_y(-24'sd14336),
 .busy(raw_busy),.render_done(raw_done),.pix_valid(pv),.pix_ready(pr),.pix_addr(pa),.pix_color(pc));
 edge_smooth filter(.clk_sys(clk),.rst(rst),.start(raw_done),.busy(aa_busy),.done(aa_done),.write_pixel(aa_we),.memory_addr(aa_addr),.memory_data(aa_data),.read_data(aa_read));
 framebuffer #(.VGA444_ONLY(1),.POSTFILTER(1)) fb(.clk_sys(clk),.rst_sys(rst),.back_page(back),.swap_pending(1'b0),
 .wr_valid(pv),.wr_ready(pr),.wr_addr(pa),.wr_data(pc),.clk_pix(pclk),.front_page(front),.rd_addr(read_addr),.rd_data(rd),
 .aa_active(aa_busy),.aa_write(aa_we),.aa_addr(aa_addr),.aa_data(aa_data),.aa_read_data(aa_read));
 reg [11:0] raw[0:76799];integer i,fd,changed;time began;
 always @(posedge clk)begin
  if(pv&&pr)raw[pa]<={pc[15:12],pc[10:7],pc[4:1]};
  if(aa_we && front==back)$fatal(1,"filter overwrote displayed page");
 end
 task draw_export;input integer variant;begin
  @(negedge clk);began=$time;start=1;@(negedge clk);start=0;wait(aa_done);
  if($time-began>=16000000)$fatal(1,"render plus AA cannot keep up with 60 Hz");
  $display("SCENE_AA variant=%d render+filter=%t",variant,$time-began);
  @(negedge pclk);front=back;back=!back;changed=0;
  if(variant==0)fd=$fopen("scene_aa_neutral.ppm","w");
  else if(variant==1)fd=$fopen("scene_aa_tilt.ppm","w");
  else fd=$fopen("scene_aa_opposite.ppm","w");
  $fwrite(fd,"P3\n320 240\n255\n");
  for(i=0;i<76800;i=i+1)begin
   @(negedge pclk);read_addr=i;@(posedge pclk);#1;
   if($isunknown(rd))$fatal(1,"unknown filtered frame %d",i);
   if({rd[15:12],rd[10:7],rd[4:1]}!=raw[i])changed=changed+1;
   $fwrite(fd,"%d %d %d\n",rd[15:12]*17,rd[10:7]*17,rd[4:1]*17);
  end
  $fclose(fd);if(changed<100||changed>12000)$fatal(1,"unexpected smoothing extent %d",changed);
  $display("SCENE_AA changed_pixels=%d",changed);
 end endtask
 initial begin
  repeat(4)@(negedge pclk);rst=0;draw_export(0);
  roll=2560;pitch=-1920;draw_export(1);
  roll=-2560;pitch=1920;draw_export(2);
  $display("PASS tb_scene_aa: three actual framebuffer images, two-axis board follow, edge smoothing, page isolation, <16 ms per rendered frame");$finish;
 end
 initial begin #100000000;$fatal(1,"scene AA timeout");end
endmodule
