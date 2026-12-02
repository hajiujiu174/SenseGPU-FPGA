`timescale 1ns / 1ps
// ============================================================================
// Testbench: tb_screen_clipper
// Verifies 2D Cohen-Sutherland screen clipping onto [0, 319] x [0, 239].
// ============================================================================
module tb_screen_clipper;

    reg               clk_sys, rst;
    reg               in_valid;
    wire              in_ready;
    reg  signed [23:0] sx0_q8, sy0_q8, sx1_q8, sy1_q8;
    wire              out_valid;
    reg               out_ready;
    wire              out_visible;
    wire [8:0]        ox0, ox1;
    wire [7:0]        oy0, oy1;

    screen_clipper dut (
        .clk_sys     (clk_sys),
        .rst         (rst),
        .in_valid    (in_valid),
        .in_ready    (in_ready),
        .sx0_q8      (sx0_q8), .sy0_q8 (sy0_q8),
        .sx1_q8      (sx1_q8), .sy1_q8 (sy1_q8),
        .out_valid   (out_valid),
        .out_ready   (out_ready),
        .out_visible (out_visible),
        .ox0         (ox0), .oy0 (oy0),
        .ox1         (ox1), .oy1 (oy1)
    );

    initial clk_sys = 1'b0;
    always #5 clk_sys = ~clk_sys;

    integer errors;

    task run_sclip;
        input [8*32-1:0]   name;
        input integer       ix0, iy0, ix1, iy1;
        input               exp_vis;
        input integer       ex0, ey0, ex1, ey1;
        begin
            @(negedge clk_sys);
            while (!in_ready) @(negedge clk_sys);
            in_valid = 1'b1;
            sx0_q8 = ix0 * 256; sy0_q8 = iy0 * 256;
            sx1_q8 = ix1 * 256; sy1_q8 = iy1 * 256;
            out_ready = 1'b1;

            @(posedge clk_sys);
            @(negedge clk_sys);
            in_valid = 1'b0;

            while (!out_valid) @(posedge clk_sys);
            #1;

            if (out_visible !== exp_vis) begin
                $display("[FAIL] %0s: vis=%b, exp=%b", name, out_visible, exp_vis);
                errors = errors + 1;
            end else if (exp_vis) begin
                if (ox0 > 9'd319 || ox1 > 9'd319 || oy0 > 8'd239 || oy1 > 8'd239) begin
                    $display("[FAIL] %0s: out of screen bounds! (%0d,%0d)->(%0d,%0d)",
                             name, ox0, oy0, ox1, oy1);
                    errors = errors + 1;
                end else if (ox0 !== ex0 || oy0 !== ey0 || ox1 !== ex1 || oy1 !== ey1) begin
                    $display("[FAIL] %0s: got (%0d,%0d)->(%0d,%0d), exp (%0d,%0d)->(%0d,%0d)",
                             name, ox0, oy0, ox1, oy1, ex0, ey0, ex1, ey1);
                    errors = errors + 1;
                end else begin
                    $display("[PASS] %0s: (%0d,%0d)->(%0d,%0d)", name, ox0, oy0, ox1, oy1);
                end
            end else begin
                $display("[PASS] %0s: culled (vis=0)", name);
            end
            @(posedge clk_sys);
        end
    endtask

    initial begin
        $dumpfile("results/tb_screen_clipper.vcd");
        $dumpvars(0, tb_screen_clipper);

        errors    = 0;
        rst       = 1'b1;
        in_valid  = 1'b0;
        out_ready = 1'b1;
        repeat (4) @(posedge clk_sys);
        @(negedge clk_sys);
        rst = 1'b0;

        // Case 1: Inside screen
        run_sclip("Case1_Inside",       10, 20, 300, 200, 1'b1, 10, 20, 300, 200);
        // Case 2: Crosses left boundary (-100, 100) -> (100, 100) => (0, 100) -> (100, 100)
        run_sclip("Case2_Left_Clip",   -100, 100, 100, 100, 1'b1, 0, 100, 100, 100);
        // Case 3: Crosses both left & bottom: (-40, 200) -> (40, 280) => (0, 239) -> (0, 239)?
        // Wait: y = x + 240. At x=0, y=240 (still >239!). At y=239, x=-1 (still <0!). So culled!
        run_sclip("Case3_Corner_Miss", -40, 200, 40, 280, 1'b0, 0, 0, 0, 0);
        // Case 4: Diagonal crossing all screen: (-80, -60) -> (400, 300) => (0, 0) -> (319, 239)
        run_sclip("Case4_Full_Clip",   -80, -60, 400, 300, 1'b1, 0, 0, 319, 239);
        // Case 5: Completely outside right
        run_sclip("Case5_Outside_R",    350, 10, 400, 200, 1'b0, 0, 0, 0, 0);

        if (errors == 0) begin
            $display("ALL tb_screen_clipper TESTS PASSED (0 errors)");
        end else begin
            $display("tb_screen_clipper FAILED with %0d error(s)", errors);
            $fatal(1, "tb_screen_clipper failed");
        end
        $finish;
    end

endmodule
