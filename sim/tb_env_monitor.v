`timescale 1ns/1ps
module tb_env_monitor;
    reg clk_sys=0, rst=1;
    always #5 clk_sys=~clk_sys;
    task tick;
        begin @(posedge clk_sys); #1; end
    endtask
    initial begin #50_000_000; $fatal(1, "timeout: env_monitor"); end

    reg env_sample=0, env_error=0, board_sample=0, board_error=0, cfg_write=0;
    reg signed [15:0] temperature_centi=0,board_temperature_centi=-625;
    reg [15:0] humidity_centi=0;
    reg signed [15:0] cfg_temp_high=3000,cfg_temp_clear=2800;
    reg [15:0] cfg_rh_high=7000,cfg_rh_clear=6500;
    wire cfg_accepted,cfg_rejected,env_valid,board_valid,env_stale,board_stale,alarm;
    wire signed [15:0] temp_high,temp_clear,env_temp,board_temp;
    wire [15:0] rh_high,rh_clear,env_rh;
    env_monitor #(.STALE_CYCLES(15)) dut(.*);
    task pulse(input integer t,h);
        begin temperature_centi=t; humidity_centi=h; env_sample=1; tick();
              env_sample=0; tick(); end
    endtask
    initial begin tick(); rst=0;
        board_sample=1; tick(); board_sample=0;
        if(!board_valid || board_temp!=-625) $fatal(1,"negative board temperature");
        pulse(3500,7000); pulse(3499,7999); pulse(3499,8000); pulse(3500,7300);
        if(alarm) $fatal(1,"nonconsecutive escalation");
        pulse(3500,7300); if(!alarm || !env_valid || env_rh!=7300) $fatal(1,"alarm set");
        repeat(4) pulse(3400,7400); if(!alarm) $fatal(1,"hysteresis");
        repeat(3) pulse(3300,7500); if(alarm) $fatal(1,"alarm clear");
        cfg_write=1; tick(); cfg_write=0;
        if(!cfg_accepted || temp_high!=3000) $fatal(1,"configuration");
        cfg_temp_clear=3100; cfg_write=1; tick(); cfg_write=0;
        if(!cfg_rejected || temp_clear!=2800) $fatal(1,"bad configuration");
        pulse(3000,6500); env_error=1; tick(); env_error=0;
        if(env_valid || alarm) $fatal(1,"bus error");
        repeat(2) pulse(3000,6500); if(alarm) $fatal(1,"bus error reset streak");
        pulse(3000,6500); if(!alarm) $fatal(1,"configured threshold");
        repeat(15) tick();
        if(env_valid || !env_stale || board_valid || !board_stale || alarm)
            $fatal(1,"expiry");
        pulse(2800,6500); if(!env_valid || env_stale) $fatal(1,"restore freshness");
        $display("PASS tb_env_monitor"); $finish;
    end
endmodule
