`timescale 1ns/1ps
// Edge-adaptive post filter of the actual back framebuffer, before page swap.
// Smooth diagonal high-contrast steps; preserve flat areas and axis-aligned edges.
// Only two original scanlines are cached. In-place writes always trail reads by
// one row, so filtered pixels can never feed subsequent neighborhood calculations.
module edge_smooth(
 input wire clk_sys,rst,start,output wire busy,output reg done,
 output wire write_pixel,output wire [16:0] memory_addr,output wire [15:0] memory_data,
 input wire [15:0] read_data
);
 localparam IDLE=0,READ=1,CAPTURE=2,LUMA=3,DECIDE=4,WRITE=5,FINISH=6;
 reg [2:0] state;reg [8:0] x;reg [7:0] y;reg [16:0] source_addr,target_addr;
 (* ram_style="distributed" *) reg [11:0] previous[0:319],older[0:319];
 reg [11:0] t0,t1,m0,m1,b0,b1,center,north,south,west,east;
 wire [11:0] incoming={read_data[15:12],read_data[10:7],read_data[4:1]};
 reg [5:0] lc,ln,ls,lw,le;reg [11:0] blended;reg apply_filter;
 reg [5:0] lmax,lmin;reg [6:0] gx,gy;
 wire [11:0] output_color=apply_filter?blended:center;
 assign busy=state!=IDLE;assign write_pixel=state==WRITE;
 assign memory_addr=state==WRITE?target_addr:source_addr;
 assign memory_data={output_color[11:8],1'b0,output_color[7:4],2'b0,output_color[3:0],1'b0};
 function [5:0] luminance;input [11:0] c;begin luminance={2'd0,c[11:8]}+{1'b0,c[7:4],1'b0}+{2'd0,c[3:0]};end endfunction
 function [3:0] blend_channel;input [3:0] c,n,s,w,e;reg [7:0] total;begin
  total={2'd0,c,2'd0}+{4'd0,n}+{4'd0,s}+{4'd0,w}+{4'd0,e}+8'd4;blend_channel=total[6:3];
 end endfunction
 task next_pixel;
  begin
   if(source_addr==76799)state<=FINISH;
   else begin source_addr<=source_addr+1'b1;if(x==319)begin x<=0;y<=y+1'b1;end else x<=x+1'b1;state<=READ;end
  end
 endtask
 always @(posedge clk_sys)begin
  if(rst)begin
   state<=IDLE;done<=0;x<=0;y<=0;source_addr<=0;target_addr<=0;
   t0<=0;t1<=0;m0<=0;m1<=0;b0<=0;b1<=0;center<=0;north<=0;south<=0;west<=0;east<=0;
   lc<=0;ln<=0;ls<=0;lw<=0;le<=0;blended<=0;apply_filter<=0;
  end else begin
   done<=0;
   case(state)
    IDLE:if(start)begin x<=0;y<=0;source_addr<=0;state<=READ;end
    READ:state<=CAPTURE;
    CAPTURE:begin
     t0<=t1;t1<=older[x];m0<=m1;m1<=previous[x];b0<=b1;b1<=incoming;
     older[x]<=previous[x];previous[x]<=incoming;
     center<=m1;north<=t1;south<=b1;west<=m0;east<=previous[x];target_addr<=source_addr-321;
     if(y>=2 && x>=2)state<=LUMA;else next_pixel;
    end
    LUMA:begin
     lc<=luminance(center);ln<=luminance(north);ls<=luminance(south);lw<=luminance(west);le<=luminance(east);
     blended<={blend_channel(center[11:8],north[11:8],south[11:8],west[11:8],east[11:8]),
               blend_channel(center[7:4],north[7:4],south[7:4],west[7:4],east[7:4]),
               blend_channel(center[3:0],north[3:0],south[3:0],west[3:0],east[3:0])};state<=DECIDE;
    end
    DECIDE:begin
     lmax=lc;lmin=lc;
     if(ln>lmax)lmax=ln;if(ls>lmax)lmax=ls;if(lw>lmax)lmax=lw;if(le>lmax)lmax=le;
     if(ln<lmin)lmin=ln;if(ls<lmin)lmin=ls;if(lw<lmin)lmin=lw;if(le<lmin)lmin=le;
     gx=le>lw?le-lw:lw-le;gy=ln>ls?ln-ls:ls-ln;
     apply_filter<=(lmax-lmin>=8) && gx>=4 && gy>=4;state<=WRITE;
    end
    WRITE:next_pixel;
    FINISH:begin done<=1;state<=IDLE;end
    default:state<=IDLE;
   endcase
  end
 end
endmodule
