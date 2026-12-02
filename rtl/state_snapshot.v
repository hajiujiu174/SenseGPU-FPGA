`timescale 1ns/1ps
module state_snapshot #(
    parameter integer WIDTH = 32
)(
    input wire clk_sys, rst, capture,
    input wire [WIDTH-1:0] live,
    output reg [WIDTH-1:0] snapshot,
    output reg update
);
    always @(posedge clk_sys) begin
        if (rst) begin
            snapshot <= 0;
            update <= 0;
        end else begin
            update <= capture || snapshot != live;
            if (capture || snapshot != live) snapshot <= live;
        end
    end
endmodule
