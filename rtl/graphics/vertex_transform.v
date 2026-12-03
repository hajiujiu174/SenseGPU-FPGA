`timescale 1ns / 1ps
// ============================================================================
// Module: vertex_transform
// Description:
//   3D rigid-body model-to-camera vertex transformation:
//     [cx]   [r00 r01 r02] [vx]   [tx]
//     [cy] = [r10 r11 r12] [vy] + [ty]
//     [cz]   [r20 r21 r22] [vz]   [tz]
//   Numeric formats (per SenseGPU-FPGA Table 6.1):
//     - Input/Output vertex & translation: signed24, scale 2^-12 (range ~+/-2048)
//     - Rotation matrix coefficients:      signed18, scale 2^-16 (1.0 = 65536)
//     - Intermediate products:             signed42, scale 2^-28
//     - Accumulator:                       signed48, round-half-up (+32768),
//                                          arithmetic shift >>> 16, saturate to signed24.
//   Architecture:
//     Sequential rows with separate multiply, sum, total and pack stages.
//     Full valid/ready handshake; consumers wait for out_valid.
// ============================================================================
module vertex_transform (
    input  wire               clk_sys,
    input  wire               rst,

    // Input vertex stream
    input  wire               in_valid,
    output wire               in_ready,
    input  wire signed [23:0] vx,
    input  wire signed [23:0] vy,
    input  wire signed [23:0] vz,

    // 3x3 Rotation matrix (signed18, scale 2^-16)
    input  wire signed [17:0] r00, r01, r02,
    input  wire signed [17:0] r10, r11, r12,
    input  wire signed [17:0] r20, r21, r22,

    // Translation vector (signed24, scale 2^-12)
    input  wire signed [23:0] tx,
    input  wire signed [23:0] ty,
    input  wire signed [23:0] tz,

    // Output transformed vertex stream (camera space, signed24, scale 2^-12)
    output reg                out_valid,
    input  wire               out_ready,
    output reg  signed [23:0] cx,
    output reg  signed [23:0] cy,
    output reg  signed [23:0] cz,
    output reg                overflow
);

    // C integration timing closure: pipeline row selection, multiplication,
    // pairwise sums, total, then saturation. Public valid/ready is unchanged.
    localparam IDLE=0, MUL=1, SUM=2, TOTAL=3, PACK=4, OUT=5;
    reg [2:0] state;
    reg [1:0] row;
    reg signed [23:0] x_r,y_r,z_r,tx_r,ty_r,tz_r;
    reg signed [17:0] m00,m01,m02,m10,m11,m12,m20,m21,m22;
    reg signed [17:0] a,b,c;
    reg signed [23:0] t;
    reg signed [41:0] p0,p1,p2;
    reg signed [23:0] t_pipe;
    reg signed [47:0] sum_ab,sum_ct,total;
    wire signed [47:0] scaled_total = total >>> 16;
    wire high_overflow = scaled_total > 48'sd8388607;
    wire low_overflow = scaled_total < -48'sd8388608;
    wire signed [23:0] value = high_overflow ? 24'sd8388607 : low_overflow ? -24'sd8388608 : scaled_total[23:0];
    assign in_ready=state==IDLE;
    always @* begin
        case(row)
            0:begin a=m00;b=m01;c=m02;t=tx_r;end
            1:begin a=m10;b=m11;c=m12;t=ty_r;end
            default:begin a=m20;b=m21;c=m22;t=tz_r;end
        endcase
    end
    always @(posedge clk_sys)begin
        if(rst)begin
            state<=IDLE;row<=0;out_valid<=0;cx<=0;cy<=0;cz<=0;overflow<=0;
            x_r<=0;y_r<=0;z_r<=0;tx_r<=0;ty_r<=0;tz_r<=0;
            m00<=0;m01<=0;m02<=0;m10<=0;m11<=0;m12<=0;m20<=0;m21<=0;m22<=0;
            p0<=0;p1<=0;p2<=0;t_pipe<=0;sum_ab<=0;sum_ct<=0;total<=0;
        end else case(state)
            IDLE:if(in_valid)begin
                x_r<=vx;y_r<=vy;z_r<=vz;tx_r<=tx;ty_r<=ty;tz_r<=tz;
                m00<=r00;m01<=r01;m02<=r02;m10<=r10;m11<=r11;m12<=r12;m20<=r20;m21<=r21;m22<=r22;
                row<=0;overflow<=0;state<=MUL;
            end
            MUL:begin p0<=x_r*a;p1<=y_r*b;p2<=z_r*c;t_pipe<=t;state<=SUM;end
            SUM:begin
                sum_ab<={{6{p0[41]}},p0}+{{6{p1[41]}},p1};
                sum_ct<={{6{p2[41]}},p2}+{{8{t_pipe[23]}},t_pipe,16'd0};
                state<=TOTAL;
            end
            TOTAL:begin total<=sum_ab+sum_ct+48'sd32768;state<=PACK;end
            PACK:begin
                if(high_overflow||low_overflow)overflow<=1;
                case(row)0:cx<=value;1:cy<=value;default:cz<=value;endcase
                if(row==2)begin out_valid<=1;state<=OUT;end
                else begin row<=row+1'b1;state<=MUL;end
            end
            OUT:if(out_valid&&out_ready)begin out_valid<=0;state<=IDLE;end
            default:state<=IDLE;
        endcase
    end
endmodule
