`timescale 1ns/1ps
module tb_level_rom;
 reg [3:0] index;wire signed [23:0] a,b,c,d;integer i;
 level_rom dut(index,a,b,c,d);
 initial begin
  for(i=0;i<7;i=i+1)begin index=i;#1;if(a>=b||c>=d)$fatal(1,"degenerate wall %d",i);end
  index=4;#1;if(a!=-8192||b!=-7168||c!=-16384||d!=8192)$fatal(1,"shared wall format");
  index=15;#1;if(a||b||c||d)$fatal(1,"unused wall");
  $display("PASS tb_level_rom");$finish;
 end
endmodule
