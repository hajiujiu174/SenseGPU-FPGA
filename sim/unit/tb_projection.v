`timescale 1ns / 1ps
// ============================================================================
// Testbench: tb_projection
// Verifies perspective projection & inverse depth:
//   Case 1: Center point (0, 0, -4.0) -> (160.0, 120.0), q = 65535/4 = 16383
//   Case 2: (+1.0, +1.0, -4.0) -> sx=160+40=200.0, sy=120-40=80.0
//   Case 3: (-1.0, -0.5, -2.0) -> sx=160-80=80.0,  sy=120+40=160.0, q=32767
//   Case 4: Near plane point (0, 0, -1.0) -> q = 65535
//   Case 5: Invalid depth cz >= 0 -> div_zero_err = 1, no X output
// ============================================================================
module tb_projection;

    reg               clk_sys, rst;
    reg               in_valid;
    wire              in_ready;
    reg  signed [23:0] cx, cy, cz;
    wire              out_valid;
    reg               out_ready;
    wire signed [23:0] sx_q8, sy_q8;
    wire [15:0]       inv_z_q;
    wire              div_zero_err;

    projection dut (
        .clk_sys      (clk_sys),
        .rst          (rst),
        .in_valid     (in_valid),
        .in_ready     (in_ready),
        .cx           (cx), .cy (cy), .cz (cz),
        .out_valid    (out_valid),
        .out_ready    (out_ready),
        .sx_q8        (sx_q8),
        .sy_q8        (sy_q8),
        .inv_z_q      (inv_z_q),
        .div_zero_err (div_zero_err)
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

    task run_proj;
        input [8*32-1:0]   name;
        input signed [23:0] icx, icy, icz;
        input signed [23:0] exp_sx_q8, exp_sy_q8;
        input [15:0]        exp_q;
        input               exp_err;
        input integer       tol;
        begin
            @(negedge clk_sys);
            while (!in_ready) @(negedge clk_sys);
            in_valid  = 1'b1;
            cx = icx; cy = icy; cz = icz;
            out_ready = 1'b1;

            @(posedge clk_sys);
            @(negedge clk_sys);
            in_valid = 1'b0;

            while (!out_valid) @(posedge clk_sys);
            #1;

            if (div_zero_err !== exp_err ||
                iabs(sx_q8 - exp_sx_q8) > tol ||
                iabs(sy_q8 - exp_sy_q8) > tol ||
                iabs(inv_z_q - exp_q) > tol) begin
                $display("[FAIL] %0s: got sx=%0d sy=%0d q=%0d err=%b, exp sx=%0d sy=%0d q=%0d err=%b",
                         name, sx_q8, sy_q8, inv_z_q, div_zero_err,
                         exp_sx_q8, exp_sy_q8, exp_q, exp_err);
                errors = errors + 1;
            end else begin
                $display("[PASS] %0s: sx=%0d (%.2f px) sy=%0d (%.2f px) q=%0d err=%b",
                         name, sx_q8, sx_q8/256.0, sy_q8, sy_q8/256.0, inv_z_q, div_zero_err);
            end
            @(posedge clk_sys);
        end
    endtask

    initial begin
        $dumpfile("results/tb_projection.vcd");
        $dumpvars(0, tb_projection);

        errors    = 0;
        rst       = 1'b1;
        in_valid  = 1'b0;
        out_ready = 1'b1;
        repeat (4) @(posedge clk_sys);
        @(negedge clk_sys);
        rst = 1'b0;

        // Case 1: Center (0, 0, -4.0) -> (160, 120), q=16383
        run_proj("Case1_Center",
                 24'sd0, 24'sd0, -24'sd16384,
                 24'sd40960, 24'sd30720, 16'd16383, 1'b0, 1);

        // Case 2: (+1, +1, -4) -> (200, 80), q=16383
        run_proj("Case2_Pos_XY",
                 24'sd4096, 24'sd4096, -24'sd16384,
                 24'sd51200, 24'sd20480, 16'd16383, 1'b0, 1);

        // Case 3: (-1, -0.5, -2) -> (80, 160), q=32767
        run_proj("Case3_Neg_XY",
                 -24'sd4096, -24'sd2048, -24'sd8192,
                 24'sd20480, 24'sd40960, 16'd32767, 1'b0, 1);

        // Case 4: Near plane (0, 0, -1) -> (160, 120), q=65535
        run_proj("Case4_Near_Plane",
                 24'sd0, 24'sd0, -24'sd4096,
                 24'sd40960, 24'sd30720, 16'd65535, 1'b0, 1);

        // Case 5: Zero depth protection
        run_proj("Case5_DivZero_Guard",
                 24'sd4096, 24'sd4096, 24'sd0,
                 24'sd40960, 24'sd30720, 16'd0, 1'b1, 0);

        if (errors == 0) begin
            $display("ALL tb_projection TESTS PASSED (0 errors)");
        end else begin
            $display("tb_projection FAILED with %0d error(s)", errors);
            $fatal(1, "tb_projection failed");
        end
        $finish;
    end

endmodule
