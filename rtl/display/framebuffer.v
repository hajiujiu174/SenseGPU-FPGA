`timescale 1ns / 1ps
// ============================================================================
// Module: framebuffer
// Description:
//   Dual-page 320x240 RGB565 simple dual-port BRAM framebuffer owned by B
//   (SenseGPU-FPGA §7.2-7.3 & adjusted division of labor).
//   - Two physical pages: page0 and page1, each 76,800 x 16-bit (150 KiB).
//   - Write port (clk_sys): writes ONLY to back_page when (wr_valid && wr_ready).
//     Backpressured automatically when swap_pending=1 so B never writes while
//     page ownership is transitioning. Out-of-range addresses (>76799) are
//     blocked and flagged on oob_err.
//   - Read port (clk_pix): reads ONLY from front_page with fixed 1-cycle
//     synchronous clk_pix read latency for C's VGA pixel_fetch.
// ============================================================================
module framebuffer (
    // Write port: System clock domain (B internal render_controller / depth_test)
    input  wire        clk_sys,
    input  wire        rst_sys,
    input  wire        back_page,     // From page_swap (0 or 1)
    input  wire        swap_pending,  // From page_swap (1 blocks writes)
    input  wire        wr_valid,
    output wire        wr_ready,
    input  wire [16:0] wr_addr,       // 0..76799
    input  wire [15:0] wr_data,       // RGB565
    output reg         oob_err,       // Pulses if wr_addr > 76799

    // Read port: Pixel clock domain (B -> C VGA pixel_fetch)
    input  wire        clk_pix,
    input  wire        front_page,    // From page_swap (0 or 1)
    input  wire [16:0] rd_addr,       // 0..76799
    output reg  [15:0] rd_data        // RGB565, 1-cycle clk_pix read latency
);

    localparam [16:0] MAX_ADDR = 17'd76799;

    // Two physical simple dual-port BRAMs (320x240x16 each)
    (* ram_style = "block" *) reg [15:0] page0 [0:76799];
    (* ram_style = "block" *) reg [15:0] page1 [0:76799];

    assign wr_ready = !swap_pending;

    wire wr_fire   = wr_valid && wr_ready;
    wire addr_ok   = (wr_addr <= MAX_ADDR);
    wire wr_en_p0  = wr_fire && addr_ok && (back_page == 1'b0);
    wire wr_en_p1  = wr_fire && addr_ok && (back_page == 1'b1);

    // System clock write port
    always @(posedge clk_sys) begin
        if (rst_sys) begin
            oob_err <= 1'b0;
        end else begin
            oob_err <= wr_fire && !addr_ok;
            if (wr_en_p0) begin
                page0[wr_addr] <= wr_data;
            end
            if (wr_en_p1) begin
                page1[wr_addr] <= wr_data;
            end
        end
    end

    // Pixel clock read port (fixed 1-cycle synchronous read latency)
    wire [16:0] safe_rd_addr = (rd_addr <= MAX_ADDR) ? rd_addr : 17'd0;
    reg  [15:0] rd_p0, rd_p1;
    reg         front_page_d1;

    always @(posedge clk_pix) begin
        rd_p0         <= page0[safe_rd_addr];
        rd_p1         <= page1[safe_rd_addr];
        front_page_d1 <= front_page;
    end

    always @(*) begin
        rd_data = front_page_d1 ? rd_p1 : rd_p0;
    end

endmodule
