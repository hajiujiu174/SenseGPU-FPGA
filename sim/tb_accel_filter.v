`timescale 1ns/1ps
module tb_accel_filter;
    reg clk_sys=0, rst=1;
    always #5 clk_sys=~clk_sys;
    task tick;
        begin @(posedge clk_sys); #1; end
    endtask
    initial begin #50_000_000; $fatal(1, "timeout: accel_filter"); end

    reg clear=0, sample=0;
    reg signed [15:0] x=0,y=0,z=0;
    wire update;
    wire signed [15:0] fx,fy,fz;
    accel_filter dut(.*);
    task pulse(input integer a,b,c);
        begin x=a; y=b; z=c; sample=1; tick(); sample=0; end
    endtask
    initial begin tick(); rst=0;
        pulse(0,0,4096);
        if(!update || fx!=0 || fy!=0 || fz!=4096) $fatal(1,"seed");
        pulse(80,-80,4096);
        if(fx!=10 || fy!=-10) $fatal(1,"first IIR step");
        pulse(80,-80,4096);
        if(fx!=19 || fy!=-19) $fatal(1,"signed rounding");
        repeat(64) pulse(80,-80,4096);
        if(fx!=80 || fy!=-80) $fatal(1,"steady-state");
        clear=1; tick(); clear=0; pulse(-32768,32767,-4096);
        if(fx!=-32768 || fy!=32767 || fz!=-4096) $fatal(1,"clear and extreme");
        $display("PASS tb_accel_filter"); $finish;
    end
endmodule
