`timescale 1ns / 1ps
// ============================================================================
// Testbench: tb_framebuffer
// Verifies dual-page framebuffer + page_swap integration:
//   1. Writing to back_page NEVER corrupts front_page reads (C VGA isolation).
//   2. Fixed 1-cycle clk_pix read latency.
//   3. Out-of-bounds address (>=76800) is masked and asserts oob_err.
//   4. After render_done + vblank swap, C immediately reads the newly written
//      back-page pixels on the new front page!
// ============================================================================
module tb_framebuffer;

    reg         clk_sys, rst_sys;
    reg         clk_pix, rst_pix;
    reg         render_done_sys;
    reg         vblank_pix;

    wire        back_page_sys;
    wire        swap_pending_sys;
    wire        swap_done_sys;
    wire [31:0] swap_count_sys;
    wire        front_page_pix;

    reg         wr_valid;
    wire        wr_ready;
    reg  [16:0] wr_addr;
    reg  [15:0] wr_data;
    wire        oob_err;

    reg  [16:0] rd_addr;
    wire [15:0] rd_data;

    page_swap u_swap (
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

    framebuffer u_fb (
        .clk_sys      (clk_sys),
        .rst_sys      (rst_sys),
        .back_page    (back_page_sys),
        .swap_pending (swap_pending_sys),
        .wr_valid     (wr_valid),
        .wr_ready     (wr_ready),
        .wr_addr      (wr_addr),
        .wr_data      (wr_data),
        .oob_err      (oob_err),
        .clk_pix      (clk_pix),
        .front_page   (front_page_pix),
        .rd_addr      (rd_addr),
        .rd_data      (rd_data)
    );

    initial clk_sys = 1'b0;
    always #5.00 clk_sys = ~clk_sys;

    initial clk_pix = 1'b0;
    always #19.86 clk_pix = ~clk_pix;

    integer errors;

    task write_pix;
        input [16:0] addr;
        input [15:0] col;
        begin
            @(negedge clk_sys);
            while (!wr_ready) @(negedge clk_sys);
            wr_valid = 1'b1;
            wr_addr  = addr;
            wr_data  = col;
            @(posedge clk_sys);
            @(negedge clk_sys);
            wr_valid = 1'b0;
        end
    endtask

    task do_swap;
        begin
            @(negedge clk_sys);
            render_done_sys = 1'b1;
            @(posedge clk_sys);
            @(negedge clk_sys);
            render_done_sys = 1'b0;

            repeat (4) @(posedge clk_pix);
            @(negedge clk_pix); vblank_pix = 1'b1;
            repeat (2) @(posedge clk_pix);
            @(negedge clk_pix); vblank_pix = 1'b0;

            while (swap_pending_sys) @(posedge clk_sys);
            @(negedge clk_sys);
        end
    endtask

    initial begin
        $dumpfile("results/tb_framebuffer.vcd");
        $dumpvars(0, tb_framebuffer);

        errors          = 0;
        rst_sys         = 1'b1;
        rst_pix         = 1'b1;
        render_done_sys = 1'b0;
        vblank_pix      = 1'b0;
        wr_valid        = 1'b0;
        wr_addr         = 17'd0;
        wr_data         = 16'd0;
        rd_addr         = 17'd0;

        repeat (4) @(posedge clk_pix);
        @(negedge clk_sys); rst_sys = 1'b0;
        @(negedge clk_pix); rst_pix = 1'b0;

        // Frame 1: Write pattern 0xF800 (RED) to addr 6410..6413 in back_page (page1)
        write_pix(17'd6410, 16'hF800);
        write_pix(17'd6411, 16'h07E0);
        write_pix(17'd6412, 16'h001F);
        write_pix(17'd6413, 16'hFFFF);

        // Swap -> page1 becomes front_page, page0 becomes back_page
        do_swap();

        // Now write 0xAAAA to addr 6410 in new back_page (page0)
        // and verify front_page (page1) STILL reads 0xF800!
        write_pix(17'd6410, 16'hAAAA);

        @(negedge clk_pix);
        rd_addr = 17'd6410;
        @(posedge clk_pix); // 1-cycle synchronous read latency
        #1;
        if (rd_data !== 16'hF800) begin
            $display("[FAIL] Case1_Isolation: front addr 6410 got 0x%04h, expected 0xF800", rd_data);
            errors = errors + 1;
        end else begin
            $display("[PASS] Case1_Isolation: front=0xF800 untouched while back=0xAAAA written");
        end

        // Check sequential 1-cycle reads of 6411..6413
        @(negedge clk_pix); rd_addr = 17'd6411;
        @(posedge clk_pix); #1;
        if (rd_data !== 16'h07E0) begin $display("[FAIL] 6411 got 0x%04h", rd_data); errors = errors + 1; end

        @(negedge clk_pix); rd_addr = 17'd6412;
        @(posedge clk_pix); #1;
        if (rd_data !== 16'h001F) begin $display("[FAIL] 6412 got 0x%04h", rd_data); errors = errors + 1; end

        @(negedge clk_pix); rd_addr = 17'd6413;
        @(posedge clk_pix); #1;
        if (rd_data !== 16'hFFFF) begin $display("[FAIL] 6413 got 0x%04h", rd_data); errors = errors + 1; end
        else $display("[PASS] Case2_ReadLatency: 1-cycle clk_pix reads of 6411..6413 matched");

        // Check 3: Out-of-bounds write (>= 76800) must assert oob_err
        @(negedge clk_sys);
        wr_valid = 1'b1;
        wr_addr  = 17'd76800;
        wr_data  = 16'h1234;
        @(posedge clk_sys);
        #1;
        if (!oob_err) begin
            $display("[FAIL] Case3_OOB: oob_err did not assert for addr=76800!");
            errors = errors + 1;
        end else begin
            $display("[PASS] Case3_OOB: addr=76800 blocked and flagged oob_err=1");
        end
        @(negedge clk_sys);
        wr_valid = 1'b0;

        // Check 4: Swap again -> page0 becomes front_page -> addr 6410 MUST now read 0xAAAA
        do_swap();
        @(negedge clk_pix); rd_addr = 17'd6410;
        @(posedge clk_pix); #1;
        if (rd_data !== 16'hAAAA) begin
            $display("[FAIL] Case4_PostSwap: front addr 6410 got 0x%04h, expected 0xAAAA", rd_data);
            errors = errors + 1;
        end else begin
            $display("[PASS] Case4_PostSwap: new front page shows 0xAAAA immediately after VBLANK swap");
        end

        if (errors == 0) begin
            $display("ALL tb_framebuffer TESTS PASSED (0 errors)");
        end else begin
            $display("tb_framebuffer FAILED with %0d error(s)", errors);
            $fatal(1, "tb_framebuffer failed");
        end
        $finish;
    end

endmodule
