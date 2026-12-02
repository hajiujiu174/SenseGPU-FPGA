`timescale 1ns / 1ps
// ============================================================================
// Testbench: tb_render_controller
// Description:
//   End-to-end wireframe 3D pipeline verification:
//     - Simulates C's 320x240 RGB565 back framebuffer with backpressure.
//     - Checks EVERY pixel write address is strictly within [0, 76799].
//     - Checks valid/ready hold behavior and that render_done asserts ONLY
//       after the final pixel is accepted.
//     - Renders 4 verification frames and exports PPM images to results/:
//         1. frame0_cube_rot25.ppm   : Unit cube rotated (pitch=25, roll=20)
//         2. frame1_cube_rot60.ppm   : Unit cube rotated (pitch=60, roll=20)
//         3. frame2_cube_nearclip.ppm: Unit cube pushed across near plane (tz=-1.5)
//         4. frame3_board_tilt.ppm   : Nexys A7 board slab tilted (pitch=-15, roll=25)
// ============================================================================
module tb_render_controller;

    reg               clk_sys, rst;
    reg               frame_start;
    reg               clear_en;
    reg  [15:0]       bg_color;
    reg  [1:0]        model_sel;
    reg  signed [17:0] r00, r01, r02, r10, r11, r12, r20, r21, r22;
    reg  signed [23:0] tx, ty, tz;

    wire              pix_valid;
    reg               pix_ready;
    wire [16:0]       pix_addr;
    wire [15:0]       pix_color;
    wire              busy;
    wire              render_done;
    wire [7:0]        edges_drawn;
    wire [7:0]        edges_culled;
    wire [31:0]       pixels_written;

    render_controller dut (
        .clk_sys        (clk_sys),
        .rst            (rst),
        .frame_start    (frame_start),
        .clear_en       (clear_en),
        .bg_color       (bg_color),
        .model_sel      (model_sel),
        .r00            (r00), .r01 (r01), .r02 (r02),
        .r10            (r10), .r11 (r11), .r12 (r12),
        .r20            (r20), .r21 (r21), .r22 (r22),
        .tx             (tx),  .ty  (ty),  .tz  (tz),
        .pix_valid      (pix_valid),
        .pix_ready      (pix_ready),
        .pix_addr       (pix_addr),
        .pix_color      (pix_color),
        .busy           (busy),
        .render_done    (render_done),
        .edges_drawn    (edges_drawn),
        .edges_culled   (edges_culled),
        .pixels_written (pixels_written)
    );

    initial clk_sys = 1'b0;
    always #5 clk_sys = ~clk_sys; // 100 MHz

    // Simulated C back framebuffer (320 * 240 = 76800 RGB565 pixels)
    reg [15:0] fb [0:76799];
    integer    errors;
    integer    oob_count;
    integer    frame_pix_cnt;

    // Export framebuffer to ASCII P3 PPM file (RGB565 -> RGB888)
    task dump_ppm;
        input [8*48-1:0] filename;
        integer fd, idx;
        reg [15:0] c;
        integer r8, g8, b8;
        begin
            fd = $fopen(filename, "w");
            if (fd == 0) begin
                $display("[FAIL] Cannot open %0s for writing", filename);
                errors = errors + 1;
            end else begin
                $fwrite(fd, "P3\n320 240\n255\n");
                for (idx = 0; idx < 76800; idx = idx + 1) begin
                    c  = fb[idx];
                    r8 = {c[15:11], c[15:13]};
                    g8 = {c[10:5],  c[10:9]};
                    b8 = {c[4:0],   c[4:2]};
                    $fwrite(fd, "%0d %0d %0d\n", r8, g8, b8);
                end
                $fclose(fd);
            end
        end
    endtask

    task render_frame;
        input [8*40-1:0]    name;
        input [8*48-1:0]    ppm_path;
        input [1:0]         msel;
        input               en_clear;
        input               en_stall;
        input signed [17:0] ir00, ir01, ir02, ir10, ir11, ir12, ir20, ir21, ir22;
        input signed [23:0] itx, ity, itz;

        integer cyc;
        integer done_seen;
        integer i;
        reg        was_stalled;
        reg [16:0] hold_addr;
        reg [15:0] hold_col;
        begin
            if (!en_clear) begin
                for (i = 0; i < 76800; i = i + 1) fb[i] = 16'h0841; // dark navy bg
            end

            @(negedge clk_sys);
            model_sel   = msel;
            clear_en    = en_clear;
            bg_color    = 16'h0841;
            r00 = ir00; r01 = ir01; r02 = ir02;
            r10 = ir10; r11 = ir11; r12 = ir12;
            r20 = ir20; r21 = ir21; r22 = ir22;
            tx  = itx;  ty  = ity;  tz  = itz;
            frame_start = 1'b1;
            pix_ready   = 1'b1;

            @(posedge clk_sys);
            @(negedge clk_sys);
            frame_start = 1'b0;

            cyc           = 0;
            done_seen     = 0;
            frame_pix_cnt = 0;
            was_stalled   = 1'b0;

            while (!done_seen && cyc < 300000) begin
                if (en_stall) begin
                    pix_ready = ((cyc % 4) != 1); // 25% stall rate
                end else begin
                    pix_ready = 1'b1;
                end

                #1;
                if (was_stalled) begin
                    if (!pix_valid || pix_addr !== hold_addr || pix_color !== hold_col) begin
                        $display("[FAIL] %0s: pix port glitched while pix_ready=0!", name);
                        errors = errors + 1;
                    end
                end

                if (pix_valid && pix_ready) begin
                    if (pix_addr > 17'd76799) begin
                        oob_count = oob_count + 1;
                        errors    = errors + 1;
                    end else begin
                        fb[pix_addr] = pix_color;
                    end
                    frame_pix_cnt = frame_pix_cnt + 1;
                    was_stalled   = 1'b0;
                end else if (pix_valid && !pix_ready) begin
                    was_stalled = 1'b1;
                    hold_addr   = pix_addr;
                    hold_col    = pix_color;
                end else begin
                    was_stalled = 1'b0;
                end

                @(posedge clk_sys);
                @(negedge clk_sys);
                if (render_done) begin
                    done_seen = 1;
                    if (pix_valid) begin
                        $display("[FAIL] %0s: render_done asserted while pix_valid still high!", name);
                        errors = errors + 1;
                    end
                end
                cyc = cyc + 1;
            end

            if (!done_seen) begin
                $display("[FAIL] %0s: Timeout waiting for render_done!", name);
                errors = errors + 1;
            end else begin
                $display("[PASS] %0s: cycles=%0d, edges_drawn=%0d, edges_culled=%0d, pix_written=%0d, oob=%0d",
                         name, cyc, edges_drawn, edges_culled, frame_pix_cnt, oob_count);
                dump_ppm(ppm_path);
            end
        end
    endtask

    initial begin
        $dumpfile("results/tb_render_controller.vcd");
        $dumpvars(0, tb_render_controller);

        errors      = 0;
        oob_count   = 0;
        rst         = 1'b1;
        frame_start = 1'b0;
        clear_en    = 1'b0;
        bg_color    = 16'h0841;
        model_sel   = 2'd0;
        pix_ready   = 1'b1;

        repeat (4) @(posedge clk_sys);
        @(negedge clk_sys);
        rst = 1'b0;

        // Frame 0: Unit Cube at tz=-4.0, Ry(25 deg) * Rx(20 deg)
        // cos25=0.9063, sin25=0.4226; cos20=0.9397, sin20=0.3420
        // R = [ 0.9063   0.1445   0.3971 ] -> [ 59396   9473  26026 ]
        //     [ 0.0000   0.9397  -0.3420 ] -> [     0  61584 -22415 ]
        //     [-0.4226   0.3100   0.8517 ] -> [-27697  20314  55814 ]
        render_frame("Frame0_Cube_Rot25_Clear", "results/frame0_cube_rot25.ppm",
                     2'd0, 1'b1, 1'b1,
                     18'sd59396,  18'sd9473,  18'sd26026,
                     18'sd0,      18'sd61584, -18'sd22415,
                     -18'sd27697, 18'sd20314, 18'sd55814,
                     24'sd0, 24'sd0, -24'sd16384);

        // Frame 1: Unit Cube rotated further: Ry(60 deg) * Rx(20 deg)
        // cos60=0.5000, sin60=0.8660; cos20=0.9397, sin20=0.3420
        // R = [ 0.5000   0.2962   0.8138 ] -> [ 32768  19412  53333 ]
        //     [ 0.0000   0.9397  -0.3420 ] -> [     0  61584 -22415 ]
        //     [-0.8660   0.1710   0.4698 ] -> [-56756  11207  30792 ]
        render_frame("Frame1_Cube_Rot60", "results/frame1_cube_rot60.ppm",
                     2'd0, 1'b0, 1'b1,
                     18'sd32768,  18'sd19412, 18'sd53333,
                     18'sd0,      18'sd61584, -18'sd22415,
                     -18'sd56756, 18'sd11207, 18'sd30792,
                     24'sd0, 24'sd0, -24'sd16384);

        // Frame 2: Unit Cube crossing near plane! tz = -1.5 (-6144)
        // Front face vertices at z = +1.0 - 1.5 = -0.5 (d = 0.5 < d_near = 1.0 -> clipped/culled!)
        // Back face vertices at z = -1.0 - 1.5 = -2.5 (d = 2.5 >= d_near -> visible!)
        // Connecting edges cross near plane and get clipped cleanly onto d = 1.0!
        render_frame("Frame2_Cube_NearClip", "results/frame2_cube_nearclip.ppm",
                     2'd0, 1'b0, 1'b0,
                     18'sd59396,  18'sd9473,  18'sd26026,
                     18'sd0,      18'sd61584, -18'sd22415,
                     -18'sd27697, 18'sd20314, 18'sd55814,
                     24'sd0, 24'sd0, -24'sd6144);

        // Frame 3: Nexys A7 Board Slab (model_sel=1) tilted pitch=-15, roll=25
        // cos(-15)=0.9659, sin(-15)=-0.2588; cos(25)=0.9063, sin(25)=0.4226
        // R = Ry(-15) * Rx(25)
        //   = [ 0.9659  -0.1094  -0.2346 ] -> [ 63303  -7169 -15373 ]
        //     [ 0.0000   0.9063  -0.4226 ] -> [     0  59396 -27697 ]
        //     [ 0.2588   0.4082   0.8754 ] -> [ 16962  26752  57372 ]
        render_frame("Frame3_Board_Tilt", "results/frame3_board_tilt.ppm",
                     2'd1, 1'b0, 1'b0,
                     18'sd63303, -18'sd7169,  -18'sd15373,
                     18'sd0,      18'sd59396, -18'sd27697,
                     18'sd16962,  18'sd26752,  18'sd57372,
                     24'sd0, 24'sd0, -24'sd16384);

        if (errors == 0 && oob_count == 0) begin
            $display("============================================================");
            $display("ALL tb_render_controller TESTS PASSED (0 errors, 0 OOB)");
            $display("============================================================");
        end else begin
            $display("tb_render_controller FAILED: errors=%0d oob=%0d", errors, oob_count);
            $fatal(1, "tb_render_controller failed");
        end
        $finish;
    end

endmodule
