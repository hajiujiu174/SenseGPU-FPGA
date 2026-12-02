`timescale 1ns / 1ps
// ============================================================================
// Testbench: tb_clipper
// Verifies 3D camera-space near/far plane clipping:
//   Case 1: Fully inside [d=2.0 .. d=5.0] -> unchanged, visible=1
//   Case 2: Crosses near plane: p0=(0, 0, +1.0) [d=-1, behind camera] to
//           p1=(4.0, 2.0, -3.0) [d=+3.0].
//           At d_near=1.0 (z=-1.0): t = (1 - (-1)) / (3 - (-1)) = 2/4 = 0.5
//           Expected clipped p0' = (2.0, 1.0, -1.0) = (8192, 4096, -4096)!
//   Case 3: Crosses near plane on p1: p0=(-2.0, 1.0, -3.0) to p1=(2.0, -3.0, +1.0)
//           t = 0.5 -> p1' = (0.0, -1.0, -1.0) = (0, -4096, -4096)
//   Case 4: Both endpoints behind near plane -> visible=0 (culled)
//   Case 5: Crosses far plane (d_far=64.0): p0=(0,0,-32) to p1=(64,0,-96)
//           t = (96-64)/(96-32) = 0.5 -> p1' = (32, 0, -64)
//   Case 6: Both endpoints beyond far plane -> visible=0 (culled)
// ============================================================================
module tb_clipper;

    reg               clk_sys, rst;
    reg               in_valid;
    wire              in_ready;
    reg  signed [23:0] ix0, iy0, iz0, ix1, iy1, iz1;
    wire              out_valid;
    reg               out_ready;
    wire              out_visible;
    wire signed [23:0] ox0, oy0, oz0, ox1, oy1, oz1;

    clipper dut (
        .clk_sys     (clk_sys),
        .rst         (rst),
        .in_valid    (in_valid),
        .in_ready    (in_ready),
        .ix0         (ix0), .iy0 (iy0), .iz0 (iz0),
        .ix1         (ix1), .iy1 (iy1), .iz1 (iz1),
        .out_valid   (out_valid),
        .out_ready   (out_ready),
        .out_visible (out_visible),
        .ox0         (ox0), .oy0 (oy0), .oz0 (oz0),
        .ox1         (ox1), .oy1 (oy1), .oz1 (oz1)
    );

    initial clk_sys = 1'b0;
    always #5 clk_sys = ~clk_sys;

    integer errors;

    function integer iabs;
        input integer v;
        begin
            iabs = (v < 0) ? -v : v;
        end
    endfunction

    task run_clip;
        input [8*36-1:0]   name;
        input signed [23:0] ax0, ay0, az0, ax1, ay1, az1;
        input               exp_vis;
        input signed [23:0] ex0, ey0, ez0, ex1, ey1, ez1;
        input integer       tol;
        begin
            @(negedge clk_sys);
            while (!in_ready) @(negedge clk_sys);
            in_valid  = 1'b1;
            ix0 = ax0; iy0 = ay0; iz0 = az0;
            ix1 = ax1; iy1 = ay1; iz1 = az1;
            out_ready = 1'b1;

            @(posedge clk_sys);
            @(negedge clk_sys);
            in_valid = 1'b0;

            while (!out_valid) @(posedge clk_sys);
            #1;

            if (out_visible !== exp_vis) begin
                $display("[FAIL] %0s: visible=%b, expected %b", name, out_visible, exp_vis);
                errors = errors + 1;
            end else if (exp_vis) begin
                if (iabs(ox0 - ex0) > tol || iabs(oy0 - ey0) > tol || iabs(oz0 - ez0) > tol ||
                    iabs(ox1 - ex1) > tol || iabs(oy1 - ey1) > tol || iabs(oz1 - ez1) > tol) begin
                    $display("[FAIL] %0s: got (%0d,%0d,%0d)->(%0d,%0d,%0d), exp (%0d,%0d,%0d)->(%0d,%0d,%0d)",
                             name, ox0, oy0, oz0, ox1, oy1, oz1, ex0, ey0, ez0, ex1, ey1, ez1);
                    errors = errors + 1;
                end else if (-oz0 < 24'sd4096 || -oz1 < 24'sd4096 || -oz0 > 24'sd262144 || -oz1 > 24'sd262144) begin
                    $display("[FAIL] %0s: depth invariant violated! oz0=%0d oz1=%0d", name, oz0, oz1);
                    errors = errors + 1;
                end else begin
                    $display("[PASS] %0s: vis=1 (%0d,%0d,%0d)->(%0d,%0d,%0d)",
                             name, ox0, oy0, oz0, ox1, oy1, oz1);
                end
            end else begin
                $display("[PASS] %0s: vis=0 (culled as expected)", name);
            end

            @(posedge clk_sys);
        end
    endtask

    initial begin
        $dumpfile("results/tb_clipper.vcd");
        $dumpvars(0, tb_clipper);

        errors    = 0;
        rst       = 1'b1;
        in_valid  = 1'b0;
        out_ready = 1'b1;
        repeat (4) @(posedge clk_sys);
        @(negedge clk_sys);
        rst = 1'b0;

        // Case 1: Fully inside
        run_clip("Case1_Fully_Inside",
                 24'sd4096, 24'sd0, -24'sd8192,
                 -24'sd4096, 24'sd4096, -24'sd20480,
                 1'b1,
                 24'sd4096, 24'sd0, -24'sd8192,
                 -24'sd4096, 24'sd4096, -24'sd20480, 0);

        // Case 2: Crosses near plane (p0 behind camera z=+1.0, p1 at z=-3.0)
        run_clip("Case2_Cross_Near_P0",
                 24'sd0, 24'sd0, 24'sd4096,
                 24'sd16384, 24'sd8192, -24'sd12288,
                 1'b1,
                 24'sd8192, 24'sd4096, -24'sd4096,
                 24'sd16384, 24'sd8192, -24'sd12288, 2);

        // Case 3: Crosses near plane (p1 behind camera)
        run_clip("Case3_Cross_Near_P1",
                 -24'sd8192, 24'sd4096, -24'sd12288,
                 24'sd8192, -24'sd12288, 24'sd4096,
                 1'b1,
                 -24'sd8192, 24'sd4096, -24'sd12288,
                 24'sd0, -24'sd4096, -24'sd4096, 2);

        // Case 4: Both behind near plane -> culled
        run_clip("Case4_Culled_Near",
                 24'sd0, 24'sd0, -24'sd2048,
                 24'sd4096, 24'sd4096, 24'sd4096,
                 1'b0,
                 24'sd0, 24'sd0, 24'sd0, 24'sd0, 24'sd0, 24'sd0, 0);

        // Case 5: Crosses far plane (d=32 to d=96 -> clipped to d=64)
        run_clip("Case5_Cross_Far_P1",
                 24'sd0, 24'sd0, -24'sd131072,
                 24'sd262144, 24'sd0, -24'sd393216,
                 1'b1,
                 24'sd0, 24'sd0, -24'sd131072,
                 24'sd131072, 24'sd0, -24'sd262144, 2);

        // Case 6: Both beyond far plane -> culled
        run_clip("Case6_Culled_Far",
                 24'sd0, 24'sd0, -24'sd300000,
                 24'sd4096, 24'sd0, -24'sd400000,
                 1'b0,
                 24'sd0, 24'sd0, 24'sd0, 24'sd0, 24'sd0, 24'sd0, 0);

        if (errors == 0) begin
            $display("ALL tb_clipper TESTS PASSED (0 errors)");
        end else begin
            $display("tb_clipper FAILED with %0d error(s)", errors);
            $fatal(1, "tb_clipper failed");
        end
        $finish;
    end

endmodule
