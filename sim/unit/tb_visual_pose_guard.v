`timescale 1ns/1ps
module tb_visual_pose_guard;
 reg clk_sys=0,rst=1,frame_sample=0;always #5 clk_sys=~clk_sys;
 reg signed [15:0] roll=0,pitch=0;wire signed [15:0] display_roll,display_pitch;wire sample_done;
 visual_pose_guard dut(.*);
 integer i,previous,error;
 reg signed [15:0] tremor[0:11];
 task frame;integer cycles;begin @(negedge clk_sys);frame_sample=1;@(negedge clk_sys);frame_sample=0;
  cycles=0;while(!sample_done)begin @(negedge clk_sys);cycles=cycles+1;
   if(cycles>10)$fatal(1,"pose pipeline exceeded latency budget");end
  @(negedge clk_sys);end endtask
 task reset_pose;input signed [15:0] r,p;begin
  rst=1;@(negedge clk_sys);rst=0;roll=r;pitch=p;frame;
  if(display_roll!=r||display_pitch!=p)$fatal(1,"initial pose not captured");
 end endtask
 initial begin
  repeat(3)@(negedge clk_sys);reset_pose(0,0);
  // Input changes between frames must never leak into the matrix snapshot.
  roll=2000;pitch=-2000;repeat(10)@(negedge clk_sys);
  if(display_roll!=0||display_pitch!=0)$fatal(1,"asynchronous display change");
  for(i=0;i<120;i=i+1)begin
   roll=(i%2)?-128:128;pitch=-roll;frame;
   if(display_roll>32||display_roll< -32||display_pitch>32||display_pitch< -32)
    $fatal(1,"hand tremor not attenuated");
  end
  // A 5 Hz, +/-1 degree hand tremor at a 60 Hz display rate.
  tremor[0]=0;tremor[1]=64;tremor[2]=111;tremor[3]=128;tremor[4]=111;tremor[5]=64;
  tremor[6]=0;tremor[7]=-64;tremor[8]=-111;tremor[9]=-128;tremor[10]=-111;tremor[11]=-64;
  reset_pose(0,0);previous=0;
  for(i=0;i<240;i=i+1)begin
   roll=tremor[i%12];pitch=-roll;frame;
   if(display_roll>64||display_roll< -64||display_pitch>64||display_pitch< -64)
    $fatal(1,"5 Hz hand tremor not reduced by at least half");
   if(display_roll-previous>48||display_roll-previous< -48)$fatal(1,"display still jumps in half-degree steps");
   previous=display_roll;
  end
  reset_pose(1280,-1280);
  for(i=0;i<120;i=i+1)begin
   roll=1280+((i%2)?-128:128);pitch=-1280-((i%2)?-128:128);frame;
   if(display_roll>1312||display_roll<1248||display_pitch> -1248||display_pitch< -1312)
    $fatal(1,"nonzero hand tremor not attenuated");
  end
  reset_pose(0,0);roll=1280;pitch=-1280;
  @(negedge clk_sys);frame_sample=1;@(negedge clk_sys);frame_sample=0;
  // A sensor update halfway through the pipeline must affect only a later frame.
  roll=-2000;pitch=2000;wait(sample_done);@(negedge clk_sys);
  if(display_roll!=640||display_pitch!=-640)$fatal(1,"large motion did not respond in first frame");
  roll=1280;pitch=-1280;
  previous=display_roll;
  for(i=0;i<64;i=i+1)begin frame;
   if(display_roll<previous||display_roll>1280)$fatal(1,"step overshoot or reversal");previous=display_roll;end
  if(1280-display_roll>32||display_pitch+1280>32)$fatal(1,"steady-state amplitude attenuated");
  roll=-1280;pitch=1280;previous=display_roll;frame;
  if(display_roll>=previous)$fatal(1,"reversal delayed");
  repeat(64)frame;
  if(display_roll+1280>32||1280-display_pitch>32)$fatal(1,"reverse pose not reached");
  // Small deliberate changes must converge despite integer quantization.
  reset_pose(0,0);roll=128;pitch=-128;repeat(64)frame;
  if(128-display_roll>32||display_pitch+128>32)$fatal(1,"small tilt sticks");
  reset_pose(23020,0);roll=-23020;repeat(8)begin frame;
   if(display_roll<22000&&display_roll> -22000)$fatal(1,"wrap rotates through zero");end
  roll=-20480;repeat(80)frame;error=display_roll-roll;
  if(error>23040)error=error-46080;if(error< -23040)error=error+46080;
  if(error>32||error< -32)$fatal(1,"movement across wrap suppressed");
  roll=15360;pitch=8960;repeat(80)frame;
  if(display_roll<15328||display_roll>15392||display_pitch<8928||display_pitch>8992)$fatal(1,"wide-angle cap introduced");
  roll=23040;pitch=11520;repeat(80)frame;
  if(display_roll<23008&&display_roll> -23008)$fatal(1,"inverted pose capped");
  if(display_pitch<11488||display_pitch>11520)$fatal(1,"90 degree pitch capped");
  $display("PASS tb_visual_pose_guard: hand tremor attenuation at zero/nonzero pose, atomic samples, fast steps/reversal, small motion convergence, no overshoot, wrap, full range");$finish;
 end
 initial begin #1000000;$fatal(1,"timeout");end
endmodule
