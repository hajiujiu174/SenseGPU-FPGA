`timescale 1ns / 1ps
// ============================================================================
// Module: projection
// Description:
//   Perspective projection from 3D camera space to 2D screen space + inverse depth
//   per SenseGPU-FPGA §6.2 & Table 6.1:
//     - Camera looks along -Z, depth d = -cz > 0.
//     - Focal length f = 160 internal pixels (320x240 framebuffer).
//     - sx_q8 = 160*256 + (f * 256 * cx) / d   [signed24, scale 1/256 px]
//     - sy_q8 = 120*256 - (f * 256 * cy) / d   [signed24, scale 1/256 px]
//     - inv_z_q = (65535 * D_NEAR) / d         [unsigned16, 0=far, 65535=near]
//     - Guards against d <= 0 (asserts div_zero_err and avoids X/overflow).
//   Uses three parallel bit-serial unsigned restoring dividers (40 cycles).
// ============================================================================
module projection #(
    parameter signed [23:0] D_NEAR = 24'sd4096, // 1.0 in 2^-12 units
    parameter integer FOCAL_PIXELS = 160
) (
    input  wire               clk_sys,
    input  wire               rst,

    // Input camera-space vertex (signed24, scale 2^-12)
    input  wire               in_valid,
    output wire               in_ready,
    input  wire signed [23:0] cx,
    input  wire signed [23:0] cy,
    input  wire signed [23:0] cz,

    // Output screen-space coordinates (signed24, scale 1/256 px) & inverse depth
    output reg                out_valid,
    input  wire               out_ready,
    output reg  signed [23:0] sx_q8,
    output reg  signed [23:0] sy_q8,
    output reg  [15:0]        inv_z_q,
    output reg                div_zero_err
);

    localparam [2:0] S_IDLE = 3'd0;
    localparam [1:0] S_DIV  = 2'd1;
    localparam [1:0] S_PACK = 2'd2;
    localparam [1:0] S_OUT  = 2'd3;

    // f * 256 = 160 * 256 = 40960
    localparam [16:0] F_Q8 = FOCAL_PIXELS * 256;
    // Screen center in Q8: (160*256, 120*256)
    localparam signed [40:0] CX_CENTER_Q8 = 41'sd40960;
    localparam signed [40:0] CY_CENTER_Q8 = 41'sd30720;
    // 65535 * 4096 = 268431360 (28 bits)
    localparam [39:0] Q_NUM_CONST = 40'd65535 * D_NEAR;

    localparam signed [40:0] S24_MAX =  41'sd8388607;
    localparam signed [40:0] S24_MIN = -41'sd8388608;

    localparam [2:0] S_PREP=3'd4,S_SIGN=3'd5;
    reg [2:0]  state;
    reg [23:0] abs_x_r,abs_y_r;
    reg [5:0]  div_cnt;

    reg        sign_x, sign_y;
    reg [24:0] den_d;

    // 40-bit restoring dividers for X, Y, and Q
    reg [24:0] rem_x,rem_y,rem_q;
    reg [39:0] num_x, quot_x, num_y, quot_y, num_q, quot_q;

    assign in_ready = (state == S_IDLE);

    // Input absolute values
    wire signed [24:0] d_in   = -{{1{cz[23]}}, cz};
    wire               d_bad  = (d_in <= 25'sd0);
    wire [24:0]        d_abs  = d_bad ? 25'd1 : d_in[24:0];

    wire [23:0]        x_abs  = cx[23] ? (~cx + 24'd1) : cx;
    wire [23:0]        y_abs  = cy[23] ? (~cy + 24'd1) : cy;

    // 24-bit * 16-bit = 40-bit unsigned numerators
    wire [39:0]        x_num0 = abs_x_r * F_Q8;
    wire [39:0]        y_num0 = abs_y_r * F_Q8;

    // Combinational divider step signals
    wire [25:0] den_ext = {1'b0, den_d};

    wire [25:0] rx_sh = {rem_x, num_x[39]};
    wire [26:0] diff_x={1'b0,rx_sh}-{1'b0,den_ext};
    wire gx=!diff_x[26];

    wire [25:0] ry_sh = {rem_y, num_y[39]};
    wire [26:0] diff_y={1'b0,ry_sh}-{1'b0,den_ext};
    wire gy=!diff_y[26];

    wire [25:0] rq_sh = {rem_q, num_q[39]};
    wire [26:0] diff_q={1'b0,rq_sh}-{1'b0,den_ext};
    wire gq=!diff_q[26];

    // Final signed screen coordinate assembly
    reg signed [40:0] qx_signed,qy_signed;

    wire signed [40:0] sx_full = CX_CENTER_Q8 + qx_signed;
    wire signed [40:0] sy_full = CY_CENTER_Q8 - qy_signed; // Screen Y points down

    wire signed [23:0] sx_sat = (sx_full > S24_MAX) ?  24'sd8388607 :
                                (sx_full < S24_MIN) ? -24'sd8388608 :
                                sx_full[23:0];
    wire signed [23:0] sy_sat = (sy_full > S24_MAX) ?  24'sd8388607 :
                                (sy_full < S24_MIN) ? -24'sd8388608 :
                                sy_full[23:0];

    wire [15:0] q_sat = (quot_q > 40'd65535) ? 16'd65535 : quot_q[15:0];

    always @(posedge clk_sys) begin
        if (rst) begin
            state        <= S_IDLE;
            out_valid    <= 1'b0;
            sx_q8        <= 24'sd0;
            sy_q8        <= 24'sd0;
            inv_z_q      <= 16'd0;
            div_zero_err <= 1'b0;
            div_cnt      <= 6'd0;
            abs_x_r<=0;abs_y_r<=0;qx_signed<=0;qy_signed<=0;
            sign_x       <= 1'b0;
            sign_y       <= 1'b0;
            den_d        <= 25'd1;
            rem_x <= 40'd0; num_x <= 40'd0; quot_x <= 40'd0;
            rem_y <= 40'd0; num_y <= 40'd0; quot_y <= 40'd0;
            rem_q <= 40'd0; num_q <= 40'd0; quot_q <= 40'd0;
        end else begin
            case (state)
                S_IDLE: begin
                    out_valid <= 1'b0;
                    if (in_valid) begin
                        div_zero_err <= d_bad;
                        if (d_bad) begin
                            sx_q8     <= 24'sd40960; // center fallback
                            sy_q8     <= 24'sd30720;
                            inv_z_q   <= 16'd0;
                            out_valid <= 1'b1;
                            state     <= S_OUT;
                        end else begin
                            sign_x  <= cx[23];
                            sign_y  <= cy[23];
                            den_d   <= d_abs;
                            abs_x_r<=x_abs;abs_y_r<=y_abs;
                            state<=S_PREP;
                        end
                    end
                end

                S_PREP:begin
                    rem_x<=0;num_x<=x_num0;quot_x<=0;
                    rem_y<=0;num_y<=y_num0;quot_y<=0;
                    rem_q<=0;num_q<=Q_NUM_CONST;quot_q<=0;div_cnt<=0;state<=S_DIV;
                end
                S_DIV: begin
                    rem_x  <= gx ? diff_x[24:0] : rx_sh[24:0];
                    quot_x <= {quot_x[38:0], gx};
                    num_x  <= {num_x[38:0], 1'b0};

                    rem_y  <= gy ? diff_y[24:0] : ry_sh[24:0];
                    quot_y <= {quot_y[38:0], gy};
                    num_y  <= {num_y[38:0], 1'b0};

                    rem_q  <= gq ? diff_q[24:0] : rq_sh[24:0];
                    quot_q <= {quot_q[38:0], gq};
                    num_q  <= {num_q[38:0], 1'b0};

                    if (div_cnt == 6'd39) begin
                        state <= S_SIGN;
                    end else begin
                        div_cnt <= div_cnt + 6'd1;
                    end
                end

                S_SIGN:begin
                    qx_signed<=sign_x?-$signed({1'b0,quot_x}):$signed({1'b0,quot_x});
                    qy_signed<=sign_y?-$signed({1'b0,quot_y}):$signed({1'b0,quot_y});state<=S_PACK;
                end
                S_PACK: begin
                    sx_q8     <= sx_sat;
                    sy_q8     <= sy_sat;
                    inv_z_q   <= q_sat;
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
