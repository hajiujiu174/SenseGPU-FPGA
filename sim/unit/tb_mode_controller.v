`timescale 1ns/1ps
module tb_mode_controller;
 reg clk=0,rst=1;always #5 clk=~clk;
 reg [15:0] sw=0;reg [4:0] press=0;reg short_press=0,long_press=0,rm=0,rv=0,rg=0,rp=0,rc=0;reg [1:0] requested_mode=0,action=0;reg [2:0] scene=0;
 wire [1:0] mode,edit;wire signed [15:0] yaw,pitch;wire abort_frame,pause_req,resume_req,restart_req,cal;
 mode_controller dut(clk,rst,sw,press,short_press,long_press,scene,1'b1,1'b0,rm,requested_mode,rv,16'sd1000,16'sd500,rg,action,rp,rc,mode,yaw,pitch,abort_frame,pause_req,resume_req,restart_req,cal,edit);
 initial begin repeat(3)@(negedge clk);rst=0;sw=1;@(negedge clk);if(mode!=1||!abort_frame)$fatal(1,"local mode");
  short_press=1;@(negedge clk);short_press=0;if(!resume_req)$fatal(1,"start game");scene=1;
  @(negedge clk);short_press=1;@(negedge clk);short_press=0;if(!pause_req)$fatal(1,"local pause");
  scene=2;long_press=1;@(negedge clk);long_press=0;if(!cal)$fatal(1,"calibration");
  rm=1;requested_mode=3;@(negedge clk);rm=0;if(mode!=3)$fatal(1,"remote mode");repeat(3)@(negedge clk);if(mode!=3)$fatal(1,"stationary switches override remote");
  sw=2;@(negedge clk);if(mode!=2)$fatal(1,"local reclaim");
  rv=1;@(negedge clk);rv=0;if(yaw!=1000||pitch!=500)$fatal(1,"view");
  $display("PASS tb_mode_controller");$finish;
 end
endmodule
