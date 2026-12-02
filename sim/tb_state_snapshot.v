`timescale 1ns/1ps
module tb_state_snapshot;
    reg clk_sys=0, rst=1;
    always #5 clk_sys=~clk_sys;
    task tick;
        begin @(posedge clk_sys); #1; end
    endtask
    initial begin #50_000_000; $fatal(1, "timeout: state_snapshot"); end

    reg capture=0;
    reg [31:0] live=0;
    wire [31:0] snapshot;
    wire update;
    state_snapshot dut(.*);
    initial begin tick(); rst=0;
        live=32'h11223344; tick();
        if(!update || snapshot!==32'h11223344) $fatal(1,"first update");
        tick(); if(update) $fatal(1,"idle update");
        capture=1; tick(); capture=0;
        if(!update || snapshot!==live) $fatal(1,"unchanged sample event");
        live=32'h55667788; tick();
        if(!update || snapshot!==live) $fatal(1,"atomic update");
        $display("PASS tb_state_snapshot"); $finish;
    end
endmodule
