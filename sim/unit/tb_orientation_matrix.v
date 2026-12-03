`timescale 1ns/1ps
module tb_orientation_matrix;
 reg clk=0,rst=1,start=0;reg signed [15:0] roll=0,pitch=0;always #5 clk=~clk;
 wire busy,done;wire signed [17:0] a,b,c,d,e,f,g,h,i;
 orientation_matrix dut(clk,rst,start,roll,pitch,busy,done,a,b,c,d,e,f,g,h,i);
 task run;begin @(negedge clk);start=1;@(negedge clk);start=0;wait(done);@(negedge clk);end endtask
 initial begin repeat(3)@(negedge clk);rst=0;run;
  if(a<65530||e<65530||i<65530||b>10||b< -10)$fatal(1,"identity matrix failed");
  roll=3840;run;if(e<56740||e>56770||f> -32750||f< -32790||h<32750||h>32790)$fatal(1,"roll matrix failed");
  roll=0;pitch=-3840;run;if(c> -32750||c< -32790||g<32750||g>32790)$fatal(1,"pitch matrix failed");
  $display("PASS tb_orientation_matrix");$finish;
 end
 initial begin #100000;$fatal(1,"timeout");end
endmodule
