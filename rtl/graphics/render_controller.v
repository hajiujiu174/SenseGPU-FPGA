`timescale 1ns / 1ps
// ============================================================================
// Module: render_controller
// Description:
//   Group B wireframe 3D rendering pipeline controller.
//   Pipeline:
//     model_rom -> vertex_transform -> clipper (3D near/far)
//               -> projection -> screen_clipper (2D 320x240)
//               -> line_draw -> C's framebuffer write port (valid/ready)
//   Handshake with C (Framebuffer):
//     - Outputs pix_valid, pix_addr (0..76799), pix_color (RGB565).
//     - Transfers occur strictly when (pix_valid && pix_ready).
//     - Optional back-buffer clear pass (clear_en=1 writes bg_color to 0..76799).
//     - render_done pulses high for 1 cycle ONLY AFTER the final pixel of the
//       frame has been accepted (pix_valid && pix_ready).
// ============================================================================
module render_controller (
    input  wire               clk_sys,
    input  wire               rst,

    // Frame control & scene parameters (latched on frame_start)
    input  wire               frame_start,
    input  wire               clear_en,
    input  wire [15:0]        bg_color,
    input  wire [1:0]         model_sel,

    // 3x3 Rotation matrix from A / mode_controller (signed18, scale 2^-16)
    input  wire signed [17:0] r00, r01, r02,
    input  wire signed [17:0] r10, r11, r12,
    input  wire signed [17:0] r20, r21, r22,

    // Translation vector (signed24, scale 2^-12)
    input  wire signed [23:0] tx,
    input  wire signed [23:0] ty,
    input  wire signed [23:0] tz,

    // Pixel write stream to C's back framebuffer
    output wire               pix_valid,
    input  wire               pix_ready,
    output wire [16:0]        pix_addr,
    output wire [15:0]        pix_color,

    // Status & performance counters
    output wire               busy,
    output reg                render_done,
    output reg  [7:0]         edges_drawn,
    output reg  [7:0]         edges_culled,
    output reg  [31:0]        pixels_written
);

    localparam [3:0] S_IDLE        = 4'd0;
    localparam [3:0] S_CLEAR       = 4'd1;
    localparam [3:0] S_VTX_REQ     = 4'd2;
    localparam [3:0] S_VTX_XFORM   = 4'd3;
    localparam [3:0] S_VTX_WAIT    = 4'd4;
    localparam [3:0] S_EDGE_REQ    = 4'd5;
    localparam [3:0] S_CLIP3D_START= 4'd6;
    localparam [3:0] S_CLIP3D_WAIT = 4'd7;
    localparam [3:0] S_PROJ0_WAIT  = 4'd8;
    localparam [3:0] S_PROJ1_START = 4'd9;
    localparam [3:0] S_PROJ1_WAIT  = 4'd10;
    localparam [3:0] S_SCLIP_WAIT  = 4'd11;
    localparam [3:0] S_LINE_WAIT   = 4'd12;
    localparam [3:0] S_DONE        = 4'd13;

    reg [3:0]  state;

    // Latched frame snapshot
    reg [1:0]         model_sel_r;
    reg [15:0]        bg_color_r;
    reg signed [17:0] m00, m01, m02, m10, m11, m12, m20, m21, m22;
    reg signed [23:0] tx_r, ty_r, tz_r;

    // Clear counter
    reg [16:0] clear_addr;

    // Vertex cache (up to 16 vertices for P0 models)
    reg signed [23:0] cam_x [0:15];
    reg signed [23:0] cam_y [0:15];
    reg signed [23:0] cam_z [0:15];

    reg [7:0]  vtx_cnt;
    reg [7:0]  edge_cnt;
    reg [15:0] cur_edge_color;

    // Clipped 3D endpoints & projected 2D endpoints
    reg signed [23:0] c3_x0, c3_y0, c3_z0;
    reg signed [23:0] c3_x1, c3_y1, c3_z1;
    reg signed [23:0] p2_x0, p2_y0;
    reg signed [23:0] p2_x1, p2_y1;

    assign busy = (state != S_IDLE);

    // ------------------------------------------------------------------------
    // Submodule 1: model_rom
    // ------------------------------------------------------------------------
    wire [7:0]        rom_num_vtx;
    wire [7:0]        rom_num_edges;
    wire signed [23:0] rom_vx, rom_vy, rom_vz;
    wire [7:0]        rom_ev0, rom_ev1;
    wire [15:0]       rom_ecol;

    model_rom u_model_rom (
        .clk_sys      (clk_sys),
        .model_sel    (model_sel_r),
        .num_vertices (rom_num_vtx),
        .num_edges    (rom_num_edges),
        .vtx_idx      (vtx_cnt),
        .vtx_x        (rom_vx),
        .vtx_y        (rom_vy),
        .vtx_z        (rom_vz),
        .edge_idx     (edge_cnt),
        .edge_v0      (rom_ev0),
        .edge_v1      (rom_ev1),
        .edge_color   (rom_ecol)
    );

    // ------------------------------------------------------------------------
    // Submodule 2: vertex_transform
    // ------------------------------------------------------------------------
    reg               xf_in_valid;
    wire              xf_in_ready;
    wire              xf_out_valid;
    wire signed [23:0] xf_cx, xf_cy, xf_cz;
    wire              xf_ovf;

    vertex_transform u_vtx_xform (
        .clk_sys   (clk_sys),
        .rst       (rst),
        .in_valid  (xf_in_valid),
        .in_ready  (xf_in_ready),
        .vx        (rom_vx),
        .vy        (rom_vy),
        .vz        (rom_vz),
        .r00       (m00), .r01 (m01), .r02 (m02),
        .r10       (m10), .r11 (m11), .r12 (m12),
        .r20       (m20), .r21 (m21), .r22 (m22),
        .tx        (tx_r), .ty (ty_r), .tz (tz_r),
        .out_valid (xf_out_valid),
        .out_ready (1'b1),
        .cx        (xf_cx),
        .cy        (xf_cy),
        .cz        (xf_cz),
        .overflow  (xf_ovf)
    );

    // ------------------------------------------------------------------------
    // Submodule 3: 3D near/far clipper
    // ------------------------------------------------------------------------
    reg               c3_in_valid;
    wire              c3_in_ready;
    wire              c3_out_valid;
    wire              c3_out_vis;
    wire signed [23:0] c3_ox0, c3_oy0, c3_oz0;
    wire signed [23:0] c3_ox1, c3_oy1, c3_oz1;

    wire signed [23:0] e_v0x = cam_x[rom_ev0[3:0]];
    wire signed [23:0] e_v0y = cam_y[rom_ev0[3:0]];
    wire signed [23:0] e_v0z = cam_z[rom_ev0[3:0]];
    wire signed [23:0] e_v1x = cam_x[rom_ev1[3:0]];
    wire signed [23:0] e_v1y = cam_y[rom_ev1[3:0]];
    wire signed [23:0] e_v1z = cam_z[rom_ev1[3:0]];

    clipper u_clipper (
        .clk_sys     (clk_sys),
        .rst         (rst),
        .in_valid    (c3_in_valid),
        .in_ready    (c3_in_ready),
        .ix0         (e_v0x), .iy0 (e_v0y), .iz0 (e_v0z),
        .ix1         (e_v1x), .iy1 (e_v1y), .iz1 (e_v1z),
        .out_valid   (c3_out_valid),
        .out_ready   (1'b1),
        .out_visible (c3_out_vis),
        .ox0         (c3_ox0), .oy0 (c3_oy0), .oz0 (c3_oz0),
        .ox1         (c3_ox1), .oy1 (c3_oy1), .oz1 (c3_oz1)
    );

    // ------------------------------------------------------------------------
    // Submodule 4: projection
    // ------------------------------------------------------------------------
    reg               proj_in_valid;
    wire              proj_in_ready;
    reg  signed [23:0] proj_cx, proj_cy, proj_cz;
    wire              proj_out_valid;
    wire signed [23:0] proj_sx_q8, proj_sy_q8;
    wire [15:0]       proj_inv_z;
    wire              proj_err;

    projection u_projection (
        .clk_sys      (clk_sys),
        .rst          (rst),
        .in_valid     (proj_in_valid),
        .in_ready     (proj_in_ready),
        .cx           (proj_cx),
        .cy           (proj_cy),
        .cz           (proj_cz),
        .out_valid    (proj_out_valid),
        .out_ready    (1'b1),
        .sx_q8        (proj_sx_q8),
        .sy_q8        (proj_sy_q8),
        .inv_z_q      (proj_inv_z),
        .div_zero_err (proj_err)
    );

    // ------------------------------------------------------------------------
    // Submodule 5: 2D screen_clipper
    // ------------------------------------------------------------------------
    reg               sc_in_valid;
    wire              sc_in_ready;
    wire              sc_out_valid;
    wire              sc_out_vis;
    wire [8:0]        sc_ox0, sc_ox1;
    wire [7:0]        sc_oy0, sc_oy1;

    screen_clipper u_screen_clipper (
        .clk_sys     (clk_sys),
        .rst         (rst),
        .in_valid    (sc_in_valid),
        .in_ready    (sc_in_ready),
        .sx0_q8      (p2_x0), .sy0_q8 (p2_y0),
        .sx1_q8      (p2_x1), .sy1_q8 (p2_y1),
        .out_valid   (sc_out_valid),
        .out_ready   (1'b1),
        .out_visible (sc_out_vis),
        .ox0         (sc_ox0), .oy0 (sc_oy0),
        .ox1         (sc_ox1), .oy1 (sc_oy1)
    );

    // ------------------------------------------------------------------------
    // Submodule 6: line_draw
    // ------------------------------------------------------------------------
    reg               ld_in_valid;
    wire              ld_in_ready;
    reg  [8:0]        ld_x0, ld_x1;
    reg  [7:0]        ld_y0, ld_y1;
    wire              ld_pix_valid;
    wire [8:0]        ld_pix_x;
    wire [7:0]        ld_pix_y;
    wire [16:0]       ld_pix_addr;
    wire [15:0]       ld_pix_color;
    wire              ld_busy;
    wire              ld_done;

    line_draw u_line_draw (
        .clk_sys   (clk_sys),
        .rst       (rst),
        .in_valid  (ld_in_valid),
        .in_ready  (ld_in_ready),
        .x0        (ld_x0),
        .y0        (ld_y0),
        .x1        (ld_x1),
        .y1        (ld_y1),
        .color     (cur_edge_color),
        .pix_valid (ld_pix_valid),
        .pix_ready (pix_ready),
        .pix_x     (ld_pix_x),
        .pix_y     (ld_pix_y),
        .pix_addr  (ld_pix_addr),
        .pix_color (ld_pix_color),
        .busy      (ld_busy),
        .done      (ld_done)
    );

    // Pixel write port mux: S_CLEAR writes background; otherwise line_draw drives
    wire clear_active = (state == S_CLEAR);
    assign pix_valid = clear_active ? 1'b1       : ld_pix_valid;
    assign pix_addr  = clear_active ? clear_addr : ld_pix_addr;
    assign pix_color = clear_active ? bg_color_r : ld_pix_color;

    // ------------------------------------------------------------------------
    // Main Frame FSM
    // ------------------------------------------------------------------------
    always @(posedge clk_sys) begin
        if (rst) begin
            state          <= S_IDLE;
            render_done    <= 1'b0;
            edges_drawn    <= 8'd0;
            edges_culled   <= 8'd0;
            pixels_written <= 32'd0;
            model_sel_r    <= 2'd0;
            bg_color_r     <= 16'h0000;
            clear_addr     <= 17'd0;
            vtx_cnt        <= 8'd0;
            edge_cnt       <= 8'd0;
            cur_edge_color <= 16'hFFFF;
            xf_in_valid    <= 1'b0;
            c3_in_valid    <= 1'b0;
            proj_in_valid  <= 1'b0;
            sc_in_valid    <= 1'b0;
            ld_in_valid    <= 1'b0;
            m00 <= 18'sd65536; m01 <= 18'sd0; m02 <= 18'sd0;
            m10 <= 18'sd0; m11 <= 18'sd65536; m12 <= 18'sd0;
            m20 <= 18'sd0; m21 <= 18'sd0; m22 <= 18'sd65536;
            tx_r <= 24'sd0; ty_r <= 24'sd0; tz_r <= -24'sd16384;
            c3_x0 <= 24'sd0; c3_y0 <= 24'sd0; c3_z0 <= 24'sd0;
            c3_x1 <= 24'sd0; c3_y1 <= 24'sd0; c3_z1 <= 24'sd0;
            p2_x0 <= 24'sd0; p2_y0 <= 24'sd0;
            p2_x1 <= 24'sd0; p2_y1 <= 24'sd0;
            proj_cx <= 24'sd0; proj_cy <= 24'sd0; proj_cz <= 24'sd0;
            ld_x0 <= 9'd0; ld_y0 <= 8'd0; ld_x1 <= 9'd0; ld_y1 <= 8'd0;
        end else begin
            // Default 1-cycle strobes low
            render_done   <= 1'b0;
            xf_in_valid   <= 1'b0;
            c3_in_valid   <= 1'b0;
            proj_in_valid <= 1'b0;
            sc_in_valid   <= 1'b0;
            ld_in_valid   <= 1'b0;

            // Count every accepted pixel write
            if (pix_valid && pix_ready) begin
                pixels_written <= pixels_written + 32'd1;
            end

            case (state)
                S_IDLE: begin
                    if (frame_start) begin
                        model_sel_r    <= model_sel;
                        bg_color_r     <= bg_color;
                        m00 <= r00; m01 <= r01; m02 <= r02;
                        m10 <= r10; m11 <= r11; m12 <= r12;
                        m20 <= r20; m21 <= r21; m22 <= r22;
                        tx_r <= tx; ty_r <= ty; tz_r <= tz;
                        edges_drawn    <= 8'd0;
                        edges_culled   <= 8'd0;
                        pixels_written <= 32'd0;
                        clear_addr     <= 17'd0;
                        vtx_cnt        <= 8'd0;
                        edge_cnt       <= 8'd0;
                        if (clear_en) begin
                            state <= S_CLEAR;
                        end else begin
                            state <= S_VTX_REQ;
                        end
                    end
                end

                S_CLEAR: begin
                    if (pix_ready) begin
                        if (clear_addr == 17'd76799) begin
                            state <= S_VTX_REQ;
                        end else begin
                            clear_addr <= clear_addr + 17'd1;
                        end
                    end
                end

                // Wait 1 cycle for synchronous model_rom vertex read
                S_VTX_REQ: begin
                    state <= S_VTX_XFORM;
                end

                S_VTX_XFORM: begin
                    if (xf_in_ready) begin
                        xf_in_valid <= 1'b1;
                        state       <= S_VTX_WAIT;
                    end
                end

                S_VTX_WAIT: begin
                    if (xf_out_valid) begin
                        cam_x[vtx_cnt[3:0]] <= xf_cx;
                        cam_y[vtx_cnt[3:0]] <= xf_cy;
                        cam_z[vtx_cnt[3:0]] <= xf_cz;
                        if (vtx_cnt + 8'd1 >= rom_num_vtx) begin
                            edge_cnt <= 8'd0;
                            state    <= S_EDGE_REQ;
                        end else begin
                            vtx_cnt <= vtx_cnt + 8'd1;
                            state   <= S_VTX_REQ;
                        end
                    end
                end

                // Wait 1 cycle for synchronous model_rom edge read
                S_EDGE_REQ: begin
                    state <= S_CLIP3D_START;
                end

                S_CLIP3D_START: begin
                    if (c3_in_ready) begin
                        cur_edge_color <= rom_ecol;
                        c3_in_valid    <= 1'b1;
                        state          <= S_CLIP3D_WAIT;
                    end
                end

                S_CLIP3D_WAIT: begin
                    if (c3_out_valid) begin
                        if (!c3_out_vis) begin
                            edges_culled <= edges_culled + 8'd1;
                            if (edge_cnt + 8'd1 >= rom_num_edges) begin
                                state <= S_DONE;
                            end else begin
                                edge_cnt <= edge_cnt + 8'd1;
                                state    <= S_EDGE_REQ;
                            end
                        end else begin
                            c3_x0         <= c3_ox0; c3_y0 <= c3_oy0; c3_z0 <= c3_oz0;
                            c3_x1         <= c3_ox1; c3_y1 <= c3_oy1; c3_z1 <= c3_oz1;
                            proj_cx       <= c3_ox0; proj_cy <= c3_oy0; proj_cz <= c3_oz0;
                            proj_in_valid <= 1'b1;
                            state         <= S_PROJ0_WAIT;
                        end
                    end
                end

                S_PROJ0_WAIT: begin
                    if (proj_out_valid) begin
                        p2_x0 <= proj_sx_q8;
                        p2_y0 <= proj_sy_q8;
                        state <= S_PROJ1_START;
                    end
                end

                S_PROJ1_START: begin
                    if (proj_in_ready) begin
                        proj_cx       <= c3_x1;
                        proj_cy       <= c3_y1;
                        proj_cz       <= c3_z1;
                        proj_in_valid <= 1'b1;
                        state         <= S_PROJ1_WAIT;
                    end
                end

                S_PROJ1_WAIT: begin
                    if (proj_out_valid) begin
                        p2_x1       <= proj_sx_q8;
                        p2_y1       <= proj_sy_q8;
                        sc_in_valid <= 1'b1;
                        state       <= S_SCLIP_WAIT;
                    end
                end

                S_SCLIP_WAIT: begin
                    if (sc_out_valid) begin
                        if (!sc_out_vis) begin
                            edges_culled <= edges_culled + 8'd1;
                            if (edge_cnt + 8'd1 >= rom_num_edges) begin
                                state <= S_DONE;
                            end else begin
                                edge_cnt <= edge_cnt + 8'd1;
                                state    <= S_EDGE_REQ;
                            end
                        end else begin
                            ld_x0       <= sc_ox0;
                            ld_y0       <= sc_oy0;
                            ld_x1       <= sc_ox1;
                            ld_y1       <= sc_oy1;
                            ld_in_valid <= 1'b1;
                            state       <= S_LINE_WAIT;
                        end
                    end
                end

                S_LINE_WAIT: begin
                    if (ld_done) begin
                        edges_drawn <= edges_drawn + 8'd1;
                        if (edge_cnt + 8'd1 >= rom_num_edges) begin
                            state <= S_DONE;
                        end else begin
                            edge_cnt <= edge_cnt + 8'd1;
                            state    <= S_EDGE_REQ;
                        end
                    end
                end

                S_DONE: begin
                    // All edges and their last pixels have been accepted by C
                    render_done <= 1'b1;
                    state       <= S_IDLE;
                end

                default: begin
                    state <= S_IDLE;
                end
            endcase
        end
    end

endmodule
