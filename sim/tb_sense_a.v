`timescale 1ns/1ps
module tb_sense_a;
    reg clk_sys=0, rst=1;
    always #5 clk_sys=~clk_sys;
    task tick;
        begin @(posedge clk_sys); #1; end
    endtask
    initial begin #50_000_000; $fatal(1, "timeout: sense_a"); end

    reg calibrate=0, data_ready=1, hygro_enabled=1;
    reg signed [15:0] sx=0,sy=0,sz=-1000;
    wire acl_miso,acl_cs_n,acl_sclk,acl_mosi;
    tri1 hygro_scl,hygro_sda,board_scl,board_sda;
    wire update,cfg_accepted,cfg_rejected;
    wire [15:0] flags,env_rh,rh_high,rh_clear;
    wire signed [15:0] raw_x,raw_y,raw_z,roll,pitch,game_x,game_y,env_temp,board_temp;
    wire signed [15:0] temp_high,temp_clear;

    sense_a #(.CLK_HZ(100_000),.SPI_HALF(3),.I2C_QUARTER(5),.STABLE_SAMPLES(4),
              .CAL_SAMPLES(4)) dut(
        .clk_sys(clk_sys),.rst(rst),.calibrate(calibrate),.acl_miso(acl_miso),
        .acl_cs_n(acl_cs_n),.acl_sclk(acl_sclk),.acl_mosi(acl_mosi),
        .hygro_scl(hygro_scl),.hygro_sda(hygro_sda),.board_scl(board_scl),.board_sda(board_sda),
        .cfg_write(1'b0),.cfg_temp_high(16'sd0),.cfg_temp_clear(16'sd0),
        .cfg_rh_high(16'd0),.cfg_rh_clear(16'd0),.cfg_accepted(cfg_accepted),
        .cfg_rejected(cfg_rejected),.update(update),.flags(flags),
        .raw_x(raw_x),.raw_y(raw_y),.raw_z(raw_z),.roll(roll),.pitch(pitch),
        .game_x(game_x),.game_y(game_y),.env_temp(env_temp),.env_rh(env_rh),.board_temp(board_temp),
        .temp_high(temp_high),.temp_clear(temp_clear),.rh_high(rh_high),.rh_clear(rh_clear));
    adxl362_model accel(.cs_n(acl_cs_n),.sclk(acl_sclk),.mosi(acl_mosi),.miso(acl_miso),
        .id_bad(1'b0),.data_ready(data_ready),.x(sx),.y(sy),.z(sz),.configured());
    i2c_sensor_model #(.HYGRO(1)) hygro(.scl(hygro_scl),.sda(hygro_sda),.enabled(hygro_enabled),
        .bad_id(1'b0),.raw(32'h8000c000),.configured(),.reads());
    i2c_sensor_model board(.scl(board_scl),.sda(board_sda),.enabled(1'b1),
        .bad_id(1'b0),.raw(32'h00000c80),.configured(),.reads());
    initial begin tick(); rst=0;
        wait(flags[1]); #1;
        if (roll!=0 || pitch!=0 || raw_z!=-1000) $fatal(1,"horizontal snapshot");
        calibrate=1; tick(); calibrate=0;
        wait(flags[11]); wait(!flags[11]); wait(flags[12] && flags[1]); #1;
        sy=-500; sz=-866;
        wait(flags[2]); #1;
        if(!flags[1] || pitch!=0 || game_x!=0) $fatal(1,"hold old result");
        wait(!flags[2] && pitch < -3800); #1;
        if(!flags[1] || game_x > -2000 || roll!=0) $fatal(1,"filtered tilt/negative control");
        wait(flags[3] && flags[5]); #1;
        if(env_temp!=4250 || env_rh!=7500 || board_temp!=2500 || temp_high!=3500)
            $fatal(1,"sensor snapshot %d %d %d",env_temp,env_rh,board_temp);
        wait(flags[4]); #1;
        hygro_enabled=0;
        wait(flags[7]); wait(!flags[3]); #1;
        if(env_temp!=0 || env_rh!=0 || !flags[5] || board_temp!=2500 || flags[4])
            $fatal(1,"isolated bus failure");
        data_ready=0;
        wait(!flags[0]); #1;
        if(flags[1] || flags[2] || raw_z!=0 || pitch!=0)
            $fatal(1,"sensor loss invalidation");
        $display("PASS tb_sense_a"); $finish;
    end
endmodule
