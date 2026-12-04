`timescale 1ns/1ps
// Opaque indexed meshes using B's vertex transform/projection and depth_test.
// Scene bounds guarantee every vertex is inside the near/far depth slab; the
// rasterizer clips screen coverage. The camera remains >= 2 units from meshes.
module render_controller_solid(
 input wire clk_sys,rst,frame_start,depth_clear,input wire [1:0] model_sel,input wire [15:0] base_color,
 input wire signed [17:0] r00,r01,r02,r10,r11,r12,r20,r21,r22,
 input wire signed [23:0] tx,ty,tz,
 output wire pix_valid,input wire pix_ready,output wire [16:0] pix_addr,output wire [15:0] pix_color,
 output wire busy,output reg render_done
);
 localparam IDLE=0,ROM0=1,ROM1=2,VT_START=3,VT_WAIT=4,PROJ_START=5,PROJ_WAIT=6,
            FACE0=7,FACE1=8,SHADE=9,TRI_START=10,TRI_WAIT=11,DRAIN=12;
 reg [3:0] state;reg [1:0] model;reg [15:0] color,face_color;
 reg [7:0] vertex_index,face_index;
 wire [7:0] vertex_count,face_count,fa,fb,fc;wire [5:0] shade;wire [15:0] sphere_color;
 wire signed [23:0] vx,vy,vz;
 solid_mesh_rom mesh(.clk_sys(clk_sys),.model_sel(model),.vertex_index(vertex_index),.face_index(face_index),
 .vertex_count(vertex_count),.face_count(face_count),.vx(vx),.vy(vy),.vz(vz),.face_a(fa),.face_b(fb),.face_c(fc),.shade(shade),.sphere_color(sphere_color));
 wire vt_ready,vt_valid;wire signed [23:0] vcx,vcy,vcz;
 vertex_transform transform(.clk_sys(clk_sys),.rst(rst),.in_valid(state==VT_START),.in_ready(vt_ready),.vx(vx),.vy(vy),.vz(vz),
 .r00(r00),.r01(r01),.r02(r02),.r10(r10),.r11(r11),.r12(r12),.r20(r20),.r21(r21),.r22(r22),.tx(tx),.ty(ty),.tz(tz),
 .out_valid(vt_valid),.out_ready(1'b1),.cx(vcx),.cy(vcy),.cz(vcz));
 reg signed [23:0] camera_x,camera_y,camera_z;
 wire projection_ready,projection_valid,projection_error;wire signed [23:0] sx,sy;wire [15:0] q;
 projection #(.FOCAL_PIXELS(320)) project(.clk_sys(clk_sys),.rst(rst),.in_valid(state==PROJ_START),.in_ready(projection_ready),
 .cx(camera_x),.cy(camera_y),.cz(camera_z),.out_valid(projection_valid),.out_ready(1'b1),.sx_q8(sx),.sy_q8(sy),.inv_z_q(q),.div_zero_err(projection_error));
 reg signed [10:0] screen_x[0:127],screen_y[0:127];reg [15:0] inverse_z[0:127];reg valid_vertex[0:127];
 wire vertices_valid=valid_vertex[fa] && valid_vertex[fb] && valid_vertex[fc];
 wire raster_ready,raster_done,raster_busy,fragment_valid,fragment_ready;wire [16:0] fragment_addr;wire [15:0] fragment_q,fragment_color;
 rasterizer_fast triangles(.clk_sys(clk_sys),.rst(rst),.in_valid(state==TRI_START && vertices_valid),.in_ready(raster_ready),.cull_backface(1'b0),
 .x0(screen_x[fa]),.y0(screen_y[fa]),.q0(inverse_z[fa]),.x1(screen_x[fb]),.y1(screen_y[fb]),.q1(inverse_z[fb]),
 .x2(screen_x[fc]),.y2(screen_y[fc]),.q2(inverse_z[fc]),.tri_color(face_color),.frag_valid(fragment_valid),.frag_ready(fragment_ready),
 .frag_addr(fragment_addr),.frag_q(fragment_q),.frag_color(fragment_color),.busy(raster_busy),.done(raster_done));
 wire [16:0] z_read_addr,z_write_addr;wire [15:0] z_write_data;wire z_write,z_busy,z_clear_done;
 wire [15:0] z_read_data;
 banked_pixel_ram #(.DATA_BITS(16)) depth_memory(.wr_clk(clk_sys),.wr_enable(z_write),.wr_addr(z_write_addr),.wr_data(z_write_data),
 .rd_clk(clk_sys),.rd_enable(1'b1),.rd_addr(z_read_addr),.rd_data(z_read_data));
 depth_test depth(.clk_sys(clk_sys),.rst(rst),.z_clear_start(depth_clear),.z_clear_done(z_clear_done),
 .frag_valid(fragment_valid),.frag_ready(fragment_ready),.frag_addr(fragment_addr),.frag_q(fragment_q),.frag_color(fragment_color),
 .z_rd_addr(z_read_addr),.z_rd_data(z_read_data),.z_wr_en(z_write),.z_wr_addr(z_write_addr),.z_wr_data(z_write_data),
 .pix_valid(pix_valid),.pix_ready(pix_ready),.pix_addr(pix_addr),.pix_color(pix_color),.busy(z_busy));
 assign busy=state!=IDLE || z_busy;
 wire [10:0] shaded_r=color[15:11]*shade,shaded_b=color[4:0]*shade;
 wire [11:0] shaded_g=color[10:5]*shade;
 always @(posedge clk_sys)begin
  if(rst)begin state<=IDLE;model<=0;color<=0;face_color<=0;vertex_index<=0;face_index<=0;camera_x<=0;camera_y<=0;camera_z<=0;render_done<=0;end
  else begin
   render_done<=0;
   case(state)
    IDLE:if(frame_start)begin model<=model_sel;color<=base_color;vertex_index<=0;face_index<=0;state<=ROM0;end
    ROM0:state<=ROM1;
    ROM1:state<=VT_START;
    VT_START:if(vt_ready)state<=VT_WAIT;
    VT_WAIT:if(vt_valid)begin camera_x<=vcx;camera_y<=vcy;camera_z<=vcz;state<=PROJ_START;end
    PROJ_START:if(projection_ready)state<=PROJ_WAIT;
    PROJ_WAIT:if(projection_valid)begin
     screen_x[vertex_index]<=sx>>>8;screen_y[vertex_index]<=sy>>>8;inverse_z[vertex_index]<=q;
     valid_vertex[vertex_index]<=!projection_error && camera_z<=-4096 && camera_z>=-131072 &&
       sx>=-262144 && sx<262144 && sy>=-262144 && sy<262144;
     if(vertex_index==vertex_count-1)begin face_index<=0;state<=FACE0;end
     else begin vertex_index<=vertex_index+1'b1;state<=ROM0;end
    end
    FACE0:state<=FACE1;
    FACE1:state<=SHADE;
    SHADE:begin face_color<=model==3?sphere_color:{shaded_r[9:5],shaded_g[10:5],shaded_b[9:5]};state<=TRI_START;end
    TRI_START:begin
     if(!vertices_valid)begin if(face_index==face_count-1)state<=DRAIN;else begin face_index<=face_index+1'b1;state<=FACE0;end end
     else if(raster_ready)state<=TRI_WAIT;
    end
    TRI_WAIT:if(raster_done)begin if(face_index==face_count-1)state<=DRAIN;else begin face_index<=face_index+1'b1;state<=FACE0;end end
    DRAIN:if(!raster_busy && !z_busy)begin render_done<=1;state<=IDLE;end
    default:state<=IDLE;
   endcase
  end
 end
endmodule
