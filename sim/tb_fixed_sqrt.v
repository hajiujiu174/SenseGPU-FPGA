`timescale 1ns/1ps
module tb_fixed_sqrt;
    reg clk_sys=0, rst=1;
    always #5 clk_sys=~clk_sys;
    task tick;
        begin @(posedge clk_sys); #1; end
    endtask
    initial begin #50_000_000; $fatal(1, "timeout: fixed_sqrt"); end

    reg in_valid=0, out_ready=0;
    reg [31:0] radicand;
    wire out_valid, in_ready;
    wire [15:0] root;
    fixed_sqrt dut(.*);
    task verify(input [31:0] value, input [15:0] expected);
        begin
            radicand=value; in_valid=1; tick(); in_valid=0;
            wait(out_valid); #1;
            if(root!==expected || in_ready) $fatal(1,"sqrt %h -> %d",value,root);
            repeat(3) tick();
            if(!out_valid || root!==expected) $fatal(1,"sqrt backpressure");
            out_ready=1; tick(); out_ready=0;
        end
    endtask
    initial begin tick(); rst=0;
        verify(0,0); verify(1,1); verify(15,3); verify(16,4);
        verify(32'h80000000,46340); verify(32'hffffffff,65535);
        $display("PASS tb_fixed_sqrt"); $finish;
    end
endmodule
