`timescale 1ns / 1ps
// ============================================================================
// Module: depth_test
// Description:
//   P1 inverse-depth (Z-buffer) test and write controller with 1-cycle
//   synchronous BRAM read latency and same-address write-to-read bypass
//   (hazard forwarding) per SenseGPU-FPGA §6.3.
//
//   Depth convention (Table 6.1):
//     - q is unsigned16 inverse depth (larger q = closer to camera, 0 = far/clear).
//     - Pass rule: new_q > stored_q (strict greater-than; deterministic tie-break
//       where first-drawn wins when equal).
//
//   Hazard protection:
//     - Tracks the previous cycle's Z write (last_wr_valid, last_wr_addr,
//       last_wr_q). If an incoming fragment hits the same address as the
//       just-written pixel while BRAM read is in flight, the forwarded value
//       is used instead of stale BRAM data!
// ============================================================================
module depth_test (
    input  wire        clk_sys,
    input  wire        rst,

    // Depth clear control (writes 0 to all 76800 depth addresses)
    input  wire        z_clear_start,
    output reg         z_clear_done,

    // Fragment input stream from rasterizer
    input  wire        frag_valid,
    output wire        frag_ready,
    input  wire [16:0] frag_addr,
    input  wire [15:0] frag_q,
    input  wire [15:0] frag_color,

    // Single depth-buffer BRAM interface (1-cycle read latency, independent R/W ports)
    output wire [16:0] z_rd_addr,
    input  wire [15:0] z_rd_data,
    output reg         z_wr_en,
    output reg  [16:0] z_wr_addr,
    output reg  [15:0] z_wr_data,

    // Color pixel write stream to C's back framebuffer
    output reg         pix_valid,
    input  wire        pix_ready,
    output reg  [16:0] pix_addr,
    output reg  [15:0] pix_color,

    // Diagnostics
    output wire        busy,
    output reg  [31:0] pass_count,
    output reg  [31:0] fail_count,
    output reg  [31:0] hazard_bypass_count
);

    localparam [1:0] S_IDLE  = 2'd0;
    localparam [1:0] S_CLEAR = 2'd1;
    localparam [1:0] S_WAIT  = 2'd2; // Wait for pix_ready if output stalled

    reg [1:0]  state;
    reg [16:0] clear_addr;

    // Stage 1 pipeline register (aligned with 1-cycle z_rd_data)
    reg        s1_valid;
    reg [16:0] s1_addr;
    reg [15:0] s1_q;
    reg [15:0] s1_color;

    // Last-cycle write forwarding register (handles back-to-back same-address RAW hazard)
    reg        fwd_valid;
    reg [16:0] fwd_addr;
    reg [15:0] fwd_q;

    // Output stall condition: cannot advance Stage 1 if pix_valid && !pix_ready
    wire out_stalled = pix_valid && !pix_ready;

    // Accept new fragment in S_IDLE whenever not stalled
    assign frag_ready = (state == S_IDLE) && !out_stalled;
    assign busy       = (state != S_IDLE) || s1_valid || pix_valid;

    // Hold z_rd_addr on s1_addr if stalled, otherwise drive incoming frag_addr
    assign z_rd_addr  = out_stalled ? s1_addr : frag_addr;

    // Effective stored Z for Stage 1 (with same-address write-to-read bypass)
    wire        hit_fwd   = fwd_valid && (fwd_addr == s1_addr);
    wire [15:0] stored_q  = hit_fwd ? fwd_q : z_rd_data;
    wire        z_pass    = (s1_q > stored_q);

    always @(posedge clk_sys) begin
        if (rst) begin
            state               <= S_IDLE;
            z_clear_done        <= 1'b0;
            clear_addr          <= 17'd0;
            s1_valid            <= 1'b0;
            s1_addr             <= 17'd0;
            s1_q                <= 16'd0;
            s1_color            <= 16'd0;
            fwd_valid           <= 1'b0;
            fwd_addr            <= 17'd0;
            fwd_q               <= 16'd0;
            z_wr_en             <= 1'b0;
            z_wr_addr           <= 17'd0;
            z_wr_data           <= 16'd0;
            pix_valid           <= 1'b0;
            pix_addr            <= 17'd0;
            pix_color           <= 16'd0;
            pass_count          <= 32'd0;
            fail_count          <= 32'd0;
            hazard_bypass_count <= 32'd0;
        end else begin
            z_clear_done <= 1'b0;
            z_wr_en      <= 1'b0;

            case (state)
                S_IDLE: begin
                    if (z_clear_start && !s1_valid && !pix_valid) begin
                        clear_addr          <= 17'd0;
                        fwd_valid           <= 1'b0;
                        pass_count          <= 32'd0;
                        fail_count          <= 32'd0;
                        hazard_bypass_count <= 32'd0;
                        state               <= S_CLEAR;
                    end else if (!out_stalled) begin
                        // Stage 1 -> Output & Z-write
                        if (s1_valid) begin
                            if (hit_fwd) begin
                                hazard_bypass_count <= hazard_bypass_count + 32'd1;
                            end
                            if (z_pass) begin
                                z_wr_en    <= 1'b1;
                                z_wr_addr  <= s1_addr;
                                z_wr_data  <= s1_q;
                                fwd_valid  <= 1'b1;
                                fwd_addr   <= s1_addr;
                                fwd_q      <= s1_q;
                                pix_valid  <= 1'b1;
                                pix_addr   <= s1_addr;
                                pix_color  <= s1_color;
                                pass_count <= pass_count + 32'd1;
                            end else begin
                                pix_valid  <= 1'b0;
                                fwd_valid  <= 1'b0;
                                fail_count <= fail_count + 32'd1;
                            end
                        end else begin
                            pix_valid <= 1'b0;
                            fwd_valid <= 1'b0;
                        end

                        // Stage 0 -> Stage 1
                        if (frag_valid) begin
                            s1_valid <= 1'b1;
                            s1_addr  <= frag_addr;
                            s1_q     <= frag_q;
                            s1_color <= frag_color;
                        end else begin
                            s1_valid <= 1'b0;
                        end
                    end
                    // When out_stalled: hold pix_*, s1_*, and fwd_* unchanged.
                end

                S_CLEAR: begin
                    z_wr_en   <= 1'b1;
                    z_wr_addr <= clear_addr;
                    z_wr_data <= 16'd0;
                    if (clear_addr == 17'd76799) begin
                        z_clear_done <= 1'b1;
                        state        <= S_IDLE;
                    end else begin
                        clear_addr <= clear_addr + 17'd1;
                    end
                end

                default: begin
                    state <= S_IDLE;
                end
            endcase
        end
    end

endmodule
