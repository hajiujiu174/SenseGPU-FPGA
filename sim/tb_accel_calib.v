`timescale 1ns/1ps
module tb_accel_calib;
    reg clk_sys=0, rst=1;
    always #5 clk_sys=~clk_sys;
    task tick;
        begin @(posedge clk_sys); #1; end
    endtask
    initial begin #50_000_000; $fatal(1, "timeout: accel_calib"); end

    reg sample=0, sensor_valid=1, calibrate=0;
    reg signed [15:0] raw_x=0, raw_y=0, raw_z=0;
    wire update, busy, calibrated, calibration_done, calibration_error;
    wire signed [15:0] x,y,z;
    accel_calib dut(.*);
    task pulse(input integer a,b,c);
        begin raw_x=a; raw_y=b; raw_z=c; sample=1; tick(); sample=0; tick(); end
    endtask
    initial begin tick(); rst=0;
        pulse(20,-10,-980);
        wait(update); #1;
        if(x!=41 || y!=-82 || z!=4014) $fatal(1,"map or scale %d %d %d",x,y,z);
        calibrate=1; tick(); calibrate=0;
        repeat(50) pulse(19,-9,-981);
        repeat(50) pulse(20,-10,-980);
        wait(calibration_done); #1;
        if(!calibrated || busy || !calibration_done) $fatal(1,"calibration completion");
        pulse(20,-10,-980);
        wait(update); #1;
        if(x!=0 || y!=0 || z!=4096) $fatal(1,"gravity/offset %d %d %d",x,y,z);
        calibrate=1; tick(); calibrate=0; pulse(20,-10,-980); pulse(70,-10,-980);
        if(busy || !calibration_error || !calibrated) $fatal(1,"moving calibration");
        pulse(20,-10,-980);
        wait(update); #1;
        if(x!=0 || y!=0 || z!=4096) $fatal(1,"failed calibration changed offsets");
        pulse(32767,-32768,-32768);
        wait(update); #1;
        if(x!=32767 || y!=-32768 || z!=32767) $fatal(1,"saturation");
        $display("PASS tb_accel_calib"); $finish;
    end
endmodule
