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
module framebuffer #(parameter integer VGA444_ONLY=0,POSTFILTER=0)(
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
    output reg  [15:0] rd_data,       // RGB565, 1-cycle clk_pix read latency
    input wire aa_active,aa_write,input wire [16:0] aa_addr,input wire [15:0] aa_data,
    output wire [15:0] aa_read_data
);

    localparam [16:0] MAX_ADDR = 17'd76799;

    wire use_aa=(POSTFILTER!=0) && aa_active;
    assign wr_ready = !swap_pending && !use_aa;

    wire wr_fire   = wr_valid && wr_ready;
    wire addr_ok   = (wr_addr <= MAX_ADDR);
    wire wr_en_p0  = wr_fire && addr_ok && (back_page == 1'b0);
    wire wr_en_p1  = wr_fire && addr_ok && (back_page == 1'b1);

    // Shared range check and ownership guard.
    always @(posedge clk_sys) begin
        if (rst_sys) begin
            oob_err <= 1'b0;
        end else begin
            oob_err <= wr_fire && !addr_ok;
        end
    end

    // Pixel clock read port (fixed 1-cycle synchronous read latency)
    wire [16:0] safe_rd_addr = (rd_addr <= MAX_ADDR) ? rd_addr : 17'd0;
    generate if(!VGA444_ONLY)begin: rgb565
    assign aa_read_data=0;
    (* ram_style = "block" *) reg [15:0] page0 [0:76799];
    (* ram_style = "block" *) reg [15:0] page1 [0:76799];
    always @(posedge clk_sys)if(!rst_sys)begin
        if(wr_en_p0)page0[wr_addr]<=wr_data;
        if(wr_en_p1)page1[wr_addr]<=wr_data;
    end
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
    end else begin: vga444
    // The Nexys VGA DAC uses R[15:12], G[10:7], B[4:1]. Store these exact
    // physical color bits in separate deep planes, freeing BRAM for depth.
    wire [3:0] rr0,gg0,bb0,rr1,gg1,bb1;reg page_d;
    wire [3:0] ra0,ga0,ba0,ra1,ga1,ba1;
    wire [16:0] port_addr=use_aa?aa_addr:wr_addr;
    wire [15:0] port_data=use_aa?aa_data:wr_data;
    wire write0=!rst_sys && (use_aa?(aa_write&&!back_page):wr_en_p0);
    wire write1=!rst_sys && (use_aa?(aa_write&&back_page):wr_en_p1);
    assign aa_read_data=back_page?{ra1,1'b0,ga1,2'b0,ba1,1'b0}:{ra0,1'b0,ga0,2'b0,ba0,1'b0};
    banked_pixel_ram #(.WRITE_READ(POSTFILTER)) r0(.wr_clk(clk_sys),.wr_enable(write0),.wr_addr(port_addr),.wr_data(port_data[15:12]),.rd_clk(clk_pix),.rd_enable(1'b1),.rd_addr(safe_rd_addr),.rd_data(rr0),.wr_read_data(ra0));
    banked_pixel_ram #(.WRITE_READ(POSTFILTER)) g0(.wr_clk(clk_sys),.wr_enable(write0),.wr_addr(port_addr),.wr_data(port_data[10:7]),.rd_clk(clk_pix),.rd_enable(1'b1),.rd_addr(safe_rd_addr),.rd_data(gg0),.wr_read_data(ga0));
    banked_pixel_ram #(.WRITE_READ(POSTFILTER)) b0(.wr_clk(clk_sys),.wr_enable(write0),.wr_addr(port_addr),.wr_data(port_data[4:1]),.rd_clk(clk_pix),.rd_enable(1'b1),.rd_addr(safe_rd_addr),.rd_data(bb0),.wr_read_data(ba0));
    banked_pixel_ram #(.WRITE_READ(POSTFILTER)) r1(.wr_clk(clk_sys),.wr_enable(write1),.wr_addr(port_addr),.wr_data(port_data[15:12]),.rd_clk(clk_pix),.rd_enable(1'b1),.rd_addr(safe_rd_addr),.rd_data(rr1),.wr_read_data(ra1));
    banked_pixel_ram #(.WRITE_READ(POSTFILTER)) g1(.wr_clk(clk_sys),.wr_enable(write1),.wr_addr(port_addr),.wr_data(port_data[10:7]),.rd_clk(clk_pix),.rd_enable(1'b1),.rd_addr(safe_rd_addr),.rd_data(gg1),.wr_read_data(ga1));
    banked_pixel_ram #(.WRITE_READ(POSTFILTER)) b1(.wr_clk(clk_sys),.wr_enable(write1),.wr_addr(port_addr),.wr_data(port_data[4:1]),.rd_clk(clk_pix),.rd_enable(1'b1),.rd_addr(safe_rd_addr),.rd_data(bb1),.wr_read_data(ba1));
    always @(posedge clk_pix)page_d<=front_page;
    always @(*)rd_data=page_d?{rr1,1'b0,gg1,2'b0,bb1,1'b0}:{rr0,1'b0,gg0,2'b0,bb0,1'b0};
    end endgenerate
endmodule
