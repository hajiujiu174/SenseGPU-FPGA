`timescale 1ns/1ps
// Registered drivers and loads model C's internal connections for routed timing.
module hud_timing_harness (
    input wire clk_sys, clk_pix,
    input wire rst, rst_pix,
    input wire [15:0] flags, env_temp, board_temp, env_rh, render_fps_centi,
    input wire [1:0] mode,
    input wire [2:0] scene_state,
    input wire [31:0] scene_time_ms,
    input wire vblank_start, hud_de, hud_hs, hud_vs,
    input wire [9:0] hud_x, hud_y,
    input wire [15:0] hud_base_rgb,
    output reg [15:0] hud_rgb,
    output reg hud_de_o, hud_hs_o, hud_vs_o
);
    reg sys_reset, pix_reset, blank;
    reg [15:0] status, env_c, board_c, rh, fps, base;
    reg [1:0] view_mode;
    reg [2:0] game_state;
    reg [31:0] elapsed_ms;
    reg [9:0] x,y;
    reg de,hs,vs;
    wire [15:0] rgb;
    wire out_de,out_hs,out_vs;

    always @(posedge clk_sys) begin
        sys_reset <= rst;
        status <= flags;
        env_c <= env_temp;
        board_c <= board_temp;
        rh <= env_rh;
        fps <= render_fps_centi;
        view_mode <= mode;
        game_state <= scene_state;
        elapsed_ms <= scene_time_ms;
    end
    always @(posedge clk_pix) begin
        pix_reset <= rst_pix;
        blank <= vblank_start;
        base <= hud_base_rgb;
        x <= hud_x; y <= hud_y;
        de <= hud_de; hs <= hud_hs; vs <= hud_vs;
        hud_rgb <= rgb;
        hud_de_o <= out_de; hud_hs_o <= out_hs; hud_vs_o <= out_vs;
    end
    hud_overlay u_hud (
        .clk_sys(clk_sys), .rst(sys_reset), .flags(status), .env_temp(env_c),
        .board_temp(board_c), .env_rh(rh), .mode(view_mode), .scene_state(game_state),
        .scene_time_ms(elapsed_ms), .render_fps_centi(fps), .clk_pix(clk_pix),
        .rst_pix(pix_reset), .vblank_start(blank), .hud_x(x), .hud_y(y),
        .hud_base_rgb(base), .hud_de(de), .hud_hs(hs), .hud_vs(vs), .hud_rgb(rgb),
        .hud_de_o(out_de), .hud_hs_o(out_hs), .hud_vs_o(out_vs)
    );
endmodule
