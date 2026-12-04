`timescale 1ns/1ps
module tb_sense_response;
 reg clk=0,rst=1,ready=1;always #5 clk=~clk;
 reg signed [15:0] sx=0,sy=0,sz=-1000;
 wire miso,cs,sclk,mosi,update;tri1 hs,hd,bs,bd;
 wire [15:0] flags;wire signed [15:0] gx,gy,roll,pitch;
 sense_a #(.CLK_HZ(100000),.SPI_HALF(3),.I2C_QUARTER(5),.CAL_SAMPLES(4),.STABLE_SAMPLES(50),.RESPONSIVE(1)) dut(
 .clk_sys(clk),.rst(rst),.calibrate(1'b0),.acl_miso(miso),.acl_cs_n(cs),.acl_sclk(sclk),.acl_mosi(mosi),
 .hygro_scl(hs),.hygro_sda(hd),.board_scl(bs),.board_sda(bd),.cfg_write(1'b0),
 .cfg_temp_high(16'sd3500),.cfg_temp_clear(16'sd3300),.cfg_rh_high(16'd8000),.cfg_rh_clear(16'd7500),
 .update(update),.flags(flags),.game_x(gx),.game_y(gy),.roll(roll),.pitch(pitch));
 adxl362_model accel(.cs_n(cs),.sclk(sclk),.mosi(mosi),.miso(miso),.id_bad(1'b0),.data_ready(ready),.x(sx),.y(sy),.z(sz),.configured());
 integer samples=0;
 initial begin
  repeat(3)@(negedge clk);rst=0;wait(flags[1]);
  sy=-250;sz=-968;
  while(gx> -500 && samples<12)begin @(posedge update);#1;samples=samples+1;end
  if(gx> -500 || !flags[1] || flags[2] || dut.stable)$fatal(1,"interactive path waits for stability or holds old controls: %d snapshots gx=%d",samples,gx);
  sy=-866;sz=-500;samples=0;
  while((pitch> -6400 || !flags[1]) && samples<24)begin @(posedge update);#1;samples=samples+1;end
  if(!flags[1] || pitch> -6400)$fatal(1,"over-45-degree pitch invalidated");
  sy=0;sz=1000;samples=0;
  while(($signed(roll)<21760 && $signed(roll)>-21760 || !flags[1]) && samples<32)begin @(posedge update);#1;samples=samples+1;end
  if(!flags[1] || ($signed(roll)<21760 && $signed(roll)>-21760))$fatal(1,"inverted board invalidated");
  // Free fall / gross acceleration is still invalidated; responsiveness does not bypass validity.
  sx=0;sy=0;sz=0;samples=0;
  while(flags[1] && samples<4)begin @(posedge update);#1;samples=samples+1;end
  if(flags[1])$fatal(1,"zero-g remained valid");
  sz=-1000;wait(flags[1]);ready=0;wait(!flags[0]);#1;
  if(flags[1] || gx!=0 || gy!=0)$fatal(1,"sensor loss controls valid");
  $display("PASS tb_sense_response: fast moving tilt before 50 stable samples, no hold, gravity window, sensor loss");$finish;
 end
 initial begin #10000000;$fatal(1,"sense response timeout");end
endmodule
