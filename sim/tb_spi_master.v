`timescale 1ns/1ps
module tb_spi_master;
    reg clk_sys=0, rst=1;
    always #5 clk_sys=~clk_sys;
    task tick;
        begin @(posedge clk_sys); #1; end
    endtask
    initial begin #50_000_000; $fatal(1, "timeout: spi_master"); end

    reg start=0,abort=0,miso=0;
    reg [3:0] byte_count=2;
    reg [63:0] tx_data=64'hc35e000000000000;
    wire [63:0] rx_data;
    wire busy,done,error,cs_n,sclk,mosi;
    reg [15:0] shifted=0;
    integer rises=0;
    spi_master #(.HALF_CYCLES(50)) dut(.*);
    always @(posedge sclk) if(!cs_n) begin shifted={shifted[14:0],mosi}; rises=rises+1; end
    always @(negedge sclk) if(!cs_n) miso=~miso;
    initial begin tick(); rst=0; start=1; tick(); start=0;
        wait(done); #1;
        if(error || !cs_n || busy || rises!=16 || shifted!=16'hc35e || rx_data[15:0]!=16'h5555)
            $fatal(1,"SPI transfer %h %h %d",shifted,rx_data,rises);
        byte_count=0; start=1; tick(); start=0;
        if(!done || !error || !cs_n) $fatal(1,"invalid length");
        byte_count=8; start=1; tick(); start=0;
        repeat(55) tick(); abort=1; tick();
        if(!done || !error || busy || !cs_n || sclk) $fatal(1,"abort did not restore idle");
        $display("PASS tb_spi_master"); $finish;
    end
endmodule
