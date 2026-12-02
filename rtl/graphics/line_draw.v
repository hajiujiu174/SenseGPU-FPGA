`timescale 1ns / 1ps
// ============================================================================
// Module: line_draw
// Description:
//   8-octant Bresenham 2D line rasterizer for 320x240 framebuffer.
//   Follows SenseGPU-FPGA §8.1 valid/ready stream handshake:
//     - Input line endpoints are accepted when (in_valid && in_ready).
//     - Output pixels are transferred when (pix_valid && pix_ready).
//     - When (pix_valid && !pix_ready), all output signals hold strictly stable.
//     - Address mapping: pix_addr = pix_y * 320 + pix_x (0..76799).
//     - done pulses high for 1 cycle on the cycle the final pixel is accepted.
// ============================================================================
module line_draw (
    input  wire        clk_sys,
    input  wire        rst,

    // Line endpoint input stream (screen space: x in 0..319, y in 0..239)
    input  wire        in_valid,
    output wire        in_ready,
    input  wire [8:0]  x0,
    input  wire [7:0]  y0,
    input  wire [8:0]  x1,
    input  wire [7:0]  y1,
    input  wire [15:0] color,

    // Pixel write output stream to framebuffer
    output reg         pix_valid,
    input  wire        pix_ready,
    output reg  [8:0]  pix_x,
    output reg  [7:0]  pix_y,
    output wire [16:0] pix_addr,
    output reg  [15:0] pix_color,

    // Status
    output wire        busy,
    output reg         done
);

    localparam [0:0] S_IDLE = 1'b0;
    localparam [0:0] S_DRAW = 1'b1;

    reg state;

    reg [8:0] end_x;
    reg [7:0] end_y;

    reg signed [10:0] dx;   //  abs(x1 - x0), range 0..319
    reg signed [10:0] dy;   // -abs(y1 - y0), range -239..0
    reg signed [1:0]  sx;   // +1 or -1
    reg signed [1:0]  sy;   // +1 or -1
    reg signed [11:0] err;  // Bresenham error accumulator

    assign in_ready = (state == S_IDLE);
    assign busy     = (state == S_DRAW);

    // y * 320 + x = (y << 8) + (y << 6) + x, range 0..76799
    assign pix_addr = ({1'b0, pix_y, 8'd0}) + ({3'b0, pix_y, 6'd0}) + {8'd0, pix_x};

    // Combinational setup for new line
    wire [8:0] abs_dx = (x1 >= x0) ? (x1 - x0) : (x0 - x1);
    wire [7:0] abs_dy = (y1 >= y0) ? (y1 - y0) : (y0 - y1);

    wire signed [10:0] dx_init  = {2'b00, abs_dx};
    wire signed [10:0] dy_init  = -$signed({3'b000, abs_dy});
    wire signed [1:0]  sx_init  = (x0 <= x1) ? 2'sd1 : -2'sd1;
    wire signed [1:0]  sy_init  = (y0 <= y1) ? 2'sd1 : -2'sd1;
    wire signed [11:0] err_init = dx_init + dy_init;

    // Combinational step calculation for Bresenham iteration
    wire signed [12:0] e2     = {err, 1'b0}; // 2 * err
    wire               step_x = (e2 >= dy);
    wire               step_y = (e2 <= dx);

    wire signed [11:0] err_after_x = step_x ? (err + dy) : err;
    wire signed [11:0] err_next    = step_y ? (err_after_x + dx) : err_after_x;

    wire [8:0] next_x = step_x ? (sx[1] ? (pix_x - 9'd1) : (pix_x + 9'd1)) : pix_x;
    wire [7:0] next_y = step_y ? (sy[1] ? (pix_y - 8'd1) : (pix_y + 8'd1)) : pix_y;

    wire is_last_pixel = (pix_x == end_x) && (pix_y == end_y);

    always @(posedge clk_sys) begin
        if (rst) begin
            state     <= S_IDLE;
            pix_valid <= 1'b0;
            pix_x     <= 9'd0;
            pix_y     <= 8'd0;
            pix_color <= 16'd0;
            end_x     <= 9'd0;
            end_y     <= 8'd0;
            dx        <= 11'sd0;
            dy        <= 11'sd0;
            sx        <= 2'sd1;
            sy        <= 2'sd1;
            err       <= 12'sd0;
            done      <= 1'b0;
        end else begin
            done <= 1'b0;

            case (state)
                S_IDLE: begin
                    pix_valid <= 1'b0;
                    if (in_valid) begin
                        state     <= S_DRAW;
                        pix_valid <= 1'b1;
                        pix_x     <= x0;
                        pix_y     <= y0;
                        pix_color <= color;
                        end_x     <= x1;
                        end_y     <= y1;
                        dx        <= dx_init;
                        dy        <= dy_init;
                        sx        <= sx_init;
                        sy        <= sy_init;
                        err       <= err_init;
                    end
                end

                S_DRAW: begin
                    if (pix_valid && pix_ready) begin
                        if (is_last_pixel) begin
                            pix_valid <= 1'b0;
                            state     <= S_IDLE;
                            done      <= 1'b1;
                        end else begin
                            pix_x <= next_x;
                            pix_y <= next_y;
                            err   <= err_next;
                        end
                    end
                    // When !pix_ready, hold all registers unchanged.
                end

                default: begin
                    state     <= S_IDLE;
                    pix_valid <= 1'b0;
                end
            endcase
        end
    end

endmodule
