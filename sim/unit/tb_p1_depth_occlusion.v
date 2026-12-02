`timescale 1ns / 1ps
// ============================================================================
// Testbench: tb_p1_depth_occlusion
// Description:
//   P1 Defense Verification: Two Intersecting Triangles with Swapped Draw Order!
//     - Triangle A (RED   0xF800): slopes from NEAR on left (q=50000) to FAR on right (q=15000)
//     - Triangle B (CYAN  0x07FF): slopes from FAR on left  (q=15000) to NEAR on right (q=50000)
//     - They intersect along the vertical center line x=160!
//       * Left of intersection:  A is closer (q_A > q_B) -> MUST show RED
//       * Right of intersection: B is closer (q_B > q_A) -> MUST show CYAN
//   Verification checks:
//     1. Run 1: Draw Triangle A first, then Triangle B. Save color_fb_AB and z_fb_AB.
//     2. Run 2: Clear buffers, draw Triangle B first, then Triangle A. Save color_fb_BA and z_fb_BA.
//     3. Compare ALL 76,800 pixels between Run 1 and Run 2:
//        - Depth buffer MUST match 100% identically at every pixel!
//        - Color buffer MUST match at EVERY pixel where q_A != q_B (only exact tie-line
//          pixels where q_A == q_B may follow deterministic first-drawn rule).
//     4. Also verifies back-to-back same-address RAW depth hazard bypass!
//     5. Exports results/p1_intersect_AB.ppm and results/p1_intersect_BA.ppm.
// ============================================================================
module tb_p1_depth_occlusion;

    reg         clk_sys, rst;

    // Rasterizer inputs
    reg               tri_valid;
    wire              tri_ready;
    reg               cull_backface;
    reg  signed [10:0] x0, y0, x1, y1, x2, y2;
    reg  [15:0]       q0, q1, q2;
    reg  [15:0]       tri_color;

    // Rasterizer -> Depth Test stream (muxable for direct hazard injection test)
    wire              r_frag_valid;
    wire              r_frag_ready;
    wire [8:0]        r_frag_x;
    wire [7:0]        r_frag_y;
    wire [16:0]       r_frag_addr;
    wire [15:0]       r_frag_q;
    wire [15:0]       r_frag_color;
    wire              r_busy, r_done;

    reg               inj_mode;
    reg               inj_valid;
    reg  [16:0]       inj_addr;
    reg  [15:0]       inj_q;
    reg  [15:0]       inj_color;

    wire              dt_frag_valid = inj_mode ? inj_valid : r_frag_valid;
    wire [16:0]       dt_frag_addr  = inj_mode ? inj_addr  : r_frag_addr;
    wire [15:0]       dt_frag_q     = inj_mode ? inj_q     : r_frag_q;
    wire [15:0]       dt_frag_color = inj_mode ? inj_color : r_frag_color;
    wire              dt_frag_ready;
    assign r_frag_ready = inj_mode ? 1'b0 : dt_frag_ready;

    // Depth buffer BRAM (1-cycle synchronous read latency)
    reg               z_clear_start;
    wire              z_clear_done;
    wire [16:0]       z_rd_addr;
    reg  [15:0]       z_rd_data;
    wire              z_wr_en;
    wire [16:0]       z_wr_addr;
    wire [15:0]       z_wr_data;

    // Color framebuffer output
    wire              pix_valid;
    reg               pix_ready;
    wire [16:0]       pix_addr;
    wire [15:0]       pix_color;
    wire              dt_busy;
    wire [31:0]       pass_count, fail_count, hazard_bypass_count;

    rasterizer u_rast (
        .clk_sys       (clk_sys),
        .rst           (rst),
        .in_valid      (tri_valid),
        .in_ready      (tri_ready),
        .cull_backface (cull_backface),
        .x0 (x0), .y0 (y0), .q0 (q0),
        .x1 (x1), .y1 (y1), .q1 (q1),
        .x2 (x2), .y2 (y2), .q2 (q2),
        .tri_color     (tri_color),
        .frag_valid    (r_frag_valid),
        .frag_ready    (r_frag_ready),
        .frag_x        (r_frag_x),
        .frag_y        (r_frag_y),
        .frag_addr     (r_frag_addr),
        .frag_q        (r_frag_q),
        .frag_color    (r_frag_color),
        .busy          (r_busy),
        .done          (r_done)
    );

    depth_test u_dt (
        .clk_sys             (clk_sys),
        .rst                 (rst),
        .z_clear_start       (z_clear_start),
        .z_clear_done        (z_clear_done),
        .frag_valid          (dt_frag_valid),
        .frag_ready          (dt_frag_ready),
        .frag_addr           (dt_frag_addr),
        .frag_q              (dt_frag_q),
        .frag_color          (dt_frag_color),
        .z_rd_addr           (z_rd_addr),
        .z_rd_data           (z_rd_data),
        .z_wr_en             (z_wr_en),
        .z_wr_addr           (z_wr_addr),
        .z_wr_data           (z_wr_data),
        .pix_valid           (pix_valid),
        .pix_ready           (pix_ready),
        .pix_addr            (pix_addr),
        .pix_color           (pix_color),
        .busy                (dt_busy),
        .pass_count          (pass_count),
        .fail_count          (fail_count),
        .hazard_bypass_count (hazard_bypass_count)
    );

    initial clk_sys = 1'b0;
    always #5 clk_sys = ~clk_sys;

    // Simulated BRAMs
    reg [15:0] z_mem   [0:76799];
    reg [15:0] fb_mem  [0:76799];
    reg [15:0] fb_AB   [0:76799];
    reg [15:0] z_AB    [0:76799];

    // Synchronous BRAM read (1-cycle latency) & write
    always @(posedge clk_sys) begin
        z_rd_data <= z_mem[z_rd_addr];
        if (z_wr_en) begin
            z_mem[z_wr_addr] <= z_wr_data;
        end
        if (pix_valid && pix_ready) begin
            fb_mem[pix_addr] <= pix_color;
        end
    end

    integer errors;
    integer i;
    integer diff_z, diff_col, diff_non_tie;

    task clear_buffers;
        integer k;
        begin
            for (k = 0; k < 76800; k = k + 1) fb_mem[k] = 16'h0841;
            @(negedge clk_sys);
            z_clear_start = 1'b1;
            @(posedge clk_sys);
            @(negedge clk_sys);
            z_clear_start = 1'b0;
            while (!z_clear_done) @(posedge clk_sys);
            @(negedge clk_sys);
        end
    endtask

    task draw_triangle;
        input signed [10:0] ix0, iy0, ix1, iy1, ix2, iy2;
        input [15:0]        iq0, iq1, iq2;
        input [15:0]        icol;
        begin
            @(negedge clk_sys);
            while (!tri_ready) @(negedge clk_sys);
            x0 = ix0; y0 = iy0; q0 = iq0;
            x1 = ix1; y1 = iy1; q1 = iq1;
            x2 = ix2; y2 = iy2; q2 = iq2;
            tri_color = icol;
            tri_valid = 1'b1;
            @(posedge clk_sys);
            @(negedge clk_sys);
            tri_valid = 1'b0;
            while (!r_done) @(posedge clk_sys);
            // Wait for depth_test pipeline to drain
            while (dt_busy) @(posedge clk_sys);
            @(negedge clk_sys);
        end
    endtask

    task dump_ppm;
        input [8*48-1:0] filename;
        integer fd, idx, r8, g8, b8;
        reg [15:0] c;
        begin
            fd = $fopen(filename, "w");
            $fwrite(fd, "P3\n320 240\n255\n");
            for (idx = 0; idx < 76800; idx = idx + 1) begin
                c  = fb_mem[idx];
                r8 = {c[15:11], c[15:13]};
                g8 = {c[10:5],  c[10:9]};
                b8 = {c[4:0],   c[4:2]};
                $fwrite(fd, "%0d %0d %0d\n", r8, g8, b8);
            end
            $fclose(fd);
        end
    endtask

    initial begin
        $dumpfile("results/tb_p1_depth_occlusion.vcd");
        $dumpvars(0, tb_p1_depth_occlusion);

        errors        = 0;
        rst           = 1'b1;
        tri_valid     = 1'b0;
        cull_backface = 1'b0;
        z_clear_start = 1'b0;
        pix_ready     = 1'b1;
        inj_mode      = 1'b0;
        inj_valid     = 1'b0;
        inj_addr      = 17'd0;
        inj_q         = 16'd0;
        inj_color     = 16'd0;

        repeat (4) @(posedge clk_sys);
        @(negedge clk_sys);
        rst = 1'b0;

        // --------------------------------------------------------------------
        // Test 1: Same-address back-to-back RAW hazard bypass check
        //   Cycle N:   addr=1000, q=40000, color=RED  (passes over 0)
        //   Cycle N+1: addr=1000, q=20000, color=BLUE (MUST FAIL via bypass!)
        //   Without bypass, Cycle N+1 would read stale 0 and wrongly overwrite RED!
        // --------------------------------------------------------------------
        clear_buffers();
        inj_mode = 1'b1;
        @(negedge clk_sys);
        inj_valid = 1'b1; inj_addr = 17'd1000; inj_q = 16'd40000; inj_color = 16'hF800;
        @(posedge clk_sys);
        @(negedge clk_sys);
        inj_valid = 1'b1; inj_addr = 17'd1000; inj_q = 16'd20000; inj_color = 16'h001F;
        @(posedge clk_sys);
        @(negedge clk_sys);
        inj_valid = 1'b0;
        repeat (5) @(posedge clk_sys);

        if (fb_mem[1000] !== 16'hF800 || z_mem[1000] !== 16'd40000 || hazard_bypass_count == 32'd0) begin
            $display("[FAIL] Test1_RAW_Hazard: fb=0x%04h z=%0d bypass=%0d (exp 0xF800, 40000, >=1)",
                     fb_mem[1000], z_mem[1000], hazard_bypass_count);
            errors = errors + 1;
        end else begin
            $display("[PASS] Test1_RAW_Hazard: same-address bypass prevented stale-Z overwrite (fb=0x%04h, z=%0d, bypass=%0d)",
                     fb_mem[1000], z_mem[1000], hazard_bypass_count);
        end
        inj_mode = 1'b0;

        // --------------------------------------------------------------------
        // Test 2: Intersecting Triangles - Order A then B
        //   Tri A (RED  0xF800): (60,40,q=50000), (260,120,q=15000), (60,200,q=50000)
        //   Tri B (CYAN 0x07FF): (260,40,q=50000), (260,200,q=50000), (60,120,q=15000)
        // --------------------------------------------------------------------
        clear_buffers();
        draw_triangle(11'sd60,  11'sd40,  11'sd260, 11'sd120, 11'sd60,  11'sd200,
                      16'd50000, 16'd15000, 16'd50000, 16'hF800);
        draw_triangle(11'sd260, 11'sd40,  11'sd260, 11'sd200, 11'sd60,  11'sd120,
                      16'd50000, 16'd50000, 16'd15000, 16'h07FF);
        $display("[INFO] Order A->B: pass=%0d, fail=%0d", pass_count, fail_count);
        dump_ppm("results/p1_intersect_AB.ppm");

        for (i = 0; i < 76800; i = i + 1) begin
            fb_AB[i] = fb_mem[i];
            z_AB[i]  = z_mem[i];
        end

        // --------------------------------------------------------------------
        // Test 3: Intersecting Triangles - Swapped Order B then A
        // --------------------------------------------------------------------
        clear_buffers();
        draw_triangle(11'sd260, 11'sd40,  11'sd260, 11'sd200, 11'sd60,  11'sd120,
                      16'd50000, 16'd50000, 16'd15000, 16'h07FF);
        draw_triangle(11'sd60,  11'sd40,  11'sd260, 11'sd120, 11'sd60,  11'sd200,
                      16'd50000, 16'd15000, 16'd50000, 16'hF800);
        $display("[INFO] Order B->A: pass=%0d, fail=%0d", pass_count, fail_count);
        dump_ppm("results/p1_intersect_BA.ppm");

        // Compare Order A->B vs Order B->A across all 76800 pixels
        diff_z       = 0;
        diff_col     = 0;
        diff_non_tie = 0;
        for (i = 0; i < 76800; i = i + 1) begin
            if (z_mem[i] !== z_AB[i]) diff_z = diff_z + 1;
            if (fb_mem[i] !== fb_AB[i]) begin
                diff_col = diff_col + 1;
                // Only exact tie-line x==160 has q_A == q_B; anywhere else is a bug!
                if ((i % 320) != 160) diff_non_tie = diff_non_tie + 1;
            end
        end

        // Spot-check overlap region:
        // (130, 120): left of x=160 -> A is closer -> MUST be RED (0xF800) in both orders
        // (190, 120): right of x=160 -> B is closer -> MUST be CYAN (0x07FF) in both orders
        if (fb_AB[120*320 + 130] !== 16'hF800 || fb_mem[120*320 + 130] !== 16'hF800) begin
            $display("[FAIL] Overlap left (130,120) expected RED 0xF800, got AB=0x%04h BA=0x%04h",
                     fb_AB[120*320 + 130], fb_mem[120*320 + 130]);
            errors = errors + 1;
        end
        if (fb_AB[120*320 + 190] !== 16'h07FF || fb_mem[120*320 + 190] !== 16'h07FF) begin
            $display("[FAIL] Overlap right (190,120) expected CYAN 0x07FF, got AB=0x%04h BA=0x%04h",
                     fb_AB[120*320 + 190], fb_mem[120*320 + 190]);
            errors = errors + 1;
        end
        if (diff_z != 0 || diff_non_tie != 0) begin
            $display("[FAIL] Order-independence check failed: diff_z=%0d, diff_non_tie=%0d (tie_line_diffs=%0d)",
                     diff_z, diff_non_tie, diff_col - diff_non_tie);
            errors = errors + 1;
        end else begin
            $display("[PASS] Test2/3_Order_Independence: diff_z=0, diff_non_tie=0 (exact q_A==q_B tie-line pixels=%0d)",
                     diff_col);
        end

        if (errors == 0) begin
            $display("============================================================");
            $display("ALL tb_p1_depth_occlusion TESTS PASSED (0 errors)");
            $display("============================================================");
        end else begin
            $display("tb_p1_depth_occlusion FAILED with %0d error(s)", errors);
            $fatal(1, "tb_p1_depth_occlusion failed");
        end
        $finish;
    end

endmodule
