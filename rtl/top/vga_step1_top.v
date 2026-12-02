`timescale 1ns/1ps
module vga_step1_top (
    input wire CLK100MHZ, CPU_RESETN,
    output reg [3:0] VGA_R, VGA_G, VGA_B,
    output reg VGA_HS, VGA_VS,
    output wire [2:0] LED
);
    wire clk_sys, clk_pix, locked, rst, rst_pix;
    clock_reset u_clock(.clk100(CLK100MHZ), .reset_n(CPU_RESETN),
        .clk_sys(clk_sys), .clk_pix(clk_pix), .locked(locked), .rst(rst), .rst_pix(rst_pix));
    wire [9:0] x,y;
    wire de,hs,vs,vblank_start;
    vga_timing u_timing(.clk_pix(clk_pix),.rst_pix(rst_pix),.x(x),.y(y),
        .de(de),.hs(hs),.vs(vs),.vblank_start(vblank_start));
    reg [11:0] color;
    always @* begin
        case (x / 80)
            0: color=12'hfff; 1: color=12'hff0;
            2: color=12'h0ff; 3: color=12'h0f0;
            4: color=12'hf0f; 5: color=12'hf00;
            6: color=12'h00f; default: color=12'h000;
        endcase
    end
    // Register RGB and both sync signals together: one pixel of latency.
    always @(posedge clk_pix) begin
        if (rst_pix) begin
            {VGA_R,VGA_G,VGA_B} <= 0; VGA_HS <= 1; VGA_VS <= 1;
        end else begin
            {VGA_R,VGA_G,VGA_B} <= de ? color : 12'h000;
            VGA_HS <= hs; VGA_VS <= vs;
        end
    end
    reg [25:0] heartbeat=0;
    always @(posedge clk_sys)
        if (rst) heartbeat <= 0; else heartbeat <= heartbeat + 1'b1;
    assign LED = {heartbeat[25],!rst,locked};
endmodule
