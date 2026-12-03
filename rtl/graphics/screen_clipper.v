`timescale 1ns / 1ps
// ============================================================================
// Module: screen_clipper
// Description:
//   2D screen-space line segment clipper (Cohen-Sutherland iterative clipping)
//   for 320x240 framebuffer:
//     - Input:  signed24 Q15.8 screen coordinates (sx0_q8, sy0_q8, sx1_q8, sy1_q8)
//     - Output: integer screen coordinates ox0, ox1 in [0, 319],
//               oy0, oy1 in [0, 239], guaranteed within valid framebuffer bounds!
//     - If segment lies completely outside [0, 319] x [0, 239], out_visible = 0.
//   Uses iterative unsigned restoring division (100% synthesizable).
// ============================================================================
module screen_clipper #(
    parameter signed [23:0] X_MIN = 24'sd0,
    parameter signed [23:0] X_MAX = 24'sd319,
    parameter signed [23:0] Y_MIN = 24'sd0,
    parameter signed [23:0] Y_MAX = 24'sd239
) (
    input  wire               clk_sys,
    input  wire               rst,

    // Input projected endpoints (signed24, scale 1/256 px)
    input  wire               in_valid,
    output wire               in_ready,
    input  wire signed [23:0] sx0_q8, sy0_q8,
    input  wire signed [23:0] sx1_q8, sy1_q8,

    // Output clipped integer endpoints (0..319, 0..239)
    output reg                out_valid,
    input  wire               out_ready,
    output reg                out_visible,
    output reg  [8:0]         ox0,
    output reg  [7:0]         oy0,
    output reg  [8:0]         ox1,
    output reg  [7:0]         oy1
);

    localparam [2:0] S_IDLE   = 3'd0;
    localparam [2:0] S_CHECK  = 3'd1;
    localparam [2:0] S_DIV    = 3'd2;
    localparam [2:0] S_APPLY  = 3'd3;
    localparam [2:0] S_OUT    = 3'd4;
    localparam [2:0] S_ABS    = 3'd5;
    localparam [2:0] S_MUL    = 3'd6;
    localparam [2:0] S_SETUP  = 3'd7;

    reg [2:0] state;

    // Integer coordinates during clipping (signed 17-bit handles +/-65535 px)
    reg signed [16:0] x0, y0, x1, y1;
    reg [3:0]         iter_cnt;

    // Which endpoint & edge we are clipping
    reg        clip_p0;
    reg [1:0]  clip_edge; // 0: LEFT(X_MIN), 1: RIGHT(X_MAX), 2: TOP(Y_MIN), 3: BOTTOM(Y_MAX)
    reg        res_neg;
    reg signed [16:0] base_coord;

    // 34-bit restoring unsigned divider for |delta_other * delta_clip| / |delta_axis|
    reg [33:0] div_rem;
    reg [33:0] div_num;
    reg [17:0] div_den;
    reg [33:0] div_quot;
    reg [5:0]  div_cnt;

    assign in_ready = (state == S_IDLE);

    // Round Q8 input to nearest integer pixel: (val + 128) >>> 8
    wire signed [23:0] rx0_24 = (sx0_q8 + 24'sd128) >>> 8;
    wire signed [23:0] ry0_24 = (sy0_q8 + 24'sd128) >>> 8;
    wire signed [23:0] rx1_24 = (sx1_q8 + 24'sd128) >>> 8;
    wire signed [23:0] ry1_24 = (sy1_q8 + 24'sd128) >>> 8;

    // Clamp to signed 17-bit safe range [-32768, 32767]
    function signed [16:0] sat17;
        input signed [23:0] v;
        begin
            if (v > 24'sd32767)       sat17 = 17'sd32767;
            else if (v < -24'sd32768) sat17 = -17'sd32768;
            else                      sat17 = v[16:0];
        end
    endfunction

    // Signed 17-bit screen bounds (avoid unsigned bit-select pitfall in Verilog)
    localparam signed [16:0] X_MIN_S = 17'sd0;
    localparam signed [16:0] X_MAX_S = 17'sd319;
    localparam signed [16:0] Y_MIN_S = 17'sd0;
    localparam signed [16:0] Y_MAX_S = 17'sd239;

    // Cohen-Sutherland outcodes: [3]=BOTTOM(y>239), [2]=TOP(y<0), [1]=RIGHT(x>319), [0]=LEFT(x<0)
    wire [3:0] code0 = { (y0 > Y_MAX_S), (y0 < Y_MIN_S), (x0 > X_MAX_S), (x0 < X_MIN_S) };
    wire [3:0] code1 = { (y1 > Y_MAX_S), (y1 < Y_MIN_S), (x1 > X_MAX_S), (x1 < X_MIN_S) };

    wire [3:0] code_out = (code0 != 4'b0000) ? code0 : code1;

    wire signed [17:0] dx_s = {x1[16], x1} - {x0[16], x0};
    wire signed [17:0] dy_s = {y1[16], y1} - {y0[16], y0};

    // Combinational divider step
    wire [33:0] rem_sh  = {div_rem[32:0], div_num[33]};
    wire [33:0] den_ext = {16'd0, div_den};
    wire        div_ge  = (rem_sh >= den_ext);

    // Clamp final result to integer screen bounds
    wire [8:0] final_x0 = (x0 < 0) ? 9'd0 : (x0 > 17'sd319) ? 9'd319 : x0[8:0];
    wire [7:0] final_y0 = (y0 < 0) ? 8'd0 : (y0 > 17'sd239) ? 8'd239 : y0[7:0];
    wire [8:0] final_x1 = (x1 < 0) ? 9'd0 : (x1 > 17'sd319) ? 9'd319 : x1[8:0];
    wire [7:0] final_y1 = (y1 < 0) ? 8'd0 : (y1 > 17'sd239) ? 8'd239 : y1[7:0];

    // Temporary signed variables for setup inside S_CHECK
    reg signed [17:0] num_a, num_b, den_s;
    reg [17:0]        abs_a, abs_b, abs_d;
    reg signed [35:0] prod_ab;
    reg signed [17:0] step_signed;
    reg signed [17:0] next_coord;

    always @(posedge clk_sys) begin
        if (rst) begin
            state       <= S_IDLE;
            out_valid   <= 1'b0;
            out_visible <= 1'b0;
            ox0 <= 9'd0; oy0 <= 8'd0;
            ox1 <= 9'd0; oy1 <= 8'd0;
            x0 <= 17'sd0; y0 <= 17'sd0;
            x1 <= 17'sd0; y1 <= 17'sd0;
            iter_cnt    <= 4'd0;
            clip_p0     <= 1'b0;
            clip_edge   <= 2'd0;
            res_neg     <= 1'b0;
            base_coord  <= 17'sd0;
            div_rem     <= 34'd0;
            div_num     <= 34'd0;
            div_den     <= 18'd1;
            div_quot    <= 34'd0;
            div_cnt     <= 6'd0;
            num_a<=0;num_b<=0;den_s<=0;abs_a<=0;abs_b<=0;abs_d<=0;prod_ab<=0;
        end else begin
            case (state)
                S_IDLE: begin
                    out_valid <= 1'b0;
                    if (in_valid) begin
                        x0       <= sat17(rx0_24);
                        y0       <= sat17(ry0_24);
                        x1       <= sat17(rx1_24);
                        y1       <= sat17(ry1_24);
                        iter_cnt <= 4'd0;
                        state    <= S_CHECK;
                    end
                end

                S_CHECK: begin
                    if ((code0 | code1) == 4'b0000) begin
                        // Trivially accept
                        ox0         <= final_x0;
                        oy0         <= final_y0;
                        ox1         <= final_x1;
                        oy1         <= final_y1;
                        out_visible <= 1'b1;
                        out_valid   <= 1'b1;
                        state       <= S_OUT;
                    end else if ((code0 & code1) != 4'b0000 || iter_cnt >= 4'd8) begin
                        // Trivially reject (or safety iteration cap)
                        out_visible <= 1'b0;
                        out_valid   <= 1'b1;
                        state       <= S_OUT;
                    end else begin
                        iter_cnt <= iter_cnt + 4'd1;
                        clip_p0  <= (code0 != 4'b0000);

                        if (code_out[3]) begin
                            // BOTTOM: y = Y_MAX, compute x = x0 + dx * (Y_MAX - y0) / dy
                            clip_edge  <= 2'd3;
                            base_coord <= x0;
                            num_a <= dx_s;
                            num_b <= {Y_MAX_S[16], Y_MAX_S} - {y0[16], y0};
                            den_s <= dy_s;
                        end else if (code_out[2]) begin
                            // TOP: y = Y_MIN, compute x = x0 + dx * (Y_MIN - y0) / dy
                            clip_edge  <= 2'd2;
                            base_coord <= x0;
                            num_a <= dx_s;
                            num_b <= {Y_MIN_S[16], Y_MIN_S} - {y0[16], y0};
                            den_s <= dy_s;
                        end else if (code_out[1]) begin
                            // RIGHT: x = X_MAX, compute y = y0 + dy * (X_MAX - x0) / dx
                            clip_edge  <= 2'd1;
                            base_coord <= y0;
                            num_a <= dy_s;
                            num_b <= {X_MAX_S[16], X_MAX_S} - {x0[16], x0};
                            den_s <= dx_s;
                        end else begin
                            // LEFT: x = X_MIN, compute y = y0 + dy * (X_MIN - x0) / dx
                            clip_edge  <= 2'd0;
                            base_coord <= y0;
                            num_a <= dy_s;
                            num_b <= {X_MIN_S[16], X_MIN_S} - {x0[16], x0};
                            den_s <= dx_s;
                        end

                        state <= S_ABS;
                    end
                end
                S_ABS: begin
                        if (den_s == 18'sd0) begin
                            out_visible <= 1'b0;
                            out_valid   <= 1'b1;
                            state       <= S_OUT;
                        end else begin
                            abs_a   <= num_a[17] ? (~num_a + 18'd1) : num_a;
                            abs_b   <= num_b[17] ? (~num_b + 18'd1) : num_b;
                            abs_d   <= den_s[17] ? (~den_s + 18'd1) : den_s;
                            res_neg <= num_a[17] ^ num_b[17] ^ den_s[17];
                            state <= S_MUL;
                        end
                end
                S_MUL: begin prod_ab<=abs_a*abs_b;state<=S_SETUP;end
                S_SETUP: begin
                            div_rem  <= 34'd0;
                            div_num  <= prod_ab[33:0]+{17'd0,abs_d[17:1]};
                            div_den  <= abs_d;
                            div_quot <= 34'd0;
                            div_cnt  <= 6'd0;
                            state    <= S_DIV;
                end

                S_DIV: begin
                    if (div_ge) begin
                        div_rem  <= rem_sh - den_ext;
                        div_quot <= {div_quot[32:0], 1'b1};
                    end else begin
                        div_rem  <= rem_sh;
                        div_quot <= {div_quot[32:0], 1'b0};
                    end
                    div_num <= {div_num[32:0], 1'b0};

                    if (div_cnt == 6'd33) begin
                        state <= S_APPLY;
                    end else begin
                        div_cnt <= div_cnt + 6'd1;
                    end
                end

                S_APPLY: begin
                    step_signed = res_neg ? -$signed({1'b0, div_quot[16:0]})
                                          :  $signed({1'b0, div_quot[16:0]});
                    next_coord  = {base_coord[16], base_coord} + step_signed;

                    if (clip_p0) begin
                        case (clip_edge)
                            2'd0: begin x0 <= X_MIN[16:0]; y0 <= next_coord[16:0]; end
                            2'd1: begin x0 <= X_MAX[16:0]; y0 <= next_coord[16:0]; end
                            2'd2: begin y0 <= Y_MIN[16:0]; x0 <= next_coord[16:0]; end
                            2'd3: begin y0 <= Y_MAX[16:0]; x0 <= next_coord[16:0]; end
                        endcase
                    end else begin
                        case (clip_edge)
                            2'd0: begin x1 <= X_MIN[16:0]; y1 <= next_coord[16:0]; end
                            2'd1: begin x1 <= X_MAX[16:0]; y1 <= next_coord[16:0]; end
                            2'd2: begin y1 <= Y_MIN[16:0]; x1 <= next_coord[16:0]; end
                            2'd3: begin y1 <= Y_MAX[16:0]; x1 <= next_coord[16:0]; end
                        endcase
                    end
                    state <= S_CHECK;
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
