`timescale 1ns / 1ps
// ============================================================================
// Testbench: tb_page_swap
// Verifies CDC double-buffer page swap across asynchronous clocks:
//   - clk_sys = 100 MHz (10 ns period)
//   - clk_pix = ~25.175 MHz (39.72 ns period)
// Checks:
//   1. Initial state: front_page_pix=0, back_page_sys=1 (disjoint).
//   2. Unfinished frame (no render_done_sys): vblank_pix does NOT change front_page.
//   3. Active display (vblank_pix=0): render_done_sys sets swap_pending_sys=1,
//      front_page MUST NOT change until vblank_pix asserts (zero tearing!).
//   4. On vblank_pix=1: front_page flips cleanly, ack returns to clk_sys,
//      back_page flips, swap_pending_sys clears, swap_done_sys pulses 1 cycle.
//   5. Multiple consecutive swaps maintain front_page != back_page whenever idle.
// ============================================================================
module tb_page_swap;

    reg         clk_sys, rst_sys;
    reg         render_done_sys;
    wire        back_page_sys;
    wire        swap_pending_sys;
    wire        swap_done_sys;
    wire [31:0] swap_count_sys;

    reg         clk_pix, rst_pix;
    reg         vblank_pix;
    wire        front_page_pix;

    page_swap dut (
        .clk_sys          (clk_sys),
        .rst_sys          (rst_sys),
        .render_done_sys  (render_done_sys),
        .back_page_sys    (back_page_sys),
        .swap_pending_sys (swap_pending_sys),
        .swap_done_sys    (swap_done_sys),
        .swap_count_sys   (swap_count_sys),
        .clk_pix          (clk_pix),
        .rst_pix          (rst_pix),
        .vblank_pix       (vblank_pix),
        .front_page_pix   (front_page_pix)
    );

    // Asynchronous clocks: 100 MHz vs ~25.175 MHz
    initial clk_sys = 1'b0;
    always #5.00 clk_sys = ~clk_sys;

    initial clk_pix = 1'b0;
    always #19.86 clk_pix = ~clk_pix;

    integer errors;
    reg     prev_front;
    integer swap_done_pulses;

    always @(posedge clk_sys) begin
        if (rst_sys) swap_done_pulses <= 0;
        else if (swap_done_sys) swap_done_pulses <= swap_done_pulses + 1;
    end

    // Continuous invariant monitor in clk_pix: front_page NEVER changes when vblank_pix==0
    always @(posedge clk_pix) begin
        if (rst_pix) begin
            prev_front <= 1'b0;
        end else begin
            if ((front_page_pix !== prev_front) && !vblank_pix) begin
                $display("[FAIL] Tearing violation! front_page changed from %b to %b while vblank_pix=0!",
                         prev_front, front_page_pix);
                errors = errors + 1;
            end
            prev_front <= front_page_pix;
        end
    end

    integer k;

    initial begin
        $dumpfile("results/tb_page_swap.vcd");
        $dumpvars(0, tb_page_swap);

        errors          = 0;
        rst_sys         = 1'b1;
        rst_pix         = 1'b1;
        render_done_sys = 1'b0;
        vblank_pix      = 1'b0;

        repeat (5) @(posedge clk_pix);
        @(negedge clk_sys); rst_sys = 1'b0;
        @(negedge clk_pix); rst_pix = 1'b0;

        // Check 1: Initial disjoint pages
        @(posedge clk_sys);
        if (front_page_pix !== 1'b0 || back_page_sys !== 1'b1 || swap_pending_sys !== 1'b0) begin
            $display("[FAIL] Case1_Init: front=%b back=%b pending=%b",
                     front_page_pix, back_page_sys, swap_pending_sys);
            errors = errors + 1;
        end else begin
            $display("[PASS] Case1_Init: front=0, back=1, swap_pending=0");
        end

        // Check 2: VBLANK without render_done must NOT swap
        @(negedge clk_pix); vblank_pix = 1'b1;
        repeat (4) @(posedge clk_pix);
        @(negedge clk_pix); vblank_pix = 1'b0;
        repeat (4) @(posedge clk_pix);
        if (front_page_pix !== 1'b0 || back_page_sys !== 1'b1) begin
            $display("[FAIL] Case2_NoSwap_Unfinished: front=%b back=%b changed without render_done!",
                     front_page_pix, back_page_sys);
            errors = errors + 1;
        end else begin
            $display("[PASS] Case2_NoSwap_Unfinished: VBLANK ignored when frame not done");
        end

        // Check 3 & 4 & 5: Run 3 full CDC swaps
        for (k = 1; k <= 3; k = k + 1) begin
            // Pulse render_done_sys during active video (vblank_pix == 0)
            @(negedge clk_sys);
            render_done_sys = 1'b1;
            @(posedge clk_sys);
            @(negedge clk_sys);
            render_done_sys = 1'b0;

            // Wait several pixel clocks with vblank_pix = 0 -> must stay pending and NOT swap
            repeat (6) @(posedge clk_pix);
            if (!swap_pending_sys) begin
                $display("[FAIL] Swap %0d: swap_pending dropped before VBLANK!", k);
                errors = errors + 1;
            end

            // Assert VBLANK for 2 pixel cycles
            @(negedge clk_pix); vblank_pix = 1'b1;
            repeat (2) @(posedge clk_pix);
            @(negedge clk_pix); vblank_pix = 1'b0;

            // Wait for swap_pending_sys to clear & swap_done_sys pulse count to reach k
            begin : wait_ack
                integer w;
                for (w = 0; w < 60; w = w + 1) begin
                    @(posedge clk_sys);
                    #1;
                    if (!swap_pending_sys && swap_done_pulses == k) begin
                        disable wait_ack;
                    end
                end
                if (swap_pending_sys || swap_done_pulses != k) begin
                    $display("[FAIL] Swap %0d: timeout waiting for swap_done_sys! pending=%b pulses=%0d",
                             k, swap_pending_sys, swap_done_pulses);
                    errors = errors + 1;
                end
            end

            @(posedge clk_sys);
            #1;
            if (front_page_pix === back_page_sys || swap_pending_sys !== 1'b0 || swap_count_sys !== k) begin
                $display("[FAIL] Swap %0d post-state: front=%b back=%b pending=%b count=%0d",
                         k, front_page_pix, back_page_sys, swap_pending_sys, swap_count_sys);
                errors = errors + 1;
            end else begin
                $display("[PASS] Swap %0d: front=%b, back=%b, swap_count=%0d (zero tearing)",
                         k, front_page_pix, back_page_sys, swap_count_sys);
            end
        end

        if (errors == 0) begin
            $display("ALL tb_page_swap TESTS PASSED (0 errors)");
        end else begin
            $display("tb_page_swap FAILED with %0d error(s)", errors);
            $fatal(1, "tb_page_swap failed");
        end
        $finish;
    end

endmodule
