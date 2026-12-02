`timescale 1ns / 1ps
// ============================================================================
// Module: page_swap
// Description:
//   Cross-clock-domain (CDC) double-buffer page swap controller owned by B
//   (SenseGPU-FPGA §7.4 & adjusted division of labor).
//   Clock domains:
//     - clk_sys (100 MHz): Renderer side (back_page ownership)
//     - clk_pix (25.175 MHz): VGA scan side (front_page ownership)
//   Protocol:
//     1. Initially front_page = 0, back_page = 1 (never equal).
//     2. When renderer finishes a complete frame (render_done_sys pulse),
//        page_swap asserts swap_pending_sys and toggles req_toggle_sys.
//     3. req_toggle_sys crosses to clk_pix via 2-FF synchronizer.
//     4. ONLY when vblank_pix is high AND a swap request is pending,
//        front_page flips and ack_toggle_pix toggles.
//     5. ack_toggle_pix crosses back to clk_sys via 2-FF synchronizer.
//     6. Upon ack edge in clk_sys, back_page flips, swap_pending_sys clears,
//        and swap_done_sys pulses for 1 cycle (safe to clear/draw next frame).
// ============================================================================
module page_swap (
    // System clock domain (100 MHz)
    input  wire        clk_sys,
    input  wire        rst_sys,
    input  wire        render_done_sys,   // 1-cycle pulse from render_controller
    output reg         back_page_sys,     // Page B writes into (0 or 1)
    output reg         swap_pending_sys,  // 1 while waiting for VBLANK swap + ack
    output reg         swap_done_sys,     // 1-cycle pulse when new back_page is ready
    output reg  [31:0] swap_count_sys,    // Total completed swaps

    // Pixel clock domain (25.175 MHz)
    input  wire        clk_pix,
    input  wire        rst_pix,
    input  wire        vblank_pix,        // Active-high vertical blanking indicator from C
    output reg         front_page_pix     // Page C reads for VGA display (0 or 1)
);

    // CDC toggle registers
    reg req_toggle_sys;
    reg ack_toggle_pix;

    // 2-FF synchronizers (keep ASYNC_REG attribute for Vivado CDC closure)
    (* ASYNC_REG = "TRUE" *) reg req_sync1_pix, req_sync2_pix;
    reg req_prev_pix;
    reg req_pending_pix;

    (* ASYNC_REG = "TRUE" *) reg ack_sync1_sys, ack_sync2_sys;
    reg ack_prev_sys;

    wire ack_edge_sys = (ack_sync2_sys != ack_prev_sys);
    wire req_edge_pix = (req_sync2_pix != req_prev_pix);

    // ------------------------------------------------------------------------
    // System Clock Domain (clk_sys)
    // ------------------------------------------------------------------------
    always @(posedge clk_sys) begin
        if (rst_sys) begin
            back_page_sys    <= 1'b1; // Distinct from initial front_page_pix = 0
            swap_pending_sys <= 1'b0;
            swap_done_sys    <= 1'b0;
            swap_count_sys   <= 32'd0;
            req_toggle_sys   <= 1'b0;
            ack_sync1_sys    <= 1'b0;
            ack_sync2_sys    <= 1'b0;
            ack_prev_sys     <= 1'b0;
        end else begin
            // 2-FF synchronizer for ack_toggle_pix
            ack_sync1_sys <= ack_toggle_pix;
            ack_sync2_sys <= ack_sync1_sys;
            ack_prev_sys  <= ack_sync2_sys;

            swap_done_sys <= 1'b0;

            if (swap_pending_sys && ack_edge_sys) begin
                // Pixel domain has switched front_page; safe to reclaim old front_page
                back_page_sys    <= ~back_page_sys;
                swap_pending_sys <= 1'b0;
                swap_done_sys    <= 1'b1;
                swap_count_sys   <= swap_count_sys + 32'd1;
            end else if (!swap_pending_sys && render_done_sys) begin
                // Launch new swap request
                swap_pending_sys <= 1'b1;
                req_toggle_sys   <= ~req_toggle_sys;
            end
        end
    end

    // ------------------------------------------------------------------------
    // Pixel Clock Domain (clk_pix)
    // ------------------------------------------------------------------------
    always @(posedge clk_pix) begin
        if (rst_pix) begin
            front_page_pix  <= 1'b0;
            ack_toggle_pix  <= 1'b0;
            req_sync1_pix   <= 1'b0;
            req_sync2_pix   <= 1'b0;
            req_prev_pix    <= 1'b0;
            req_pending_pix <= 1'b0;
        end else begin
            // 2-FF synchronizer for req_toggle_sys
            req_sync1_pix <= req_toggle_sys;
            req_sync2_pix <= req_sync1_pix;
            req_prev_pix  <= req_sync2_pix;

            if (req_edge_pix) begin
                req_pending_pix <= 1'b1;
            end

            // Switch displayed page ONLY during vertical blanking
            if ((req_pending_pix || req_edge_pix) && vblank_pix) begin
                front_page_pix  <= ~front_page_pix;
                ack_toggle_pix  <= ~ack_toggle_pix;
                req_pending_pix <= 1'b0;
            end
        end
    end

endmodule
