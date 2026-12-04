`timescale 1ns/1ps
module tb_rasterizer_fast;
 reg clk_sys=0,rst=1,in_valid=0,cull_backface=0;always #5 clk_sys=~clk_sys;
 reg signed [10:0] x0,y0,x1,y1,x2,y2;reg [15:0] q0,q1,q2,tri_color=16'h5678;
 wire fr,gr,fv,gv,fb,gb,fd,gd;wire [8:0] fx,gx;wire [7:0] fy,gy;
 wire [16:0] fa,ga;wire [15:0] fq,gq,fc,gc;reg ready=1;reg [7:0] cycle=0;
 rasterizer_fast fast(.clk_sys(clk_sys),.rst(rst),.in_valid(in_valid),.in_ready(fr),.cull_backface(cull_backface),
 .x0(x0),.y0(y0),.x1(x1),.y1(y1),.x2(x2),.y2(y2),.q0(q0),.q1(q1),.q2(q2),.tri_color(tri_color),
 .frag_valid(fv),.frag_ready(ready),.frag_x(fx),.frag_y(fy),.frag_addr(fa),.frag_q(fq),.frag_color(fc),.busy(fb),.done(fd));
 rasterizer golden(.clk_sys(clk_sys),.rst(rst),.in_valid(in_valid),.in_ready(gr),.cull_backface(cull_backface),
 .x0(x0),.y0(y0),.x1(x1),.y1(y1),.x2(x2),.y2(y2),.q0(q0),.q1(q1),.q2(q2),.tri_color(tri_color),
 .frag_valid(gv),.frag_ready(1'b1),.frag_x(gx),.frag_y(gy),.frag_addr(ga),.frag_q(gq),.frag_color(gc),.busy(gb),.done(gd));
 reg [15:0] fast_q[0:76799],gold_q[0:76799];reg fast_seen[0:76799],gold_seen[0:76799];
 reg fast_finished=0,gold_finished=0,stalled=0;reg [48:0] held;integer i,n,fast_count,gold_count,total=0,delta;
 always @(posedge clk_sys)begin
  cycle<=cycle+1'b1;ready<=cycle[2:0]!=4 && cycle[2:0]!=5;
  if(stalled && !rst && (!fv || {fa,fq,fc}!==held))$fatal(1,"fast fragment changes under backpressure");
  stalled=fv&&!ready;held={fa,fq,fc};
  if(fd)fast_finished=1;if(gd)gold_finished=1;
  if(fv&&ready)begin if(fa>76799||fc!=tri_color||fast_seen[fa])$fatal(1,"fast duplicate, address or color");fast_seen[fa]=1;fast_q[fa]=fq;fast_count=fast_count+1;end
  if(gv)begin gold_seen[ga]=1;gold_q[ga]=gq;gold_count=gold_count+1;end
 end
 task compare;
  begin
   for(i=0;i<76800;i=i+1)begin fast_seen[i]=0;gold_seen[i]=0;end
   fast_count=0;gold_count=0;fast_finished=0;gold_finished=0;
   wait(fr&&gr);@(negedge clk_sys);in_valid=1;@(negedge clk_sys);in_valid=0;
   wait(fast_finished&&gold_finished);@(negedge clk_sys);
   for(i=0;i<76800;i=i+1)begin
    if(fast_seen[i]!==gold_seen[i])$fatal(1,"coverage differs triangle=%d addr=%d",total,i);
    if(fast_seen[i])begin delta=fast_q[i]-gold_q[i];if(delta>1||delta< -1)$fatal(1,"depth differs triangle=%d addr=%d actual=%d expected=%d",total,i,fast_q[i],gold_q[i]);end
   end
   if(fast_count!=gold_count)$fatal(1,"fragment counts differ");total=total+1;
  end
 endtask
 initial begin
  repeat(4)@(negedge clk_sys);rst=0;
  x0=0;y0=0;x1=319;y1=0;x2=0;y2=239;q0=12000;q1=25000;q2=50000;compare;
  x0=-100;y0=10;x1=400;y1=20;x2=160;y2=300;q0=65535;q1=1;q2=32000;compare;
  x0=20;y0=20;x1=20;y1=100;x2=200;y2=20;q0=40000;q1=20000;q2=10000;compare;
  cull_backface=1;compare;cull_backface=0;
  x0=1;y0=1;x1=2;y1=2;x2=3;y2=3;compare;
  x0=-100;y0=-100;x1=-10;y1=-100;x2=-20;y2=-5;compare;
  x0=0;y0=0;x1=319;y1=238;x2=318;y2=238;q0=65535;q1=1;q2=65535;compare;
  for(n=0;n<12;n=n+1)begin
   x0=$urandom_range(0,420)-50;y0=$urandom_range(0,320)-40;
   x1=$urandom_range(0,420)-50;y1=$urandom_range(0,320)-40;
   x2=$urandom_range(0,420)-50;y2=$urandom_range(0,320)-40;
   q0=$urandom_range(1,65535);q1=$urandom_range(1,65535);q2=$urandom_range(1,65535);compare;
  end
  $display("PASS tb_rasterizer_fast: %d triangles match B coverage, depth within one unit, clipping, winding, culling, degeneracy, stalls",total);$finish;
 end
 initial begin #1000000000;$fatal(1,"fast rasterizer timeout");end
endmodule
