`timescale 1ns/1ps
module tb_tilt_full;
 reg clk_sys=0,rst=1,in_valid=0,out_ready=0;always #5 clk_sys=~clk_sys;
 reg signed [15:0] fx=0,fy=0,fz=4096;wire in_ready,out_valid,in_range;wire signed [15:0] roll,pitch;
 tilt_estimator #(.FULL_TILT(1)) dut(.*);
 integer delta;
 task verify;input integer x,y,z,r,p;input good;begin
  wait(in_ready);@(negedge clk_sys);fx=x;fy=y;fz=z;in_valid=1;@(negedge clk_sys);in_valid=0;
  wait(out_valid);#1;delta=$signed(roll)-r;if(delta>23040)delta=delta-46080;if(delta< -23040)delta=delta+46080;
  if(in_range!==good || (good&&(delta>4||delta< -4||$signed(pitch)>p+4||$signed(pitch)<p-4)))
   $fatal(1,"full attitude x/y/z=%d %d %d roll=%d pitch=%d valid=%b",x,y,z,roll,pitch,in_range);
  repeat(2)@(negedge clk_sys);if(!out_valid)$fatal(1,"output backpressure lost");out_ready=1;@(negedge clk_sys);out_ready=0;
 end endtask
 initial begin
  repeat(3)@(negedge clk_sys);rst=0;
  verify(0,0,4096,0,0,1);
  verify(0,3547,2048,7680,0,1);verify(0,-3547,2048,-7680,0,1);
  verify(0,4096,0,11520,0,1);verify(0,-4096,0,-11520,0,1);
  verify(0,3547,-2048,15360,0,1);verify(0,-3547,-2048,-15360,0,1);
  verify(0,0,-4096,23040,0,1);
  verify(3547,0,2048,0,-7680,1);verify(-3547,0,2048,0,7680,1);
  verify(4096,0,0,0,-11520,1);verify(-4096,0,0,0,11520,1);
  verify(2048,0,-3547,23040,-3840,1);verify(0,0,0,0,0,0);
  $display("PASS tb_tilt_full: 60/90/120/180 degree attitudes, inverted gravity, pitch singularity, zero-g invalid, backpressure");$finish;
 end
 initial begin #1000000;$fatal(1,"full tilt timeout");end
endmodule
