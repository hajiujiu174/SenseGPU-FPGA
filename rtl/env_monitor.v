`timescale 1ns/1ps
module env_monitor #(
    parameter integer STALE_CYCLES = 300_000_000
)(
    input wire clk_sys, rst,
    input wire env_sample, env_error, board_sample, board_error,
    input wire signed [15:0] temperature_centi, board_temperature_centi,
    input wire [15:0] humidity_centi,
    input wire cfg_write,
    input wire signed [15:0] cfg_temp_high, cfg_temp_clear,
    input wire [15:0] cfg_rh_high, cfg_rh_clear,
    output reg cfg_accepted, cfg_rejected,
    output reg signed [15:0] temp_high, temp_clear,
    output reg [15:0] rh_high, rh_clear,
    output reg env_valid, board_valid, env_stale, board_stale,
    output wire alarm,
    output reg signed [15:0] env_temp, board_temp,
    output reg [15:0] env_rh
);
    reg [31:0] env_age, board_age;
    reg [1:0] streak;
    reg alarm_latched;
    wire cfg_ok = cfg_temp_clear >= -4000 && cfg_temp_high <= 12500 &&
                  cfg_temp_clear < cfg_temp_high && cfg_rh_clear < cfg_rh_high &&
                  cfg_rh_high <= 10000;
    wire apply_cfg = cfg_write && cfg_ok;
    wire candidate = alarm_latched ?
                     temperature_centi <= temp_clear && humidity_centi <= rh_clear :
                     temperature_centi >= temp_high || humidity_centi >= rh_high;
    assign alarm = alarm_latched && env_valid;

    always @(posedge clk_sys) begin
        if (rst) begin
            temp_high <= 3500; temp_clear <= 3300;
            rh_high <= 8000; rh_clear <= 7500;
            cfg_accepted <= 0; cfg_rejected <= 0;
            env_valid <= 0; board_valid <= 0;
            env_stale <= 0; board_stale <= 0;
            env_age <= 0; board_age <= 0;
            env_temp <= 0; env_rh <= 0; board_temp <= 0;
            alarm_latched <= 0;
            streak <= 0;
        end else begin
            cfg_accepted <= apply_cfg;
            cfg_rejected <= cfg_write && !cfg_ok;
            if (apply_cfg) begin
                temp_high <= cfg_temp_high; temp_clear <= cfg_temp_clear;
                rh_high <= cfg_rh_high; rh_clear <= cfg_rh_clear;
                streak <= 0;
            end
            if (env_sample && !env_error) begin
                env_age <= 0;
                env_stale <= 0;
                env_valid <= 1;
                env_temp <= temperature_centi;
                env_rh <= humidity_centi;
                if (!apply_cfg) begin
                    if (!candidate) streak <= 0;
                    else if (streak == 2) begin
                        alarm_latched <= !alarm_latched;
                        streak <= 0;
                    end else streak <= streak + 1'b1;
                end
            end else begin
                if (env_age < STALE_CYCLES) env_age <= env_age + 1'b1;
                if (env_error || env_age >= STALE_CYCLES-1) begin
                    env_valid <= 0;
                    streak <= 0;
                end
                if (env_age >= STALE_CYCLES-1) env_stale <= 1;
            end
            if (board_sample && !board_error) begin
                board_age <= 0;
                board_stale <= 0;
                board_valid <= 1;
                board_temp <= board_temperature_centi;
            end else begin
                if (board_age < STALE_CYCLES) board_age <= board_age + 1'b1;
                if (board_error || board_age >= STALE_CYCLES-1) board_valid <= 0;
                if (board_age >= STALE_CYCLES-1) board_stale <= 1;
            end
        end
    end
endmodule
