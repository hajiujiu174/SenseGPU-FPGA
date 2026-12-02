`timescale 1ns / 1ps
// ============================================================================
// Module: rasterizer
// Description:
//   P1 triangle rasterizer with edge functions, top-left fill rule,
//   optional backface culling, degenerate triangle rejection, screen bounding
//   box clipping [0..319]x[0..239], and exact screen-space inverse-depth (q)
//   interpolation per SenseGPU-FPGA §6.3.
//   Outputs valid/ready fragment stream (addr, q, color) to depth_test.
// ============================================================================
module rasterizer (
    input  wire               clk_sys,
    input  wire               rst,

    // Triangle input stream (screen integer coords + unsigned16 inverse depth q)
    input  wire               in_valid,
    output wire               in_ready,
    input  wire               cull_backface,
    input  wire signed [10:0] x0, y0,
    input  wire [15:0]        q0,
    input  wire signed [10:0] x1, y1,
    input  wire [15:0]        q1,
    input  wire signed [10:0] x2, y2,
    input  wire [15:0]        q2,
    input  wire [15:0]        tri_color,

    // Fragment output stream to depth_test
    output reg                frag_valid,
    input  wire               frag_ready,
    output reg  [8:0]         frag_x,
    output reg  [7:0]         frag_y,
    output wire [16:0]        frag_addr,
    output reg  [15:0]        frag_q,
    output reg  [15:0]        frag_color,

    // Status
    output wire               busy,
    output reg                done
);

    localparam [2:0] S_IDLE  = 3'd0;
    localparam [2:0] S_SETUP = 3'd1;
    localparam [2:0] S_SCAN  = 3'd2;
    localparam [2:0] S_DIVQ  = 3'd3;
    localparam [2:0] S_EMIT  = 3'd4;
    localparam [2:0] S_DONE  = 3'd5;

    reg [2:0] state;

    // Oriented triangle vertices (always area2 > 0 after S_SETUP)
    reg signed [10:0] vx0, vy0, vx1, vy1, vx2, vy2;
    reg [15:0]        vq0, vq1, vq2;
    reg [15:0]        color_r;
    reg               cull_r;

    // Bounding box clamped to [0..319] x [0..239]
    reg [8:0]         bb_min_x, bb_max_x;
    reg [7:0]         bb_min_y, bb_max_y;
    reg [8:0]         cur_x;
    reg [7:0]         cur_y;

    // 2x triangle area (strictly positive > 0)
    reg [23:0]        area2_u;

    // Top-left edge biases (0 for top-left edge, -1 otherwise)
    reg signed [1:0]  bias12, bias20, bias01;

    // Restoring unsigned divider for q = (e12*q0 + e20*q1 + e01*q2) / area2_u
    // Numerator max: area2_u * 65535 (fits in 40 bits)
    reg [39:0]        div_rem;
    reg [39:0]        div_num;
    reg [15:0]        div_quot;
    reg [5:0]         div_cnt;

    assign in_ready  = (state == S_IDLE);
    assign busy      = (state != S_IDLE);
    assign frag_addr = ({1'b0, frag_y, 8'd0}) + ({3'b0, frag_y, 6'd0}) + {8'd0, frag_x};

    // Combinational edge functions at (cur_x, cur_y) — strictly signed arithmetic
    wire signed [11:0] px  = $signed({3'b000, cur_x});
    wire signed [11:0] py  = $signed({4'b0000, cur_y});
    wire signed [11:0] x0s = vx0;
    wire signed [11:0] y0s = vy0;
    wire signed [11:0] x1s = vx1;
    wire signed [11:0] y1s = vy1;
    wire signed [11:0] x2s = vx2;
    wire signed [11:0] y2s = vy2;

    wire signed [23:0] e12 = (x2s - x1s) * (py - y1s) - (y2s - y1s) * (px - x1s);
    wire signed [23:0] e20 = (x0s - x2s) * (py - y2s) - (y0s - y2s) * (px - x2s);
    wire signed [23:0] e01 = (x1s - x0s) * (py - y0s) - (y1s - y0s) * (px - x0s);

    wire signed [23:0] b12 = bias12;
    wire signed [23:0] b20 = bias20;
    wire signed [23:0] b01 = bias01;

    wire inside_tri = ((e12 + b12) >= 24'sd0) &&
                      ((e20 + b20) >= 24'sd0) &&
                      ((e01 + b01) >= 24'sd0);

    // Numerator for inverse-depth interpolation when inside_tri is true (all e >= 0)
    wire [39:0] q_num_sum = (e12[23:0] * vq0) + (e20[23:0] * vq1) + (e01[23:0] * vq2);

    // Restoring division step
    wire [39:0] rem_sh  = {div_rem[38:0], div_num[39]};
    wire [39:0] den_ext = {16'd0, area2_u};
    wire        div_ge  = (rem_sh >= den_ext);

    // Helper temporaries in S_SETUP
    reg signed [23:0] area_raw;
    reg signed [10:0] minx, maxx, miny, maxy;
    reg signed [10:0] sx0, sy0, sx1, sy1, sx2, sy2;
    reg [15:0]        sq0, sq1, sq2;

    // Top-left edge helper: for edge A->B with interior on positive side
    // Top edge: horizontal going right (Ay == By && Bx > Ax)
    // Left edge: going upward (By < Ay)
    function signed [1:0] edge_bias;
        input signed [10:0] ax, ay, bx, by;
        begin
            if ((ay == by && bx > ax) || (by < ay))
                edge_bias = 2'sd0;
            else
                edge_bias = -2'sd1;
        end
    endfunction

    always @(posedge clk_sys) begin
        if (rst) begin
            state      <= S_IDLE;
            frag_valid <= 1'b0;
            frag_x     <= 9'd0;
            frag_y     <= 8'd0;
            frag_q     <= 16'd0;
            frag_color <= 16'd0;
            done       <= 1'b0;
            vx0 <= 11'sd0; vy0 <= 11'sd0; vq0 <= 16'd0;
            vx1 <= 11'sd0; vy1 <= 11'sd0; vq1 <= 16'd0;
            vx2 <= 11'sd0; vy2 <= 11'sd0; vq2 <= 16'd0;
            color_r  <= 16'd0;
            cull_r   <= 1'b0;
            bb_min_x <= 9'd0; bb_max_x <= 9'd0;
            bb_min_y <= 8'd0; bb_max_y <= 8'd0;
            cur_x    <= 9'd0; cur_y    <= 8'd0;
            area2_u  <= 24'd1;
            bias12   <= 2'sd0; bias20 <= 2'sd0; bias01 <= 2'sd0;
            div_rem  <= 40'd0; div_num <= 40'd0; div_quot <= 16'd0; div_cnt <= 6'd0;
        end else begin
            done <= 1'b0;

            case (state)
                S_IDLE: begin
                    frag_valid <= 1'b0;
                    if (in_valid) begin
                        vx0     <= x0; vy0 <= y0; vq0 <= q0;
                        vx1     <= x1; vy1 <= y1; vq1 <= q1;
                        vx2     <= x2; vy2 <= y2; vq2 <= q2;
                        color_r <= tri_color;
                        cull_r  <= cull_backface;
                        state   <= S_SETUP;
                    end
                end

                S_SETUP: begin
                    area_raw = (x1s - x0s) * (y2s - y0s) - (y1s - y0s) * (x2s - x0s);

                    if (area_raw == 24'sd0 || (area_raw < 24'sd0 && cull_r)) begin
                        // Degenerate or back-facing culled triangle
                        state <= S_DONE;
                    end else begin
                        if (area_raw < 24'sd0) begin
                            // Double-sided: swap v1 and v2 so area becomes positive
                            sx0 = vx0; sy0 = vy0; sq0 = vq0;
                            sx1 = vx2; sy1 = vy2; sq1 = vq2;
                            sx2 = vx1; sy2 = vy1; sq2 = vq1;
                            area2_u <= -area_raw;
                        end else begin
                            sx0 = vx0; sy0 = vy0; sq0 = vq0;
                            sx1 = vx1; sy1 = vy1; sq1 = vq1;
                            sx2 = vx2; sy2 = vy2; sq2 = vq2;
                            area2_u <= area_raw;
                        end

                        vx0 <= sx0; vy0 <= sy0; vq0 <= sq0;
                        vx1 <= sx1; vy1 <= sy1; vq1 <= sq1;
                        vx2 <= sx2; vy2 <= sy2; vq2 <= sq2;

                        bias12 <= edge_bias(sx1, sy1, sx2, sy2);
                        bias20 <= edge_bias(sx2, sy2, sx0, sy0);
                        bias01 <= edge_bias(sx0, sy0, sx1, sy1);

                        // Compute bounding box
                        minx = sx0;
                        if (sx1 < minx) minx = sx1;
                        if (sx2 < minx) minx = sx2;
                        maxx = sx0;
                        if (sx1 > maxx) maxx = sx1;
                        if (sx2 > maxx) maxx = sx2;

                        miny = sy0;
                        if (sy1 < miny) miny = sy1;
                        if (sy2 < miny) miny = sy2;
                        maxy = sy0;
                        if (sy1 > maxy) maxy = sy1;
                        if (sy2 > maxy) maxy = sy2;

                        // Clip bounding box to [0..319] x [0..239]
                        if (maxx < 11'sd0 || minx > 11'sd319 || maxy < 11'sd0 || miny > 11'sd239) begin
                            state <= S_DONE;
                        end else begin
                            if (minx < 11'sd0)   minx = 11'sd0;
                            if (maxx > 11'sd319) maxx = 11'sd319;
                            if (miny < 11'sd0)   miny = 11'sd0;
                            if (maxy > 11'sd239) maxy = 11'sd239;

                            bb_min_x <= minx[8:0];
                            bb_max_x <= maxx[8:0];
                            bb_min_y <= miny[7:0];
                            bb_max_y <= maxy[7:0];
                            cur_x    <= minx[8:0];
                            cur_y    <= miny[7:0];
                            state    <= S_SCAN;
                        end
                    end
                end

                S_SCAN: begin
                    if (inside_tri) begin
                        div_rem  <= 40'd0;
                        div_num  <= q_num_sum;
                        div_quot <= 16'd0;
                        div_cnt  <= 6'd0;
                        state    <= S_DIVQ;
                    end else begin
                        // Advance pixel in bounding box
                        if (cur_x == bb_max_x) begin
                            if (cur_y == bb_max_y) begin
                                state <= S_DONE;
                            end else begin
                                cur_x <= bb_min_x;
                                cur_y <= cur_y + 8'd1;
                            end
                        end else begin
                            cur_x <= cur_x + 9'd1;
                        end
                    end
                end

                S_DIVQ: begin
                    if (div_ge) begin
                        div_rem  <= rem_sh - den_ext;
                        div_quot <= {div_quot[14:0], 1'b1};
                    end else begin
                        div_rem  <= rem_sh;
                        div_quot <= {div_quot[14:0], 1'b0};
                    end
                    div_num <= {div_num[38:0], 1'b0};

                    if (div_cnt == 6'd39) begin
                        frag_x     <= cur_x;
                        frag_y     <= cur_y;
                        frag_color <= color_r;
                        frag_q     <= div_ge ? {div_quot[14:0], 1'b1} : {div_quot[14:0], 1'b0};
                        frag_valid <= 1'b1;
                        state      <= S_EMIT;
                    end else begin
                        div_cnt <= div_cnt + 6'd1;
                    end
                end

                S_EMIT: begin
                    if (frag_valid && frag_ready) begin
                        frag_valid <= 1'b0;
                        if (cur_x == bb_max_x) begin
                            if (cur_y == bb_max_y) begin
                                state <= S_DONE;
                            end else begin
                                cur_x <= bb_min_x;
                                cur_y <= cur_y + 8'd1;
                                state <= S_SCAN;
                            end
                        end else begin
                            cur_x <= cur_x + 9'd1;
                            state <= S_SCAN;
                        end
                    end
                end

                S_DONE: begin
                    done  <= 1'b1;
                    state <= S_IDLE;
                end

                default: begin
                    state      <= S_IDLE;
                    frag_valid <= 1'b0;
                end
            endcase
        end
    end

endmodule
