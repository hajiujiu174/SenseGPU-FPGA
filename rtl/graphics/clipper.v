`timescale 1ns / 1ps
// ============================================================================
// Module: clipper
// Description:
//   3D camera-space near/far plane line segment clipper (SenseGPU-FPGA §6.2-6.3).
//   Camera convention:
//     - Right-handed camera space looking along -Z, so depth d = -z_view.
//     - Near plane: d >= D_NEAR (default 1.0 = 24'sd4096, i.e., z <= -4096).
//     - Far  plane: d <= D_FAR  (default 64.0 = 24'sd262144, i.e., z >= -262144).
//   Behavior:
//     - Trivially rejects segments with both endpoints closer than D_NEAR
//       or both endpoints farther than D_FAR (out_visible = 0).
//     - When a segment crosses D_NEAR or D_FAR, computes exact parametric
//       intersection t = (d_plane - d_out) / (d_in - d_out) in Q0.16 using an
//       iterative unsigned divider, and linearly interpolates X and Y onto the
//       clip plane.
//     - Guarantees every visible output has D_NEAR <= -oz0 <= D_FAR and
//       D_NEAR <= -oz1 <= D_FAR, preventing division-by-zero in projection.
// ============================================================================
module clipper #(
    parameter signed [23:0] D_NEAR = 24'sd4096,    // 1.0  in 2^-12 units
    parameter signed [23:0] D_FAR  = 24'sd262144   // 64.0 in 2^-12 units
) (
    input  wire               clk_sys,
    input  wire               rst,

    // Input 3D camera-space line segment
    input  wire               in_valid,
    output wire               in_ready,
    input  wire signed [23:0] ix0, iy0, iz0,
    input  wire signed [23:0] ix1, iy1, iz1,

    // Output clipped 3D camera-space line segment
    output reg                out_valid,
    input  wire               out_ready,
    output reg                out_visible, // 1 = visible segment, 0 = culled
    output reg  signed [23:0] ox0, oy0, oz0,
    output reg  signed [23:0] ox1, oy1, oz1
);

    localparam [3:0] S_IDLE=0,S_NEAR_CHK=1,S_FAR_CHK=2,S_DIV=3,
                     S_INTERP=4,S_OUT=5,S_DIFF=6,S_MUL=7,S_STEP=8;

    reg [3:0] state;
    reg [3:0] return_state; // Where to go after S_INTERP (S_FAR_CHK or S_OUT)
    reg       clip_p0;      // 1: clip endpoint 0, 0: clip endpoint 1
    reg       clip_is_near; // 1: near plane, 0: far plane

    reg signed [23:0] px0, py0, pz0;
    reg signed [23:0] px1, py1, pz1;

    // Iterative unsigned divider for t_q16 = (num << 16) / den
    // Since 0 <= num <= den, quotient fits in 17 bits (0..65536).
    // The restoring remainder is always smaller than the 25-bit divisor.
    reg [24:0] div_rem;
    reg [24:0] div_den;
    reg [40:0] div_num_shift;
    reg [16:0] div_quot;
    reg [5:0]  div_cnt;

    assign in_ready = (state == S_IDLE);

    // Depths d = -z (signed 25-bit to avoid -(-2^23) overflow)
    wire signed [24:0] d0 = -{{1{pz0[23]}}, pz0};
    wire signed [24:0] d1 = -{{1{pz1[23]}}, pz1};
    wire signed [24:0] d_near_s = {{1{D_NEAR[23]}}, D_NEAR};
    wire signed [24:0] d_far_s  = {{1{D_FAR[23]}},  D_FAR};

    // Interpolation combinational math in S_INTERP
    wire signed [24:0] dx_seg = clip_p0 ? ({{1{px1[23]}}, px1} - {{1{px0[23]}}, px0})
                                        : ({{1{px0[23]}}, px0} - {{1{px1[23]}}, px1});
    wire signed [24:0] dy_seg = clip_p0 ? ({{1{py1[23]}}, py1} - {{1{py0[23]}}, py0})
                                        : ({{1{py0[23]}}, py0} - {{1{py1[23]}}, py1});
    wire signed [17:0] t_signed = {1'b0, div_quot}; // 0..65536

    reg signed [24:0] dx_saved,dy_saved,base_x_saved,base_y_saved;
    reg signed [42:0] dx_prod,dy_prod;

    reg signed [24:0] dx_step,dy_step;

    wire signed [24:0] base_x  = clip_p0 ? {{1{px0[23]}}, px0} : {{1{px1[23]}}, px1};
    wire signed [24:0] base_y  = clip_p0 ? {{1{py0[23]}}, py0} : {{1{py1[23]}}, py1};
    wire signed [24:0] new_x25 = base_x_saved + dx_step;
    wire signed [24:0] new_y25 = base_y_saved + dy_step;

    wire signed [23:0] new_x = (new_x25 > 25'sd8388607)  ?  24'sd8388607 :
                               (new_x25 < -25'sd8388608) ? -24'sd8388608 :
                               new_x25[23:0];
    wire signed [23:0] new_y = (new_y25 > 25'sd8388607)  ?  24'sd8388607 :
                               (new_y25 < -25'sd8388608) ? -24'sd8388608 :
                               new_y25[23:0];
    wire signed [23:0] new_z = clip_is_near ? -D_NEAR : -D_FAR;

    // Restoring division next step
    wire [25:0] rem_shifted = {div_rem, div_num_shift[40]};
    wire [26:0] div_diff = {1'b0,rem_shifted}-{2'b0,div_den};
    wire div_ge = !div_diff[26];

    reg [24:0] num_abs;
    reg [24:0] den_abs;

    always @(posedge clk_sys) begin
        if (rst) begin
            state         <= S_IDLE;
            return_state  <= S_OUT;
            out_valid     <= 1'b0;
            out_visible   <= 1'b0;
            ox0 <= 24'sd0; oy0 <= 24'sd0; oz0 <= 24'sd0;
            ox1 <= 24'sd0; oy1 <= 24'sd0; oz1 <= 24'sd0;
            px0 <= 24'sd0; py0 <= 24'sd0; pz0 <= 24'sd0;
            px1 <= 24'sd0; py1 <= 24'sd0; pz1 <= 24'sd0;
            clip_p0       <= 1'b0;
            clip_is_near  <= 1'b1;
            div_rem       <= 41'd0;
            div_den       <= 25'd1;
            div_num_shift <= 41'd0;
            div_quot      <= 17'd0;
            div_cnt       <= 6'd0;
            dx_saved<=0;dy_saved<=0;base_x_saved<=0;base_y_saved<=0;
            dx_prod<=0;dy_prod<=0;dx_step<=0;dy_step<=0;
        end else begin
            case (state)
                S_IDLE: begin
                    out_valid <= 1'b0;
                    if (in_valid) begin
                        px0   <= ix0; py0 <= iy0; pz0 <= iz0;
                        px1   <= ix1; py1 <= iy1; pz1 <= iz1;
                        state <= S_NEAR_CHK;
                    end
                end

                S_NEAR_CHK: begin
                    if (d0 < d_near_s && d1 < d_near_s) begin
                        // Both endpoints behind/closer than near plane -> reject
                        out_visible <= 1'b0;
                        out_valid   <= 1'b1;
                        state       <= S_OUT;
                    end else if (d0 < d_near_s) begin
                        // p0 outside near plane, p1 inside
                        num_abs       = d_near_s - d0;
                        den_abs       = d1 - d0;
                        clip_p0       <= 1'b1;
                        clip_is_near  <= 1'b1;
                        return_state  <= S_FAR_CHK;
                        div_rem       <= 41'd0;
                        div_den       <= den_abs;
                        div_num_shift <= {num_abs, 16'd0};
                        div_quot      <= 17'd0;
                        div_cnt       <= 6'd0;
                        state         <= S_DIV;
                    end else if (d1 < d_near_s) begin
                        // p1 outside near plane, p0 inside
                        num_abs       = d_near_s - d1;
                        den_abs       = d0 - d1;
                        clip_p0       <= 1'b0;
                        clip_is_near  <= 1'b1;
                        return_state  <= S_FAR_CHK;
                        div_rem       <= 41'd0;
                        div_den       <= den_abs;
                        div_num_shift <= {num_abs, 16'd0};
                        div_quot      <= 17'd0;
                        div_cnt       <= 6'd0;
                        state         <= S_DIV;
                    end else begin
                        state <= S_FAR_CHK;
                    end
                end

                S_FAR_CHK: begin
                    if (d0 > d_far_s && d1 > d_far_s) begin
                        // Both endpoints beyond far plane -> reject
                        out_visible <= 1'b0;
                        out_valid   <= 1'b1;
                        state       <= S_OUT;
                    end else if (d0 > d_far_s) begin
                        // p0 beyond far plane, p1 inside
                        num_abs       = d0 - d_far_s;
                        den_abs       = d0 - d1;
                        clip_p0       <= 1'b1;
                        clip_is_near  <= 1'b0;
                        return_state  <= S_OUT;
                        div_rem       <= 41'd0;
                        div_den       <= den_abs;
                        div_num_shift <= {num_abs, 16'd0};
                        div_quot      <= 17'd0;
                        div_cnt       <= 6'd0;
                        state         <= S_DIV;
                    end else if (d1 > d_far_s) begin
                        // p1 beyond far plane, p0 inside
                        num_abs       = d1 - d_far_s;
                        den_abs       = d1 - d0;
                        clip_p0       <= 1'b0;
                        clip_is_near  <= 1'b0;
                        return_state  <= S_OUT;
                        div_rem       <= 41'd0;
                        div_den       <= den_abs;
                        div_num_shift <= {num_abs, 16'd0};
                        div_quot      <= 17'd0;
                        div_cnt       <= 6'd0;
                        state         <= S_DIV;
                    end else begin
                        // Fully inside [D_NEAR, D_FAR]
                        ox0         <= px0; oy0 <= py0; oz0 <= pz0;
                        ox1         <= px1; oy1 <= py1; oz1 <= pz1;
                        out_visible <= 1'b1;
                        out_valid   <= 1'b1;
                        state       <= S_OUT;
                    end
                end

                S_DIV: begin
                    // 41-iteration restoring unsigned division: (num_abs << 16) / den_abs
                    // Since num_abs <= den_abs, quotient is in [0, 65536].
                    if (div_ge) begin
                        div_rem  <= div_diff[24:0];
                        div_quot <= {div_quot[15:0], 1'b1};
                    end else begin
                        div_rem  <= rem_shifted[24:0];
                        div_quot <= {div_quot[15:0], 1'b0};
                    end
                    div_num_shift <= {div_num_shift[39:0], 1'b0};

                    if (div_cnt == 6'd40) begin
                        state <= S_DIFF;
                    end else begin
                        div_cnt <= div_cnt + 6'd1;
                    end
                end

                S_DIFF:begin
                    dx_saved<=dx_seg;dy_saved<=dy_seg;
                    base_x_saved<=base_x;base_y_saved<=base_y;state<=S_MUL;
                end
                S_MUL:begin
                    dx_prod<=dx_saved*t_signed;dy_prod<=dy_saved*t_signed;state<=S_STEP;
                end
                S_STEP:begin
                    dx_step<=(dx_prod+43'sd32768)>>>16;
                    dy_step<=(dy_prod+43'sd32768)>>>16;state<=S_INTERP;
                end
                S_INTERP: begin
                    if (clip_p0) begin
                        px0 <= new_x;
                        py0 <= new_y;
                        pz0 <= new_z;
                    end else begin
                        px1 <= new_x;
                        py1 <= new_y;
                        pz1 <= new_z;
                    end

                    if (return_state == S_OUT) begin
                        ox0 <= clip_p0 ? new_x : px0;
                        oy0 <= clip_p0 ? new_y : py0;
                        oz0 <= clip_p0 ? new_z : pz0;
                        ox1 <= clip_p0 ? px1   : new_x;
                        oy1 <= clip_p0 ? py1   : new_y;
                        oz1 <= clip_p0 ? pz1   : new_z;
                        out_visible <= 1'b1;
                        out_valid   <= 1'b1;
                        state       <= S_OUT;
                    end else begin
                        state <= S_FAR_CHK;
                    end
                end

                S_OUT: begin
                    if (out_valid && out_ready) begin
                        out_valid <= 1'b0;
                        state     <= S_IDLE;
                    end
                end

                default: begin
                    state     <= S_IDLE;
                    out_valid <= 1'b0;
                end
            endcase
        end
    end

endmodule
