`timescale 1ns/1ps
module cordic #(parameter integer OUTPUT_PIPELINE=0)(
    input wire clk_sys, rst,
    input wire in_valid,
    output wire in_ready,
    input wire rotate,
    input wire signed [16:0] x, y,
    input wire signed [15:0] angle,
    output reg out_valid,
    input wire out_ready,
    output reg signed [15:0] atan_angle,
    output reg signed [17:0] cos_value, sin_value,
    output reg error
);
    // Internal coordinates carry twelve additional fractional bits.
    reg signed [32:0] vx, vy;
    reg signed [25:0] vz;
    reg [4:0] iteration;
    reg active, rotation, final_pending;
    wire signed [32:0] vx_in = {{4{x[16]}}, x, 12'b0};
    wire signed [32:0] vy_in = {{4{y[16]}}, y, 12'b0};
    wire signed [25:0] angle_in = {{2{angle[15]}}, angle, 8'b0};
    wire signed [32:0] dx = vx >>> iteration;
    wire signed [32:0] dy = vy >>> iteration;
    wire positive = rotation ? vz >= 0 : vy >= 0;
    wire signed [32:0] next_x = (positive == rotation) ? vx - dy : vx + dy;
    wire signed [32:0] next_y = (positive == rotation) ? vy + dx : vy - dx;
    wire signed [25:0] next_z = (positive == rotation) ?
        vz - atan_step(iteration) : vz + atan_step(iteration);

    assign in_ready = !active && !out_valid && !final_pending;

    function signed [25:0] atan_step;
        input [4:0] n;
        begin
            case (n)
            0: atan_step = 26'sd1474560;
            1: atan_step = 26'sd870484;
            2: atan_step = 26'sd459940;
            3: atan_step = 26'sd233473;
            4: atan_step = 26'sd117189;
            5: atan_step = 26'sd58652;
            6: atan_step = 26'sd29333;
            7: atan_step = 26'sd14667;
            8: atan_step = 26'sd7334;
            9: atan_step = 26'sd3667;
            10: atan_step = 26'sd1833;
            11: atan_step = 26'sd917;
            12: atan_step = 26'sd458;
            13: atan_step = 26'sd229;
            14: atan_step = 26'sd115;
            15: atan_step = 26'sd57;
            16: atan_step = 26'sd29;
            17: atan_step = 26'sd14;
            18: atan_step = 26'sd7;
            19: atan_step = 26'sd4;
                default: atan_step = 0;
            endcase
        end
    endfunction

    function signed [32:0] round8;
        input signed [32:0] value;
        begin round8 = (value + (value < 0 ? 29'sd127 : 29'sd128)) >>> 8; end
    endfunction

    always @(posedge clk_sys) begin
        if (rst) begin
            vx <= 0;
            vy <= 0;
            vz <= 0;
            iteration <= 0;
            active <= 0;
            rotation <= 0;
            final_pending <= 0;
            out_valid <= 0;
            atan_angle <= 0;
            cos_value <= 0;
            sin_value <= 0;
            error <= 0;
        end else begin
            if (out_valid && out_ready) out_valid <= 0;
            if(final_pending)begin
                final_pending<=0;out_valid<=1;
                if(rotation)begin
                    cos_value<=((vx+(vx<0?33'sd2047:33'sd2048))>>>12);
                    sin_value<=((vy+(vy<0?33'sd2047:33'sd2048))>>>12);atan_angle<=0;
                end else begin
                    atan_angle<=round8({{3{vz[25]}},vz});cos_value<=0;sin_value<=0;
                end
            end else if (in_valid && in_ready) begin
                error <= 0;
                iteration <= 0;
                rotation <= rotate;
                if ((!rotate && x == 0 && y == 0) ||
                    (rotate && (angle > 16'sd23040 || angle < -16'sd23040))) begin
                    error <= 1;
                    out_valid <= 1;
                    atan_angle <= 0;
                    cos_value <= 0;
                    sin_value <= 0;
                end else begin
                    active <= 1;
                    if (rotate) begin
                        vy <= 0;
                        if (angle > 16'sd11520) begin
                            vx <= -33'sd163008219;
                            vz <= angle_in - 26'sd5898240;
                        end else if (angle < -16'sd11520) begin
                            vx <= -33'sd163008219;
                            vz <= angle_in + 26'sd5898240;
                        end else begin
                            vx <= 33'sd163008219;
                            vz <= angle_in;
                        end
                    end else if (x < 0) begin
                        vx <= -vx_in;
                        vy <= -vy_in;
                        vz <= y < 0 ? -26'sd5898240 : 26'sd5898240;
                    end else begin
                        vx <= vx_in;
                        vy <= vy_in;
                        vz <= 0;
                    end
                end
            end else if (active) begin
                vx <= next_x;
                vy <= next_y;
                vz <= next_z;
                if (iteration == 19) begin
                    active <= 0;
                    if(OUTPUT_PIPELINE)final_pending<=1;
                    else begin
                     out_valid <= 1;
                     if (rotation) begin
                        cos_value <= ((next_x + (next_x < 0 ? 33'sd2047 : 33'sd2048)) >>> 12);
                        sin_value <= ((next_y + (next_y < 0 ? 33'sd2047 : 33'sd2048)) >>> 12);
                        atan_angle <= 0;
                     end else begin
                        atan_angle <= round8({{3{next_z[25]}}, next_z});
                        cos_value <= 0;
                        sin_value <= 0;
                     end
                    end
                end else iteration <= iteration + 1'b1;
            end
        end
    end
endmodule
