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
//     3-cycle sequential MAC (computes X, Y, Z across 3 cycles using 3 DSPs)
//     with full valid/ready stream handshake.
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

    localparam [2:0] S_IDLE = 3'd0;
    localparam [2:0] S_MACX = 3'd1;
    localparam [2:0] S_MACY = 3'd2;
    localparam [2:0] S_MACZ = 3'd3;
    localparam [2:0] S_OUT  = 3'd4;

    localparam signed [47:0] FP24_MAX =  48'sd8388607;
    localparam signed [47:0] FP24_MIN = -48'sd8388608;

    reg [2:0] state;

    reg signed [23:0] vx_r, vy_r, vz_r;
    reg signed [17:0] m00, m01, m02, m10, m11, m12, m20, m21, m22;
    reg signed [23:0] tx_r, ty_r, tz_r;

    assign in_ready = (state == S_IDLE);

    // Row selector for 3-cycle MAC
    reg signed [17:0] cur_r0, cur_r1, cur_r2;
    reg signed [23:0] cur_t;

    always @(*) begin
        case (state)
            S_MACX: begin cur_r0 = m00; cur_r1 = m01; cur_r2 = m02; cur_t = tx_r; end
            S_MACY: begin cur_r0 = m10; cur_r1 = m11; cur_r2 = m12; cur_t = ty_r; end
            default: begin cur_r0 = m20; cur_r1 = m21; cur_r2 = m22; cur_t = tz_r; end
        endcase
    end

    // Signed 24 x 18 = signed 42 products (scale 2^-28)
    wire signed [41:0] prod0 = vx_r * cur_r0;
    wire signed [41:0] prod1 = vy_r * cur_r1;
    wire signed [41:0] prod2 = vz_r * cur_r2;

    // 48-bit accumulation + round-half-up (+2^15) + arithmetic right shift by 16
    wire signed [47:0] sum48     = {{6{prod0[41]}}, prod0}
                                 + {{6{prod1[41]}}, prod1}
                                 + {{6{prod2[41]}}, prod2};
    wire signed [47:0] rounded48 = (sum48 + 48'sd32768) >>> 16;
    wire signed [47:0] total48   = rounded48 + {{24{cur_t[23]}}, cur_t};

    // Saturation to signed24
    wire        sat_hi   = (total48 > FP24_MAX);
    wire        sat_lo   = (total48 < FP24_MIN);
    wire        axis_ovf = sat_hi | sat_lo;
    wire signed [23:0] sat_val = sat_hi ? 24'sd8388607 :
                                 sat_lo ? -24'sd8388608 :
                                          total48[23:0];

    always @(posedge clk_sys) begin
        if (rst) begin
            state     <= S_IDLE;
            out_valid <= 1'b0;
            cx        <= 24'sd0;
            cy        <= 24'sd0;
            cz        <= 24'sd0;
            overflow  <= 1'b0;
            vx_r      <= 24'sd0; vy_r <= 24'sd0; vz_r <= 24'sd0;
            tx_r      <= 24'sd0; ty_r <= 24'sd0; tz_r <= 24'sd0;
            m00 <= 18'sd0; m01 <= 18'sd0; m02 <= 18'sd0;
            m10 <= 18'sd0; m11 <= 18'sd0; m12 <= 18'sd0;
            m20 <= 18'sd0; m21 <= 18'sd0; m22 <= 18'sd0;
        end else begin
            case (state)
                S_IDLE: begin
                    out_valid <= 1'b0;
                    if (in_valid) begin
                        vx_r     <= vx;  vy_r <= vy;  vz_r <= vz;
                        tx_r     <= tx;  ty_r <= ty;  tz_r <= tz;
                        m00 <= r00; m01 <= r01; m02 <= r02;
                        m10 <= r10; m11 <= r11; m12 <= r12;
                        m20 <= r20; m21 <= r21; m22 <= r22;
                        overflow <= 1'b0;
                        state    <= S_MACX;
                    end
                end

                S_MACX: begin
                    cx       <= sat_val;
                    overflow <= overflow | axis_ovf;
                    state    <= S_MACY;
                end

                S_MACY: begin
                    cy       <= sat_val;
                    overflow <= overflow | axis_ovf;
                    state    <= S_MACZ;
                end

                S_MACZ: begin
                    cz        <= sat_val;
                    overflow  <= overflow | axis_ovf;
                    out_valid <= 1'b1;
                    state     <= S_OUT;
                end

                S_OUT: begin
                    if (out_valid && out_ready) begin
                        out_valid <= 1'b0;
                        state     <= S_IDLE;
                    end
                end

                default: begin
                    state     <= S_IDLE;
                    out_valid <= 1'b0;
                end
            endcase
        end
    end

endmodule
