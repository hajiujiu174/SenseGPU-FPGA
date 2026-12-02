`timescale 1ns/1ps
module tb_cordic;
    reg clk_sys=0, rst=1;
    always #5 clk_sys=~clk_sys;
    task tick;
        begin @(posedge clk_sys); #1; end
    endtask
    initial begin #50_000_000; $fatal(1, "timeout: cordic"); end

    reg in_valid=0, out_ready=0, rotate=0;
    reg signed [16:0] x=0, y=0;
    reg signed [15:0] angle=0;
    wire in_ready, out_valid, error;
    wire signed [15:0] atan_angle;
    wire signed [17:0] cos_value, sin_value;
    cordic dut(.*);
    task send;
        begin in_valid=1; tick(); in_valid=0; wait(out_valid); #1; end
    endtask
    task consume;
        begin repeat(3) tick(); if(!out_valid || in_ready) $fatal(1,"CORDIC backpressure");
              out_ready=1; tick(); out_ready=0; end
    endtask
    task vector(input integer a,b,expected);
        begin
            rotate=0; x=a; y=b; send();
            if(error || $signed(atan_angle) > expected+2 || $signed(atan_angle) < expected-2)
                $fatal(1,"atan2 %d %d: %d, expected %d",a,b,atan_angle,expected);
            consume();
        end
    endtask
    task rotation(input integer a,c,s);
        begin
            rotate=1; angle=a; send();
            if(error || $signed(cos_value)>c+3 || $signed(cos_value)<c-3 ||
               $signed(sin_value)>s+3 || $signed(sin_value)<s-3)
                $fatal(1,"rotate %d: cos=%d sin=%d",a,cos_value,sin_value);
            consume();
        end
    endtask
    initial begin
        tick(); rst=0;
        vector(4000,0,0); vector(0,4000,11520); vector(0,-4000,-11520);
        vector(4000,4000,5760); vector(-4000,4000,17280);
        vector(-4000,-4000,-17280); vector(-4000,0,23040); vector(1,1,5760);
        vector(65535,65535,5760);
        x=0; y=0; send(); if(!error) $fatal(1,"zero vector"); consume();
        rotation(0,65536,0); rotation(3840,56756,32768); rotation(-3840,56756,-32768);
        rotation(15360,-32768,56756); rotation(-15360,-32768,-56756);
        angle=23041; send(); if(!error) $fatal(1,"invalid rotation"); consume();
        $display("PASS tb_cordic"); $finish;
    end
endmodule
