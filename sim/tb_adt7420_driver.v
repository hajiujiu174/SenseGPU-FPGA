`timescale 1ns/1ps
module tb_adt7420_driver;
    reg clk_sys=0, rst=1;
    always #5 clk_sys=~clk_sys;
    task tick;
        begin @(posedge clk_sys); #1; end
    endtask
    initial begin #50_000_000; $fatal(1, "timeout: adt7420_driver"); end

    wire start,done,bus_error,update,error,scl_low,sda_low,configured;
    wire [6:0] addr;
    wire [1:0] write_count;
    wire [23:0] write_data;
    wire [2:0] read_count;
    wire [31:0] read_data;
    wire signed [15:0] temperature_centi;
    tri1 scl,sda;
    reg bad_id=1;
    reg [31:0] raw=32'h0000fcc0;
    assign scl=scl_low ? 1'b0:1'bz;
    assign sda=sda_low ? 1'b0:1'bz;
    adt7420_driver #(.PERIOD_CYCLES(2500),.FIRST_CYCLES(32),.RETRY_CYCLES(30)) dut(.*);
    i2c_master #(.QUARTER(5),.TIMEOUT(40)) bus(.clk_sys(clk_sys),.rst(rst),
        .start(start),.addr(addr),.write_count(write_count),.write_data(write_data),
        .read_count(read_count),.read_data(read_data),.done(done),.busy(),.error(bus_error),
        .scl_low(scl_low),.sda_low(sda_low),.scl(scl),.sda(sda));
    i2c_sensor_model part(.scl(scl),.sda(sda),.enabled(1'b1),
        .bad_id(bad_id),.raw(raw),.configured(configured),.reads());
    initial begin tick(); rst=0;
        wait(error); #1;
        if(update || configured) $fatal(1,"bad ADT ID");
        bad_id=0;
        wait(update); #1;
        if(error || !configured || temperature_centi!=-650)
            $fatal(1,"ADT negative conversion %d",temperature_centi);
        raw=32'd1;
        tick(); wait(update); #1;
        if(temperature_centi!=1) $fatal(1,"ADT 16-bit fractional rounding");
        $display("PASS tb_adt7420_driver"); $finish;
    end
endmodule
