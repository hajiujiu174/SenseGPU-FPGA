// C scene adapter: original wireframe reference and optional local P1 solids.
// Geometry is reduced by 4 for display only; physics remains in world Q12 units.
module scene_renderer #(parameter integer SOLID=0)(
 input wire clk_sys,rst,frame_start,scene_abort,input wire [1:0] mode,
 input wire signed [15:0] roll,pitch,view_yaw_cdeg,view_pitch_cdeg,
 input wire signed [23:0] scene_ball_x,scene_ball_y,
 output wire busy,output reg render_done,output wire pix_valid,input wire pix_ready,
 output wire [16:0] pix_addr,output wire [15:0] pix_color
);
 reg [3:0] state;reg [6:0] obj;reg [1:0] mode_r;reg signed [23:0] ball_x,ball_y;
 reg signed [15:0] angle_x,angle_y;reg matrix_start,core_start;
 reg signed [15:0] tilt_x,tilt_y,view_x_angle,view_y_angle;
 reg signed [15:0] sampled_roll,sampled_pitch;
 wire signed [15:0] visual_roll,visual_pitch;
 wire visual_pose_ready;
 generate if(SOLID)begin: stable_display_pose
  visual_pose_guard pose(.clk_sys(clk_sys),.rst(rst||scene_abort),.frame_sample(frame_start&&state==0),
   .roll(roll),.pitch(pitch),.display_roll(visual_roll),.display_pitch(visual_pitch),.sample_done(visual_pose_ready));
 end else begin: reference_pose
  assign visual_roll=roll;assign visual_pitch=pitch;
  assign visual_pose_ready=1'b1;
 end endgenerate
 reg [16:0] clear_addr;wire matrix_done,core_done,core_busy;
 wire signed [17:0] a00,a01,a02,a10,a11,a12,a20,a21,a22;
 orientation_matrix orientation(.clk_sys(clk_sys),.rst(rst||scene_abort),.start(matrix_start),.roll(angle_x),.pitch(angle_y),
 .busy(),.done(matrix_done),.r00(a00),.r01(a01),.r02(a02),.r10(a10),.r11(a11),.r12(a12),.r20(a20),.r21(a21),.r22(a22));
 reg signed [23:0] center_x,center_y,center_z;
 reg signed [17:0] scale_x,scale_y,scale_z;
 reg signed [17:0] m00,m01,m02,m10,m11,m12,m20,m21,m22;
 reg signed [23:0] tx,ty,tz;reg [15:0] object_color;
 reg signed [47:0] products[0:8];
 reg signed [47:0] sum_x,sum_y,sum_z,total_x,total_y,total_z;
 integer pipeline_index;
 wire signed [23:0] xmin,xmax,ymin,ymax;
 wire [3:0] wall_index=SOLID?obj-7'd64:obj-7'd1;
 wire floor_object=mode_r==1 && (SOLID?obj<64:obj==0);
 wire ball_object=mode_r==1 && obj==(SOLID?71:8);
 level_rom geometry(.index(wall_index),.xmin(xmin),.xmax(xmax),.ymin(ymin),.ymax(ymax));
 function signed [17:0] mul;input signed [17:0] a,b;reg signed [35:0] p;begin p=a*b;mul=p>>>16;end endfunction
 function signed [15:0] view_angle;input signed [15:0] view;reg signed [33:0] product;begin product=$signed(view)*34'sd83886;view_angle=(product+34'sd32768)>>>16;end endfunction
 function signed [15:0] angle_sum;input signed [15:0] a,view;reg signed [16:0] temp;begin temp=$signed(a)+$signed(view);if(temp>23040)temp=temp-46080;if(temp< -23040)temp=temp+46080;angle_sum=temp[15:0];end endfunction
 wire core_valid;wire [16:0] core_addr;wire [15:0] core_color;
 generate if(!SOLID)begin: wireframe
 render_controller core(.clk_sys(clk_sys),.rst(rst||scene_abort),.frame_start(core_start),.clear_en(1'b0),.bg_color(16'd0),.model_sel(ball_object?2'd3:2'd0),
 .r00(m00),.r01(m01),.r02(m02),.r10(m10),.r11(m11),.r12(m12),.r20(m20),.r21(m21),.r22(m22),.tx(tx),.ty(ty),.tz(tz),
 .pix_valid(core_valid),.pix_ready(pix_ready && state==6),.pix_addr(core_addr),.pix_color(core_color),.busy(core_busy),.render_done(core_done),.edges_drawn(),.edges_culled(),.pixels_written());
 end else begin: solid
 render_controller_solid core(.clk_sys(clk_sys),.rst(rst||scene_abort),.frame_start(core_start),.depth_clear(state==1 && clear_addr==0 && pix_ready),
 .model_sel(ball_object?2'd3:floor_object?2'd2:2'd0),.base_color(object_color),
 .r00(m00),.r01(m01),.r02(m02),.r10(m10),.r11(m11),.r12(m12),.r20(m20),.r21(m21),.r22(m22),.tx(tx),.ty(ty),.tz(tz),
 .pix_valid(core_valid),.pix_ready(pix_ready && state==6),.pix_addr(core_addr),.pix_color(core_color),.busy(core_busy),.render_done(core_done));
 end endgenerate
 assign busy=state!=0;
 assign pix_valid=state==1?1'b1:state==6?core_valid:1'b0;
 assign pix_addr=state==1?clear_addr:core_addr;
 assign pix_color=state==1?(SOLID?16'h10a4:16'h0841):(SOLID?core_color:object_color);
 always @(posedge clk_sys)begin
  if(rst || scene_abort)begin state<=0;obj<=0;mode_r<=0;ball_x<=0;ball_y<=0;angle_x<=0;angle_y<=0;tilt_x<=0;tilt_y<=0;sampled_roll<=0;sampled_pitch<=0;view_x_angle<=0;view_y_angle<=0;matrix_start<=0;core_start<=0;clear_addr<=0;render_done<=0;center_x<=0;center_y<=0;center_z<=0;scale_x<=0;scale_y<=0;scale_z<=0;m00<=0;m01<=0;m02<=0;m10<=0;m11<=0;m12<=0;m20<=0;m21<=0;m22<=0;tx<=0;ty<=0;tz<=0;object_color<=0;
   for(pipeline_index=0;pipeline_index<9;pipeline_index=pipeline_index+1)products[pipeline_index]<=0;
   sum_x<=0;sum_y<=0;sum_z<=0;total_x<=0;total_y<=0;total_z<=0;
  end
  else begin matrix_start<=0;core_start<=0;render_done<=0;case(state)
   0:if(frame_start)begin
    mode_r<=mode;ball_x<=scene_ball_x;ball_y<=scene_ball_y;obj<=0;clear_addr<=0;
    sampled_roll<=visual_roll;sampled_pitch<=visual_pitch;
    view_x_angle<=view_angle(view_pitch_cdeg);view_y_angle<=view_angle(view_yaw_cdeg);state<=13;
   end
   13:if(visual_pose_ready)begin
    // Wait for the display filter's short pipeline, then freeze one common
    // pose for all objects. Sensor changes during filtering cannot leak in.
    if(SOLID)begin sampled_roll<=visual_roll;sampled_pitch<=visual_pitch;end
    state<=14;
   end
   14:begin
    tilt_x<=mode_r==0?sampled_roll:mode_r==1?(-16'sd4480+(SOLID?sampled_roll:16'sd0)):16'sd0;
    tilt_y<=mode_r==0?sampled_pitch:(mode_r==1 && SOLID)?sampled_pitch:16'sd0;state<=9;
   end
   9:begin angle_x<=angle_sum(tilt_x,view_x_angle);angle_y<=angle_sum(tilt_y,view_y_angle);matrix_start<=1;state<=1;end
   1:if(pix_ready)begin if(clear_addr==76799)state<=2;else clear_addr<=clear_addr+1'b1;end
   2:begin // Matrix always completes during the full clear pass.
    if(mode_r!=1)begin center_x<=0;center_y<=-512;center_z<=0;scale_x<=SOLID?73728:98304;scale_y<=SOLID?49152:65536;scale_z<=SOLID?6144:8192;object_color<=SOLID?16'h2d9f:16'h07ff;end
    else if(floor_object && SOLID)begin
     center_x<=-24'sd3584+$signed({1'b0,obj[2:0],10'd0});center_y<=-24'sd3584+$signed({1'b0,obj[5:3],10'd0});center_z<=-256;
     scale_x<=8192;scale_y<=8192;scale_z<=4096;object_color<=(obj[0]^obj[3])?16'h7392:16'h5aef;
     // Let the floor continue under the outer walls; integer projection must not
     // expose background slivers where separately tessellated boundaries meet.
     if(obj[2:0]==0)begin center_x<=-3616;scale_x<=8704;end
     if(obj[2:0]==7)begin center_x<=3616;scale_x<=8704;end
     if(obj[5:3]==0)begin center_y<=-3616;scale_y<=8704;end
     if(obj[5:3]==7)begin center_y<=3616;scale_y<=8704;end
    end
    else if(floor_object)begin center_x<=0;center_y<=0;center_z<=-256;scale_x<=69632;scale_y<=69632;scale_z<=4096;object_color<=16'h8410;end
    else if(obj<=(SOLID?70:7))begin center_x<=(xmin+xmax)>>>3;center_y<=(ymin+ymax)>>>3;center_z<=256;scale_x<=(xmax-xmin)*2;scale_y<=(ymax-ymin)*2;scale_z<=4096;object_color<=SOLID?16'hc58e:16'h07e0;end
    else if(ball_object)begin center_x<=ball_x>>>2;center_y<=ball_y>>>2;center_z<=154;scale_x<=2456;scale_y<=2456;scale_z<=2456;object_color<=16'hf800;end
    else begin center_x<=3584;center_y<=3584;center_z<=32;scale_x<=6144;scale_y<=6144;scale_z<=512;object_color<=SOLID?16'h07e0:16'hffe0;end
    state<=3;
   end
   3:begin
    m00<=mul(a00,scale_x);m01<=mul(a01,scale_y);m02<=mul(a02,scale_z);
    m10<=mul(a10,scale_x);m11<=mul(a11,scale_y);m12<=mul(a12,scale_z);
    m20<=mul(a20,scale_x);m21<=mul(a21,scale_y);m22<=mul(a22,scale_z);
    products[0]<=a00*center_x;products[1]<=a01*center_y;products[2]<=a02*center_z;
    products[3]<=a10*center_x;products[4]<=a11*center_y;products[5]<=a12*center_z;
    products[6]<=a20*center_x;products[7]<=a21*center_y;products[8]<=a22*center_z;state<=10;
   end
   10:begin sum_x<=products[0]+products[1];sum_y<=products[3]+products[4];sum_z<=products[6]+products[7];state<=11;end
   11:begin total_x<=sum_x+products[2];total_y<=sum_y+products[5];total_z<=sum_z+products[8];state<=12;end
   12:begin tx<=total_x>>>16;ty<=(total_y>>>16)-512;tz<=(total_z>>>16)-16384;state<=4;end
   4:begin core_start<=1;state<=6;end
   6:if(core_done)begin if(mode_r!=1 || obj==(SOLID?72:9))begin render_done<=1;state<=0;end else begin obj<=obj+1'b1;state<=2;end end
   default:state<=0;
  endcase end
 end
endmodule
