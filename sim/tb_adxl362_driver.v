`timescale 1ns/1ps
module tb_adxl362_driver;
    reg clk_sys=0, rst=1;
    always #5 clk_sys=~clk_sys;
    task tick;
        begin @(posedge clk_sys); #1; end
    endtask
    initial begin #50_000_000; $fatal(1, "timeout: adxl362_driver"); end

    wire cs_n,sclk,mosi,miso,update,valid,error,configured;
    wire signed [15:0] x,y,z;
    reg id_bad=1, data_ready=0;
    adxl362_driver #(.SPI_HALF(2),.BOOT_CYCLES(10),.POLL_CYCLES(100),.NO_DATA_CYCLES(1500)) dut(.*);
    adxl362_model part(.cs_n(cs_n),.sclk(sclk),.mosi(mosi),.miso(miso),
        .id_bad(id_bad),.data_ready(data_ready),.x(-16'sd2048),.y(16'sd2047),.z(-16'sd1),
        .configured(configured));
    initial begin tick(); rst=0;
        wait(error); #1;
        if(valid || update || configured) $fatal(1,"bad ID considered valid");
        id_bad=0; wait(configured); repeat(300) tick();
        if(valid || update) $fatal(1,"published without DATA_READY");
        data_ready=1; wait(update); #1;
        if(!valid || error || x!=-2048 || y!=2047 || z!=-1)
            $fatal(1,"ADXL signed burst %d %d %d",x,y,z);
        data_ready=0; wait(!valid); #1;
        if(!error || update) $fatal(1,"DATA_READY watchdog");
        $display("PASS tb_adxl362_driver"); $finish;
    end
endmodule
