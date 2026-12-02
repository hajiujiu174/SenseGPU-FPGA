`timescale 1ns/1ps
module vga_timing (
    input wire clk_pix, rst_pix,
    output reg [9:0] x, y,
    output wire de, hs, vs, vblank_start
);
    always @(posedge clk_pix) begin
        if (rst_pix) begin x <= 0; y <= 0; end
        else if (x == 799) begin
            x <= 0;
            if (y == 524) y <= 0; else y <= y + 1'b1;
        end else x <= x + 1'b1;
    end
    assign de = x < 640 && y < 480;
    assign hs = !(x >= 656 && x < 752);
    assign vs = !(y >= 490 && y < 492);
    assign vblank_start = x == 0 && y == 480 && !rst_pix;
endmodule
