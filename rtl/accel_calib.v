`timescale 1ns/1ps
module accel_calib #(
    // Signed source indices: +/-1 = sensor X, +/-2 = Y, +/-3 = Z.
    parameter integer MAP_X = -2, MAP_Y = -1, MAP_Z = -3,
    parameter integer CAL_SAMPLES = 100
)(
    input wire clk_sys, rst, sample, sensor_valid, calibrate,
    input wire signed [15:0] raw_x, raw_y, raw_z,
    output reg update, busy, calibrated, calibration_done, calibration_error,
    output reg signed [15:0] x, y, z
);
    function signed [16:0] map_axis;
        input integer axis;
        input signed [15:0] sx, sy, sz;
        reg signed [16:0] selected;
        begin
            case (axis)
                1, -1: selected = sx;
                2, -2: selected = sy;
                default: selected = sz;
            endcase
            map_axis = axis < 0 ? -selected : selected;
        end
    endfunction
    function signed [15:0] sat_rounded;
        input signed [31:0] scaled;
        reg signed [20:0] whole;
        begin
            whole = scaled >>> 12;
            if (scaled[11:0] > 12'd2048 || (!scaled[31] && scaled[11:0] == 12'd2048))
                whole = whole + 1'b1;
            if (whole > 32767) sat_rounded = 32767;
            else if (whole < -32768) sat_rounded = -32768;
            else sat_rounded = whole[15:0];
        end
    endfunction

    reg mapped_sample, difference_valid, product_valid;
    reg signed [16:0] mx, my, mz;
    reg signed [17:0] corrected_x, corrected_y, corrected_z;
    reg signed [31:0] product_x, product_y, product_z;
    reg signed [16:0] bx, by, bz, first_x, first_y, first_z;
    localparam integer MEAN_BITS = $clog2(101*CAL_SAMPLES+1);
    localparam integer REM_BITS = $clog2(CAL_SAMPLES+1);
    reg signed [MEAN_BITS:0] sum_x, sum_y, sum_z;
    reg [31:0] count;
    wire signed [MEAN_BITS:0] total_x = sum_x + mx;
    wire signed [MEAN_BITS:0] total_y = sum_y + my;
    wire signed [MEAN_BITS:0] total_z = sum_z + mz - 32'sd1000;
    wire signed [17:0] dx = $signed(mx) - $signed(first_x);
    wire signed [17:0] dy = $signed(my) - $signed(first_y);
    wire signed [17:0] dz = $signed(mz) - $signed(first_z);
    wire upright = mx >= -100 && mx <= 100 && my >= -100 && my <= 100 && mz >= 900 && mz <= 1100;
    wire still = count == 0 || (dx >= -32 && dx <= 32 && dy >= -32 && dy <= 32 &&
                               dz >= -32 && dz <= 32);
    reg dividing;
    reg [MEAN_BITS-1:0] dividends [0:2];
    reg [REM_BITS-1:0] remainders [0:2];
    reg [2:0] negative;
    wire [REM_BITS:0] trial [0:2];
    wire [MEAN_BITS-1:0] quotient_next [0:2];
    genvar axis_index;

    // Restoring division of the rounded magnitude, one bit per clock.
    generate
        for (axis_index=0; axis_index<3; axis_index=axis_index+1) begin : mean_axis
            assign trial[axis_index] = {remainders[axis_index],dividends[axis_index][MEAN_BITS-1]};
            assign quotient_next[axis_index] = {dividends[axis_index][MEAN_BITS-2:0],
                                              trial[axis_index] >= CAL_SAMPLES};
        end
    endgenerate

    function [MEAN_BITS-1:0] rounded_magnitude;
        input signed [31:0] total;
        reg signed [31:0] magnitude;
        begin
            magnitude = (total < 0 ? -total : total) + CAL_SAMPLES/2;
            rounded_magnitude = magnitude[MEAN_BITS-1:0];
        end
    endfunction

    function signed [16:0] signed_mean;
        input [MEAN_BITS-1:0] quotient;
        input sign_bit;
        reg signed [16:0] extended_quotient;
        begin
            extended_quotient = $signed({1'b0,quotient});
            signed_mean = sign_bit ? -extended_quotient : extended_quotient;
        end
    endfunction
    integer i;

    always @(posedge clk_sys) begin
        if (rst || !sensor_valid || calibrate) begin
            mapped_sample <= 0;
            mx <= 0; my <= 0; mz <= 0;
            difference_valid <= 0;
            corrected_x <= 0; corrected_y <= 0; corrected_z <= 0;
            product_valid <= 0;
            product_x <= 0; product_y <= 0; product_z <= 0;
            x <= 0; y <= 0; z <= 0;
            update <= 0;
        end else begin
            mapped_sample <= sample;
            if (sample) begin
                mx <= map_axis(MAP_X,raw_x,raw_y,raw_z);
                my <= map_axis(MAP_Y,raw_x,raw_y,raw_z);
                mz <= map_axis(MAP_Z,raw_x,raw_y,raw_z);
            end
            difference_valid <= mapped_sample && !busy;
            if (mapped_sample && !busy) begin
                corrected_x <= mx - bx;
                corrected_y <= my - by;
                corrected_z <= mz - bz;
            end
            product_valid <= difference_valid;
            if (difference_valid) begin
                // Nominal 1 mg/count. A constant multiply gives 4096 units/g.
                product_x <= corrected_x * 32'sd16777;
                product_y <= corrected_y * 32'sd16777;
                product_z <= corrected_z * 32'sd16777;
            end
            update <= product_valid;
            if (product_valid) begin
                x <= sat_rounded(product_x);
                y <= sat_rounded(product_y);
                z <= sat_rounded(product_z);
            end
        end
    end

    always @(posedge clk_sys) begin
        if (rst) begin
            bx <= 0; by <= 0; bz <= 0;
            first_x <= 0; first_y <= 0; first_z <= 0;
            sum_x <= 0; sum_y <= 0; sum_z <= 0;
            count <= 0;
            dividing <= 0;
            negative <= 0;
            for (i=0; i<3; i=i+1) begin
                dividends[i] <= 0;
                remainders[i] <= 0;
            end
            busy <= 0;
            calibrated <= 0;
            calibration_done <= 0;
            calibration_error <= 0;
        end else begin
            calibration_done <= 0;
            calibration_error <= 0;
            if (calibrate && !busy) begin
                if (!sensor_valid) calibration_error <= 1;
                else begin
                    busy <= 1;
                    count <= 0;
                    sum_x <= 0; sum_y <= 0; sum_z <= 0;
                end
            end else if (!sensor_valid) begin
                if (busy) calibration_error <= 1;
                busy <= 0;
                dividing <= 0;
            end else if (dividing) begin
                for (i=0; i<3; i=i+1) begin
                    dividends[i] <= quotient_next[i];
                    remainders[i] <= trial[i] >= CAL_SAMPLES ?
                                     trial[i] - CAL_SAMPLES : trial[i];
                end
                if (count == MEAN_BITS-1) begin
                    bx <= signed_mean(quotient_next[0],negative[0]);
                    by <= signed_mean(quotient_next[1],negative[1]);
                    bz <= signed_mean(quotient_next[2],negative[2]);
                    dividing <= 0;
                    busy <= 0;
                    calibrated <= 1;
                    calibration_done <= 1;
                end else count <= count + 1'b1;
            end else if (mapped_sample && busy) begin
                if (!upright || !still) begin
                    busy <= 0;
                    calibration_error <= 1;
                end else if (count == CAL_SAMPLES-1) begin
                    dividends[0] <= rounded_magnitude(total_x);
                    dividends[1] <= rounded_magnitude(total_y);
                    dividends[2] <= rounded_magnitude(total_z);
                    negative <= {total_z < 0,total_y < 0,total_x < 0};
                    for (i=0; i<3; i=i+1) remainders[i] <= 0;
                    count <= 0;
                    dividing <= 1;
                end else begin
                    if (count == 0) begin
                        first_x <= mx; first_y <= my; first_z <= mz;
                    end
                    sum_x <= total_x; sum_y <= total_y; sum_z <= total_z;
                    count <= count + 1'b1;
                end
            end
        end
    end
endmodule
