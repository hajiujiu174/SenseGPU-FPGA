`timescale 1ns/1ps
module tb_motion_guard;
    reg clk_sys=0, rst=1;
    always #5 clk_sys=~clk_sys;
    task tick;
        begin @(posedge clk_sys); #1; end
    endtask
    initial begin #50_000_000; $fatal(1, "timeout: motion_guard"); end

    reg clear=0, sample=0;
    reg signed [15:0] x=0,y=0,z=4096;
    wire stable;
    motion_guard #(.STABLE_SAMPLES(3)) dut(.*);
    task pulse;
        begin sample=1; tick(); sample=0; tick(); end
    endtask
    initial begin tick(); rst=0;
        repeat(2) pulse(); if(stable) $fatal(1,"early qualification");
        pulse(); if(!stable) $fatal(1,"no qualification");
        x=800; z=4017; pulse(); if(stable) $fatal(1,"near unit-g impulse");
        repeat(3) pulse(); if(!stable) $fatal(1,"did not recover");
        z=0; repeat(6) pulse(); if(stable) $fatal(1,"norm");
        x=-32768; y=-32768; z=-32768; repeat(6) pulse();
        if(stable) $fatal(1,"extreme norm");
        $display("PASS tb_motion_guard"); $finish;
    end
endmodule
