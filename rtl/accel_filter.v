`timescale 1ns/1ps
module accel_filter #(parameter integer SHIFT=3)(
    input wire clk_sys, rst, clear, sample,
    input wire signed [15:0] x, y, z,
    output reg update,
    output wire signed [15:0] fx, fy, fz
);
    // Eight guard bits prevent integer quantization from pinning the IIR output.
    reg signed [23:0] qx, qy, qz;
    reg seeded;
    function signed [23:0] step;
        input signed [23:0] old;
        input signed [15:0] current;
        reg signed [24:0] target, delta;
        begin
            target = {current[15], current, 8'b0};
            delta = target - old;
            step = old + ((delta + (delta < 0 ? (25'sd1<<(SHIFT-1))-1 : (25'sd1<<(SHIFT-1)))) >>> SHIFT);
        end
    endfunction
    function signed [15:0] rounded;
        input signed [23:0] value;
        reg signed [24:0] adjusted;
        begin
            adjusted = $signed(value) + (value < 0 ? 25'sd127 : 25'sd128);
            rounded = adjusted >>> 8;
        end
    endfunction
    assign fx = rounded(qx);
    assign fy = rounded(qy);
    assign fz = rounded(qz);

    always @(posedge clk_sys) begin
        if (rst || clear) begin
            seeded <= 0;
            update <= 0;
            qx <= 0; qy <= 0; qz <= 0;
        end else begin
            update <= sample;
            if (sample) begin
                seeded <= 1;
                qx <= seeded ? step(qx,x) : {x,8'b0};
                qy <= seeded ? step(qy,y) : {y,8'b0};
                qz <= seeded ? step(qz,z) : {z,8'b0};
            end
        end
    end
endmodule
