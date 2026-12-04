`timescale 1ns/1ps
module clock_reset (
    input wire clk100, reset_n,
    output wire clk_sys, clk_pix, locked,
    output wire rst, rst_pix,
    output wire clk_eth, rst_eth
);
    wire clk_in, feedback, feedback_buf, pixel_raw, ethernet_raw;
    IBUF input_buffer(.I(clk100), .O(clk_in));
    BUFG system_buffer(.I(clk_in), .O(clk_sys));
    BUFG feedback_buffer(.I(feedback), .O(feedback_buf));
    BUFG pixel_buffer(.I(pixel_raw), .O(clk_pix));
    BUFG ethernet_buffer(.I(ethernet_raw), .O(clk_eth));
    MMCME2_BASE #(
        .CLKIN1_PERIOD(10.0), .CLKFBOUT_MULT_F(8.0),
        .DIVCLK_DIVIDE(1), .CLKOUT0_DIVIDE_F(32.0), .CLKOUT1_DIVIDE(16),
        .STARTUP_WAIT("FALSE")
    ) mmcm (
        .CLKIN1(clk_sys), .CLKFBIN(feedback_buf), .CLKFBOUT(feedback),
        .CLKOUT0(pixel_raw), .CLKOUT1(ethernet_raw), .LOCKED(locked), .RST(!reset_n), .PWRDWN(1'b0)
    );
    wire reset_all = !reset_n || !locked;
    (* ASYNC_REG = "TRUE" *) reg [2:0] sys_release = 3'b111;
    (* ASYNC_REG = "TRUE" *) reg [2:0] pix_release = 3'b111;
    (* ASYNC_REG = "TRUE" *) reg [2:0] eth_release = 3'b111;
    always @(posedge clk_sys or posedge reset_all)
        if (reset_all) sys_release <= 3'b111;
        else sys_release <= {sys_release[1:0],1'b0};
    always @(posedge clk_pix or posedge reset_all)
        if (reset_all) pix_release <= 3'b111;
        else pix_release <= {pix_release[1:0],1'b0};
    assign rst = sys_release[2];
    assign rst_pix = pix_release[2];
    always @(posedge clk_eth or posedge reset_all)
        if (reset_all) eth_release <= 3'b111;
        else eth_release <= {eth_release[1:0],1'b0};
    assign rst_eth = eth_release[2];
endmodule
