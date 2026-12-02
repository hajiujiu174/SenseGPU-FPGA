`timescale 1ns/1ps
module fixed_sqrt (
    input wire clk_sys, rst,
    input wire in_valid,
    output wire in_ready,
    input wire [31:0] radicand,
    output reg out_valid,
    input wire out_ready,
    output reg [15:0] root
);
    reg active;
    reg [3:0] iteration;
    reg [31:0] bits_left;
    reg [17:0] remainder;
    wire [17:0] joined = {remainder[15:0], bits_left[31:30]};
    wire [17:0] trial = {root, 2'b01};
    wire accept = joined >= trial;
    assign in_ready = !active && !out_valid;

    always @(posedge clk_sys) begin
        if (rst) begin
            active <= 0;
            iteration <= 0;
            root <= 0;
            bits_left <= 0;
            remainder <= 0;
            out_valid <= 0;
        end else begin
            if (out_valid && out_ready) out_valid <= 0;
            if (in_valid && in_ready) begin
                active <= 1;
                iteration <= 0;
                root <= 0;
                bits_left <= radicand;
                remainder <= 0;
            end else if (active) begin
                root <= {root[14:0], accept};
                remainder <= accept ? joined - trial : joined;
                bits_left <= {bits_left[29:0], 2'b00};
                if (iteration == 15) begin
                    active <= 0;
                    out_valid <= 1;
                end else iteration <= iteration + 1'b1;
            end
        end
    end
endmodule
