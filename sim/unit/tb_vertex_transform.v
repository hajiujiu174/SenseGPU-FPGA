`timescale 1ns / 1ps
// ============================================================================
// Testbench: tb_vertex_transform
// Verifies:
//   Case 1: Identity rotation + translation (0, 0, -4.0)
//   Case 2: 90-degree Y rotation: (1, 0, 0) -> (0, 0, -1) + translation
//   Case 3: 30-degree Y rotation: cos(30)=56756, sin(30)=32768 (Q1.16)
//   Case 4: Saturation / overflow flag detection
// ============================================================================
module tb_vertex_transform;

    reg               clk_sys, rst;
    reg               in_valid;
    wire              in_ready;
    reg  signed [23:0] vx, vy, vz;
    reg  signed [17:0] r00, r01, r02, r10, r11, r12, r20, r21, r22;
    reg  signed [23:0] tx, ty, tz;
    wire              out_valid;
    reg               out_ready;
    wire signed [23:0] cx, cy, cz;
    wire              overflow;

    vertex_transform dut (
        .clk_sys   (clk_sys),
        .rst       (rst),
        .in_valid  (in_valid),
        .in_ready  (in_ready),
        .vx        (vx),  .vy (vy),  .vz (vz),
        .r00       (r00), .r01(r01), .r02(r02),
        .r10       (r10), .r11(r11), .r12(r12),
        .r20       (r20), .r21(r21), .r22(r22),
        .tx        (tx),  .ty (ty),  .tz (tz),
        .out_valid (out_valid),
        .out_ready (out_ready),
        .cx        (cx),  .cy (cy),  .cz (cz),
        .overflow  (overflow)
    );

    initial clk_sys = 1'b0;
    always #5 clk_sys = ~clk_sys;

    integer errors;

    task run_xform;
        input [8*32-1:0]   name;
        input signed [23:0] ivx, ivy, ivz;
        input signed [17:0] ir00, ir01, ir02, ir10, ir11, ir12, ir20, ir21, ir22;
        input signed [23:0] itx, ity, itz;
        input signed [23:0] exp_x, exp_y, exp_z;
        input               exp_ovf;
        input integer       tol;
        integer dx, dy, dz;
        begin
            @(negedge clk_sys);
            while (!in_ready) @(negedge clk_sys);
            in_valid = 1'b1;
            vx = ivx; vy = ivy; vz = ivz;
            r00 = ir00; r01 = ir01; r02 = ir02;
            r10 = ir10; r11 = ir11; r12 = ir12;
            r20 = ir20; r21 = ir21; r22 = ir22;
            tx = itx; ty = ity; tz = itz;
            out_ready = 1'b1;

            @(posedge clk_sys);
            @(negedge clk_sys);
            in_valid = 1'b0;

            while (!out_valid) @(posedge clk_sys);
            #1;

            dx = (cx > exp_x) ? (cx - exp_x) : (exp_x - cx);
            dy = (cy > exp_y) ? (cy - exp_y) : (exp_y - cy);
            dz = (cz > exp_z) ? (cz - exp_z) : (exp_z - cz);

            if (dx > tol || dy > tol || dz > tol || overflow !== exp_ovf) begin
                $display("[FAIL] %0s: got (%0d,%0d,%0d) ovf=%b, expected (%0d,%0d,%0d) ovf=%b",
                         name, cx, cy, cz, overflow, exp_x, exp_y, exp_z, exp_ovf);
                errors = errors + 1;
            end else begin
                $display("[PASS] %0s: out=(%0d,%0d,%0d) ovf=%b", name, cx, cy, cz, overflow);
            end

            @(posedge clk_sys);
        end
    endtask

    initial begin
        $dumpfile("results/tb_vertex_transform.vcd");
        $dumpvars(0, tb_vertex_transform);

        errors   = 0;
        rst      = 1'b1;
        in_valid = 1'b0;
        out_ready = 1'b1;
        repeat (4) @(posedge clk_sys);
        @(negedge clk_sys);
        rst = 1'b0;

        // Case 1: Identity + translate (0, 0, -4.0)
        run_xform("Case1_Identity",
                  24'sd4096, -24'sd4096, 24'sd4096,
                  18'sd65536, 18'sd0, 18'sd0,
                  18'sd0, 18'sd65536, 18'sd0,
                  18'sd0, 18'sd0, 18'sd65536,
                  24'sd0, 24'sd0, -24'sd16384,
                  24'sd4096, -24'sd4096, -24'sd12288,
                  1'b0, 0);

        // Case 2: 90 deg Y rotation: [0 0 1; 0 1 0; -1 0 0] on (1, 0.5, 0) + (0, 0, -4)
        run_xform("Case2_RotY_90",
                  24'sd4096, 24'sd2048, 24'sd0,
                  18'sd0, 18'sd0, 18'sd65536,
                  18'sd0, 18'sd65536, 18'sd0,
                  -18'sd65536, 18'sd0, 18'sd0,
                  24'sd0, 24'sd0, -24'sd16384,
                  24'sd0, 24'sd2048, -24'sd20480,
                  1'b0, 0);

        // Case 3: 30 deg Y rotation: cos30=56756, sin30=32768 on (1, 0, 1)
        // cx = cos30*1 + sin30*1 = 0.8660 + 0.5 = 1.3660 -> 5595
        // cz = -sin30*1 + cos30*1 - 4.0 = -0.5 + 0.8660 - 4.0 = -3.6340 -> -14885
        run_xform("Case3_RotY_30",
                  24'sd4096, 24'sd0, 24'sd4096,
                  18'sd56756, 18'sd0, 18'sd32768,
                  18'sd0, 18'sd65536, 18'sd0,
                  -18'sd32768, 18'sd0, 18'sd56756,
                  24'sd0, 24'sd0, -24'sd16384,
                  24'sd5595, 24'sd0, -24'sd14885,
                  1'b0, 1);

        // Case 4: Overflow saturation test
        run_xform("Case4_Overflow_Sat",
                  24'sd8000000, 24'sd0, 24'sd0,
                  18'sd65536, 18'sd0, 18'sd0,
                  18'sd0, 18'sd65536, 18'sd0,
                  18'sd0, 18'sd0, 18'sd65536,
                  24'sd2000000, 24'sd0, 24'sd0,
                  24'sd8388607, 24'sd0, 24'sd0,
                  1'b1, 0);

        if (errors == 0) begin
            $display("ALL tb_vertex_transform TESTS PASSED (0 errors)");
        end else begin
            $display("tb_vertex_transform FAILED with %0d error(s)", errors);
            $fatal(1, "tb_vertex_transform failed");
        end
        $finish;
    end

endmodule
