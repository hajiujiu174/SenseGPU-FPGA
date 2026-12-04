`timescale 1ns/1ps
module sense_a #(
    parameter integer CLK_HZ = 100_000_000,
    parameter integer SPI_HALF = CLK_HZ/2_000_000,
    parameter integer I2C_QUARTER = CLK_HZ/400_000,
    parameter integer MAP_X = -2, MAP_Y = -1, MAP_Z = -3,
    parameter integer CAL_SAMPLES = 100,
    parameter integer STABLE_SAMPLES = 50,
    // Optional interactive path. Default preserves Group A's quasistatic contract.
    parameter integer RESPONSIVE = 0
)(
    input wire clk_sys, rst, calibrate,
    input wire acl_miso,
    output wire acl_cs_n, acl_sclk, acl_mosi,
    inout wire hygro_scl, hygro_sda, board_scl, board_sda,
    input wire cfg_write,
    input wire signed [15:0] cfg_temp_high, cfg_temp_clear,
    input wire [15:0] cfg_rh_high, cfg_rh_clear,
    output wire cfg_accepted, cfg_rejected,
    output wire update,
    output wire [15:0] flags,
    output wire signed [15:0] raw_x, raw_y, raw_z, roll, pitch, game_x, game_y,
    output wire signed [15:0] env_temp, board_temp,
    output wire [15:0] env_rh,
    output wire signed [15:0] temp_high, temp_clear,
    output wire [15:0] rh_high, rh_clear
);
    wire signed [15:0] sx, sy, sz, x, y, z, fx, fy, fz;
    wire accel_sample, accel_valid, accel_error, cal_sample, cal_busy, calibrated;
    wire cal_done, cal_failed, filtered, stable, tilt_ready, tilt_done, in_range;
    wire signed [15:0] estimated_roll, estimated_pitch;
    reg signed [15:0] tilt_roll, tilt_pitch, control_x, control_y;
    reg signed [15:0] pending_x, pending_y;
    reg tilt_valid, hold;
    reg [31:0] tilt_age;
    wire clear_motion = !accel_valid || calibrate || cal_busy || cal_done;
    wire interactive_ok;
    reg filtered_d;
    always @(posedge clk_sys)if(rst || clear_motion)filtered_d<=0;else filtered_d<=filtered;
    wire accept_tilt = tilt_done && (RESPONSIVE?interactive_ok:stable) && in_range;
    wire start_tilt = RESPONSIVE?(filtered_d && interactive_ok):(filtered && stable);
    wire [15:0] live_flags;

    adxl362_driver #(.SPI_HALF(SPI_HALF), .BOOT_CYCLES(CLK_HZ/20),
        .POLL_CYCLES(CLK_HZ/1000), .NO_DATA_CYCLES(CLK_HZ/10)) accel(
        .clk_sys(clk_sys), .rst(rst), .miso(acl_miso), .cs_n(acl_cs_n),
        .sclk(acl_sclk), .mosi(acl_mosi), .x(sx), .y(sy), .z(sz),
        .update(accel_sample), .valid(accel_valid), .error(accel_error));

    accel_calib #(.MAP_X(MAP_X), .MAP_Y(MAP_Y), .MAP_Z(MAP_Z), .CAL_SAMPLES(CAL_SAMPLES)) cal(
        .clk_sys(clk_sys), .rst(rst), .sample(accel_sample), .sensor_valid(accel_valid),
        .calibrate(calibrate), .raw_x(sx), .raw_y(sy), .raw_z(sz), .update(cal_sample),
        .busy(cal_busy), .calibrated(calibrated), .calibration_done(cal_done),
        .calibration_error(cal_failed), .x(x), .y(y), .z(z));

    accel_filter #(.SHIFT(RESPONSIVE?2:3)) filter_pipe(.clk_sys(clk_sys), .rst(rst), .clear(clear_motion), .sample(cal_sample),
        .x(x), .y(y), .z(z), .update(filtered), .fx(fx), .fy(fy), .fz(fz));

    motion_guard #(.STABLE_SAMPLES(STABLE_SAMPLES)) motion(
        .clk_sys(clk_sys), .rst(rst), .clear(clear_motion), .sample(cal_sample),
        .x(x), .y(y), .z(z), .stable(stable));
    generate if(RESPONSIVE)begin: responsive_gravity
        // No consecutive-stillness delay; reject free fall and gross acceleration.
        motion_guard #(.STABLE_SAMPLES(1),.MAX_DELTA(65535),.MIN_NORM_SQ(8220836),.MAX_NORM_SQ(28353495)) guard(
            .clk_sys(clk_sys),.rst(rst),.clear(clear_motion),.sample(cal_sample),
            .x(x),.y(y),.z(z),.stable(interactive_ok));
    end else begin: strict_gravity
        assign interactive_ok=1'b0;
    end endgenerate

    tilt_estimator #(.FULL_TILT(RESPONSIVE)) tilt(.clk_sys(clk_sys), .rst(rst || clear_motion),
        .in_valid(start_tilt), .in_ready(tilt_ready), .fx(fx), .fy(fy), .fz(fz),
        .out_valid(tilt_done), .out_ready(1'b1), .roll(estimated_roll),
        .pitch(estimated_pitch), .in_range(in_range));

    function signed [15:0] game_axis;
        input signed [15:0] axis;
        begin
            if (axis < -4096) game_axis = 4096;
            else if (axis > 4096) game_axis = -4096;
            else game_axis = -axis;
        end
    endfunction

    always @(posedge clk_sys) begin
        if (rst || clear_motion || (RESPONSIVE && !interactive_ok)) begin
            tilt_roll <= 0; tilt_pitch <= 0; control_x <= 0; control_y <= 0;
            pending_x <= 0; pending_y <= 0;
            tilt_valid <= 0; hold <= 0; tilt_age <= 0;
        end else begin
            if (start_tilt && tilt_ready) begin
                pending_x <= game_axis(fx);
                pending_y <= game_axis(fy);
            end
            if (accept_tilt) begin
                tilt_roll <= estimated_roll;
                tilt_pitch <= estimated_pitch;
                control_x <= pending_x;
                control_y <= pending_y;
                tilt_valid <= 1;
                hold <= 0;
                tilt_age <= 0;
            end else if (tilt_valid) begin
                if ((!RESPONSIVE && !stable) || (tilt_done && !in_range)) hold <= 1;
                if (tilt_age == CLK_HZ-1) begin
                    tilt_valid <= 0;
                    hold <= 0;
                end else tilt_age <= tilt_age + 1'b1;
            end
        end
    end

    wire h_start, h_done, h_bus_error, h_scl_low, h_sda_low, h_sample, h_error;
    wire b_start, b_done, b_bus_error, b_scl_low, b_sda_low, b_sample, b_error;
    wire [6:0] h_addr, b_addr;
    wire [1:0] h_write_count, b_write_count;
    wire [2:0] h_read_count, b_read_count;
    wire [23:0] h_write_data, b_write_data;
    wire [31:0] h_read_data, b_read_data;
    wire signed [15:0] h_temperature, b_temperature, h_temp_live, b_temp_live;
    wire [15:0] h_humidity, h_rh_live;
    wire env_valid, env_stale, board_valid, board_stale, alarm;
    wire signed [15:0] temp_high_live, temp_clear_live;
    wire [15:0] rh_high_live, rh_clear_live;

    assign hygro_scl = h_scl_low ? 1'b0 : 1'bz;
    assign hygro_sda = h_sda_low ? 1'b0 : 1'bz;
    assign board_scl = b_scl_low ? 1'b0 : 1'bz;
    assign board_sda = b_sda_low ? 1'b0 : 1'bz;

    i2c_master #(.QUARTER(I2C_QUARTER), .TIMEOUT(CLK_HZ/1000)) hygro_bus(
        .clk_sys(clk_sys), .rst(rst), .start(h_start), .addr(h_addr),
        .write_count(h_write_count), .write_data(h_write_data), .read_count(h_read_count),
        .read_data(h_read_data), .busy(), .done(h_done), .error(h_bus_error),
        .scl_low(h_scl_low), .sda_low(h_sda_low), .scl(hygro_scl), .sda(hygro_sda));

    i2c_master #(.QUARTER(I2C_QUARTER), .TIMEOUT(CLK_HZ/1000)) board_bus(
        .clk_sys(clk_sys), .rst(rst), .start(b_start), .addr(b_addr),
        .write_count(b_write_count), .write_data(b_write_data), .read_count(b_read_count),
        .read_data(b_read_data), .busy(), .done(b_done), .error(b_bus_error),
        .scl_low(b_scl_low), .sda_low(b_sda_low), .scl(board_scl), .sda(board_sda));

    hygro_driver #(.BOOT_CYCLES(CLK_HZ/50), .PERIOD_CYCLES(CLK_HZ),
        .CONVERT_CYCLES(CLK_HZ/50), .RETRY_CYCLES(CLK_HZ/20)) hygro(
        .clk_sys(clk_sys), .rst(rst), .start(h_start), .addr(h_addr),
        .write_count(h_write_count), .write_data(h_write_data), .read_count(h_read_count),
        .done(h_done), .bus_error(h_bus_error), .read_data(h_read_data),
        .temperature_centi(h_temperature), .humidity_centi(h_humidity),
        .update(h_sample), .error(h_error));

    adt7420_driver #(.FIRST_CYCLES(CLK_HZ/4), .PERIOD_CYCLES(CLK_HZ),
        .RETRY_CYCLES(CLK_HZ/20)) board_sensor(
        .clk_sys(clk_sys), .rst(rst), .start(b_start), .addr(b_addr),
        .write_count(b_write_count), .write_data(b_write_data), .read_count(b_read_count),
        .done(b_done), .bus_error(b_bus_error), .read_data(b_read_data),
        .temperature_centi(b_temperature), .update(b_sample), .error(b_error));

    env_monitor #(.STALE_CYCLES(CLK_HZ*3)) environment(
        .clk_sys(clk_sys), .rst(rst), .env_sample(h_sample), .env_error(h_error),
        .board_sample(b_sample), .board_error(b_error), .temperature_centi(h_temperature),
        .board_temperature_centi(b_temperature), .humidity_centi(h_humidity),
        .cfg_write(cfg_write), .cfg_temp_high(cfg_temp_high), .cfg_temp_clear(cfg_temp_clear),
        .cfg_rh_high(cfg_rh_high), .cfg_rh_clear(cfg_rh_clear), .cfg_accepted(cfg_accepted),
        .cfg_rejected(cfg_rejected), .temp_high(temp_high_live), .temp_clear(temp_clear_live),
        .rh_high(rh_high_live), .rh_clear(rh_clear_live), .env_valid(env_valid),
        .board_valid(board_valid), .env_stale(env_stale), .board_stale(board_stale),
        .alarm(alarm), .env_temp(h_temp_live), .board_temp(b_temp_live), .env_rh(h_rh_live));

    wire have_tilt = tilt_valid && !clear_motion;
    wire have_env = env_valid && !h_error;
    wire have_board = board_valid && !b_error;
    assign live_flags = {1'b0, cal_failed, cal_done, calibrated, cal_busy, board_stale, env_stale,
                         b_error, h_error, accel_error, have_board,
                         (alarm && have_env), have_env, (hold && have_tilt), have_tilt, accel_valid};

    state_snapshot #(.WIDTH(240)) published(
        .clk_sys(clk_sys), .rst(rst), .capture(accel_sample || h_sample || b_sample || tilt_done),
        .live({live_flags, accel_valid ? sx : 16'd0, accel_valid ? sy : 16'd0,
               accel_valid ? sz : 16'd0, have_tilt ? tilt_roll : 16'd0,
               have_tilt ? tilt_pitch : 16'd0, have_tilt ? control_x : 16'd0,
               have_tilt ? control_y : 16'd0, have_env ? h_temp_live : 16'd0,
               have_env ? h_rh_live : 16'd0, have_board ? b_temp_live : 16'd0,
               temp_high_live, temp_clear_live, rh_high_live, rh_clear_live}),
        .snapshot({flags,raw_x,raw_y,raw_z,roll,pitch,game_x,game_y,env_temp,env_rh,
                   board_temp,temp_high,temp_clear,rh_high,rh_clear}), .update(update));
endmodule
