`timescale 1ns / 1ps
// ============================================================================
// Testbench: tb_model_rom
// Verifies Unit Cube (model_sel=0) and Board Slab (model_sel=1) vertices & edges.
// ============================================================================
module tb_model_rom;

    reg               clk_sys;
    reg  [1:0]        model_sel;
    wire [7:0]        num_vertices;
    wire [7:0]        num_edges;
    reg  [7:0]        vtx_idx;
    wire signed [23:0] vtx_x, vtx_y, vtx_z;
    reg  [7:0]        edge_idx;
    wire [7:0]        edge_v0, edge_v1;
    wire [15:0]       edge_color;

    model_rom dut (
        .clk_sys      (clk_sys),
        .model_sel    (model_sel),
        .num_vertices (num_vertices),
        .num_edges    (num_edges),
        .vtx_idx      (vtx_idx),
        .vtx_x        (vtx_x),
        .vtx_y        (vtx_y),
        .vtx_z        (vtx_z),
        .edge_idx     (edge_idx),
        .edge_v0      (edge_v0),
        .edge_v1      (edge_v1),
        .edge_color   (edge_color)
    );

    initial clk_sys = 1'b0;
    always #5 clk_sys = ~clk_sys;

    integer errors;
    integer i;

    initial begin
        $dumpfile("results/tb_model_rom.vcd");
        $dumpvars(0, tb_model_rom);

        errors    = 0;
        model_sel = 2'd0;
        vtx_idx   = 8'd0;
        edge_idx  = 8'd0;

        @(negedge clk_sys);
        if (num_vertices !== 8'd8 || num_edges !== 8'd12) begin
            $display("[FAIL] Cube metadata mismatch: v=%0d e=%0d", num_vertices, num_edges);
            errors = errors + 1;
        end

        // Verify all 8 cube vertices have |x|=|y|=|z|=4096
        for (i = 0; i < 8; i = i + 1) begin
            @(negedge clk_sys);
            vtx_idx = i[7:0];
            @(posedge clk_sys);
            #1;
            if ((vtx_x !== 24'sd4096 && vtx_x !== -24'sd4096) ||
                (vtx_y !== 24'sd4096 && vtx_y !== -24'sd4096) ||
                (vtx_z !== 24'sd4096 && vtx_z !== -24'sd4096)) begin
                $display("[FAIL] Cube vtx[%0d] unexpected: (%0d, %0d, %0d)", i, vtx_x, vtx_y, vtx_z);
                errors = errors + 1;
            end
        end

        // Verify all 12 cube edges have valid distinct vertex indices and non-zero color
        for (i = 0; i < 12; i = i + 1) begin
            @(negedge clk_sys);
            edge_idx = i[7:0];
            @(posedge clk_sys);
            #1;
            if (edge_v0 >= 8'd8 || edge_v1 >= 8'd8 || edge_v0 == edge_v1 || edge_color == 16'h0000) begin
                $display("[FAIL] Cube edge[%0d] invalid: %0d->%0d col=0x%04h", i, edge_v0, edge_v1, edge_color);
                errors = errors + 1;
            end
        end

        // Verify model_sel=1 (Board slab): vtx 0 should be (-6144, -1024, +4096)
        @(negedge clk_sys);
        model_sel = 2'd1;
        vtx_idx   = 8'd0;
        @(posedge clk_sys);
        #1;
        if (vtx_x !== -24'sd6144 || vtx_y !== -24'sd1024 || vtx_z !== 24'sd4096) begin
            $display("[FAIL] Board vtx[0] unexpected: (%0d, %0d, %0d)", vtx_x, vtx_y, vtx_z);
            errors = errors + 1;
        end else begin
            $display("[PASS] Board slab vtx[0] = (%0d, %0d, %0d)", vtx_x, vtx_y, vtx_z);
        end

        if (errors == 0) begin
            $display("ALL tb_model_rom TESTS PASSED (0 errors)");
        end else begin
            $display("tb_model_rom FAILED with %0d error(s)", errors);
            $fatal(1, "tb_model_rom failed");
        end
        $finish;
    end

endmodule
