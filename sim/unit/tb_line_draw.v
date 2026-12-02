`timescale 1ns / 1ps
// ============================================================================
// Testbench: tb_line_draw
// Verification coverage:
//   Case 1: Horizontal line (10,20) -> (13,20)
//           Checks exactly 4 pixels with addresses 6410, 6411, 6412, 6413.
//   Case 2: Shallow positive diagonal (10,20) -> (15,22)
//   Case 3: Steep negative diagonal (15,25) -> (12,18) (reversed endpoints)
//   Case 4: Vertical reversed line (100,50) -> (100,45)
//   Case 5: Single point (50,60) -> (50,60) -> exactly 1 pixel, addr 19250
//   Case 6: Backpressure test (pix_ready = 0 intermittently)
//           Checks that pix_valid, pix_x, pix_y, pix_addr, pix_color stay
//           strictly constant during stall cycles and no pixel is dropped or duplicated.
//   Case 7: Screen boundary corners (0,0) -> (319,239)
//           Checks every address is within [0, 76799] and endpoints match.
// ============================================================================
module tb_line_draw;

    reg         clk_sys;
    reg         rst;

    reg         in_valid;
    wire        in_ready;
    reg  [8:0]  x0;
    reg  [7:0]  y0;
    reg  [8:0]  x1;
    reg  [7:0]  y1;
    reg  [15:0] color;

    wire        pix_valid;
    reg         pix_ready;
    wire [8:0]  pix_x;
    wire [7:0]  pix_y;
    wire [16:0] pix_addr;
    wire [15:0] pix_color;
    wire        busy;
    wire        done;

    line_draw dut (
        .clk_sys   (clk_sys),
        .rst       (rst),
        .in_valid  (in_valid),
        .in_ready  (in_ready),
        .x0        (x0),
        .y0        (y0),
        .x1        (x1),
        .y1        (y1),
        .color     (color),
        .pix_valid (pix_valid),
        .pix_ready (pix_ready),
        .pix_x     (pix_x),
        .pix_y     (pix_y),
        .pix_addr  (pix_addr),
        .pix_color (pix_color),
        .busy      (busy),
        .done      (done)
    );

    initial clk_sys = 1'b0;
    always #5 clk_sys = ~clk_sys; // 100 MHz

    integer errors;
    integer pix_count;
    integer expected_addr [0:511];
    integer expected_x    [0:511];
    integer expected_y    [0:511];
    integer expected_len;

    // Reference Bresenham model in testbench
    task compute_ref_line;
        input integer rx0, ry0, rx1, ry1;
        integer rdx, rdy, rsx, rsy, rerr, re2;
        integer cx, cy;
        begin
            rdx = (rx1 >= rx0) ? (rx1 - rx0) : (rx0 - rx1);
            rdy = -((ry1 >= ry0) ? (ry1 - ry0) : (ry0 - ry1));
            rsx = (rx0 <= rx1) ? 1 : -1;
            rsy = (ry0 <= ry1) ? 1 : -1;
            rerr = rdx + rdy;
            cx = rx0;
            cy = ry0;
            expected_len = 0;

            while (1) begin
                expected_x[expected_len]    = cx;
                expected_y[expected_len]    = cy;
                expected_addr[expected_len] = cy * 320 + cx;
                expected_len = expected_len + 1;
                if (cx == rx1 && cy == ry1) begin
                    disable compute_ref_line;
                end
                re2 = 2 * rerr;
                if (re2 >= rdy) begin
                    rerr = rerr + rdy;
                    cx   = cx + rsx;
                end
                if (re2 <= rdx) begin
                    rerr = rerr + rdx;
                    cy   = cy + rsy;
                end
            end
        end
    endtask

    // Clean synchronous monitor task for line verification
    task run_line_checked;
        input [8*48-1:0] case_name;
        input [8:0]      tx0;
        input [7:0]      ty0;
        input [8:0]      tx1;
        input [7:0]      ty1;
        input [15:0]     tcolor;
        input            enable_stall;

        integer cyc;
        integer done_seen;
        reg        was_stalled;
        reg [8:0]  saved_x;
        reg [7:0]  saved_y;
        reg [16:0] saved_addr;
        reg [15:0] saved_color;
        begin
            compute_ref_line(tx0, ty0, tx1, ty1);

            @(negedge clk_sys);
            while (!in_ready) @(negedge clk_sys);
            in_valid  = 1'b1;
            x0        = tx0;
            y0        = ty0;
            x1        = tx1;
            y1        = ty1;
            color     = tcolor;
            pix_ready = 1'b1;

            @(posedge clk_sys); // DUT latches inputs on this edge
            @(negedge clk_sys);
            in_valid = 1'b0;

            pix_count   = 0;
            done_seen   = 0;
            was_stalled = 1'b0;
            cyc         = 0;

            while (!done_seen && cyc < 5000) begin
                // Set pix_ready on negedge (well before posedge)
                if (enable_stall) begin
                    pix_ready = ((cyc % 3) == 0) ? 1'b1 : 1'b0;
                end else begin
                    pix_ready = 1'b1;
                end

                #1; // After negedge settles, check pre-posedge signals
                if (was_stalled) begin
                    if (!pix_valid || pix_x !== saved_x || pix_y !== saved_y ||
                        pix_addr !== saved_addr || pix_color !== saved_color) begin
                        $display("[FAIL] %0s: Signal changed during pix_ready=0 stall! got valid=%b (%0d,%0d) addr=%0d col=0x%04h, expected (%0d,%0d) addr=%0d col=0x%04h",
                                 case_name, pix_valid, pix_x, pix_y, pix_addr, pix_color,
                                 saved_x, saved_y, saved_addr, saved_color);
                        errors = errors + 1;
                    end
                end

                // Check transfer occurring at upcoming posedge
                if (pix_valid && pix_ready) begin
                    if (pix_addr > 17'd76799) begin
                        $display("[FAIL] %0s: Address out of range: %0d", case_name, pix_addr);
                        errors = errors + 1;
                    end
                    if (pix_count < expected_len) begin
                        if (pix_x !== expected_x[pix_count] ||
                            pix_y !== expected_y[pix_count] ||
                            pix_addr !== expected_addr[pix_count] ||
                            pix_color !== tcolor) begin
                            $display("[FAIL] %0s pixel[%0d]: got (%0d,%0d) addr=%0d col=0x%04h, expected (%0d,%0d) addr=%0d col=0x%04h",
                                     case_name, pix_count, pix_x, pix_y, pix_addr, pix_color,
                                     expected_x[pix_count], expected_y[pix_count],
                                     expected_addr[pix_count], tcolor);
                            errors = errors + 1;
                        end
                    end else begin
                        $display("[FAIL] %0s: Extra pixel[%0d] emitted: (%0d,%0d) addr=%0d",
                                 case_name, pix_count, pix_x, pix_y, pix_addr);
                        errors = errors + 1;
                    end
                    pix_count   = pix_count + 1;
                    was_stalled = 1'b0;
                end else if (pix_valid && !pix_ready) begin
                    was_stalled = 1'b1;
                    saved_x     = pix_x;
                    saved_y     = pix_y;
                    saved_addr  = pix_addr;
                    saved_color = pix_color;
                end else begin
                    was_stalled = 1'b0;
                end

                @(posedge clk_sys);
                @(negedge clk_sys);
                if (done) begin
                    done_seen = 1;
                end
                cyc = cyc + 1;
            end

            if (!done_seen) begin
                $display("[FAIL] %0s: Timeout waiting for done!", case_name);
                errors = errors + 1;
            end
            if (pix_count !== expected_len) begin
                $display("[FAIL] %0s: Pixel count mismatch! got %0d, expected %0d",
                         case_name, pix_count, expected_len);
                errors = errors + 1;
            end else if (done_seen) begin
                $display("[PASS] %0s: (%0d,%0d)->(%0d,%0d), pixels=%0d, first_addr=%0d, last_addr=%0d, stall=%0d",
                         case_name, tx0, ty0, tx1, ty1, pix_count,
                         expected_addr[0], expected_addr[expected_len-1], enable_stall);
            end
        end
    endtask

    initial begin
        $dumpfile("results/tb_line_draw.vcd");
        $dumpvars(0, tb_line_draw);

        errors    = 0;
        rst       = 1'b1;
        in_valid  = 1'b0;
        x0        = 9'd0;
        y0        = 8'd0;
        x1        = 9'd0;
        y1        = 8'd0;
        color     = 16'h0000;
        pix_ready = 1'b1;

        repeat (4) @(posedge clk_sys);
        @(negedge clk_sys);
        rst = 1'b0;

        // Case 1: Required self-check (10,20) -> (13,20), 4 pixels, addr 6410..6413
        run_line_checked("Case1_Horiz_6410_6413", 9'd10, 8'd20, 9'd13, 8'd20, 16'hF800, 1'b0);

        // Case 2: Shallow positive diagonal
        run_line_checked("Case2_Diag_Shallow",    9'd10, 8'd20, 9'd17, 8'd23, 16'h07E0, 1'b0);

        // Case 3: Steep negative diagonal (reversed endpoints)
        run_line_checked("Case3_Diag_Rev_Steep",  9'd30, 8'd40, 9'd25, 8'd28, 16'h001F, 1'b0);

        // Case 4: Reversed horizontal & vertical
        run_line_checked("Case4_Horiz_Reversed",  9'd13, 8'd20, 9'd10, 8'd20, 16'hFFE0, 1'b0);
        run_line_checked("Case4_Vert_Reversed",   9'd100, 8'd50, 9'd100, 8'd45, 16'h07FF, 1'b0);

        // Case 5: Single point (50,60) -> (50,60), addr 19250
        run_line_checked("Case5_Single_Point",    9'd50, 8'd60, 9'd50, 8'd60, 16'hFFFF, 1'b0);

        // Case 6: Backpressure ready=0 hold verification
        run_line_checked("Case6_Backpressure",    9'd10, 8'd20, 9'd20, 8'd27, 16'hF81F, 1'b1);

        // Case 7: Full-screen diagonal (0,0) -> (319,239)
        run_line_checked("Case7_Full_Diagonal",   9'd0,  8'd0,  9'd319, 8'd239, 16'hAAAA, 1'b0);

        if (errors == 0) begin
            $display("============================================================");
            $display("ALL tb_line_draw TESTS PASSED (0 errors)");
            $display("============================================================");
        end else begin
            $display("============================================================");
            $display("tb_line_draw FAILED with %0d error(s)", errors);
            $display("============================================================");
            $fatal(1, "tb_line_draw failed");
        end

        $finish;
    end

endmodule
