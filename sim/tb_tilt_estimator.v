`timescale 1ns/1ps
module tb_tilt_estimator;
    reg clk_sys=0, rst=1;
    always #5 clk_sys=~clk_sys;
    task tick;
        begin @(posedge clk_sys); #1; end
    endtask
    initial begin #50_000_000; $fatal(1, "timeout: tilt_estimator"); end

    reg in_valid=0,out_ready=0;
    reg signed [15:0] fx=0,fy=0,fz=0;
    wire in_ready,out_valid,in_range;
    wire signed [15:0] roll,pitch;
    tilt_estimator dut(.*);
    task verify(input integer a,b,c,r,p,input bit good);
        begin fx=a; fy=b; fz=c; in_valid=1; tick(); in_valid=0;
            wait(out_valid); #1;
            if(in_range!==good || (good && ($signed(roll)>r+3 || $signed(roll)<r-3 ||
                                          $signed(pitch)>p+3 || $signed(pitch)<p-3)))
                $fatal(1,"angles %d %d range=%b",roll,pitch,in_range);
            repeat(2) tick();
            if(!out_valid || in_ready) $fatal(1,"tilt backpressure");
            out_ready=1; tick(); out_ready=0;
        end
    endtask
    initial begin tick(); rst=0;
        verify(0,0,4096,0,0,1); verify(0,2048,3547,3840,0,1);
        verify(2048,0,3547,0,-3840,1); verify(-2048,0,3547,0,3840,1);
        verify(0,-2048,3547,-3840,0,1); verify(0,4096,0,0,0,0);
        verify(0,0,-4096,0,0,0); verify(0,0,0,0,0,0);
        $display("PASS tb_tilt_estimator"); $finish;
    end
endmodule
