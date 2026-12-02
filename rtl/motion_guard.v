`timescale 1ns/1ps
module motion_guard #(
    parameter integer STABLE_SAMPLES = 50,
    parameter integer MAX_DELTA = 164,
    parameter integer MIN_NORM_SQ = 13_593_641,
    parameter integer MAX_NORM_SQ = 20_300_472
)(
    input wire clk_sys, rst, clear, sample,
    input wire signed [15:0] x, y, z,
    output reg stable
);
    reg primed;
    reg signed [15:0] previous_x, previous_y, previous_z;
    reg [31:0] consecutive;
    // Stage squaring explicitly before summing to keep multiplier paths short.
    reg [30:0] x_sq, y_sq, z_sq;
    reg delta_ok, check_sample;
    wire signed [16:0] dx = $signed(x) - $signed(previous_x);
    wire signed [16:0] dy = $signed(y) - $signed(previous_y);
    wire signed [16:0] dz = $signed(z) - $signed(previous_z);
    wire [32:0] norm_sq = {2'b0,x_sq} + {2'b0,y_sq} + {2'b0,z_sq};

    always @(posedge clk_sys) begin
        if (rst || clear) begin
            primed <= 0;
            stable <= 0;
            consecutive <= 0;
            previous_x <= 0; previous_y <= 0; previous_z <= 0;
            x_sq <= 0; y_sq <= 0; z_sq <= 0;
            delta_ok <= 0;
            check_sample <= 0;
        end else begin
            check_sample <= sample;
            if (sample) begin
                x_sq <= x*x; y_sq <= y*y; z_sq <= z*z;
                delta_ok <= !primed || (dx <= MAX_DELTA && dx >= -MAX_DELTA &&
                    dy <= MAX_DELTA && dy >= -MAX_DELTA && dz <= MAX_DELTA && dz >= -MAX_DELTA);
                primed <= 1;
                previous_x <= x; previous_y <= y; previous_z <= z;
            end
            if (check_sample) begin
                if (!delta_ok || norm_sq < MIN_NORM_SQ || norm_sq > MAX_NORM_SQ) begin
                    consecutive <= 0;
                    stable <= 0;
                end else if (!stable) begin
                    if (consecutive == STABLE_SAMPLES-1) stable <= 1;
                    else consecutive <= consecutive + 1'b1;
                end
            end
        end
    end
endmodule
