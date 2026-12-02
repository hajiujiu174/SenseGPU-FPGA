`timescale 1ns/1ps
module tb_hygro_driver;
    reg clk_sys=0, rst=1;
    always #5 clk_sys=~clk_sys;
    task tick;
        begin @(posedge clk_sys); #1; end
    endtask
    initial begin #50_000_000; $fatal(1, "timeout: hygro_driver"); end

    wire start,done,bus_error,update,error,scl_low,sda_low,configured;
    wire [6:0] addr;
    wire [1:0] write_count;
    wire [23:0] write_data;
    wire [2:0] read_count;
    wire [31:0] read_data;
    wire signed [15:0] temperature_centi;
    wire [15:0] humidity_centi;
    tri1 scl,sda;
    reg enabled=0,bad_id=1;
    integer cycle=0,trigger_complete=-1;
    always @(posedge clk_sys) begin
        cycle=cycle+1;
        if(done && !bus_error && write_count==1 && write_data==0 && read_count==0)
            trigger_complete=cycle;
        if(start && write_count==0 && read_count==4 && cycle-trigger_complete<40)
            $fatal(1,"HYGRO read before conversion");
    end
    assign scl=scl_low ? 1'b0:1'bz;
    assign sda=sda_low ? 1'b0:1'bz;
    hygro_driver #(.BOOT_CYCLES(2),.PERIOD_CYCLES(4000),.CONVERT_CYCLES(40),
                   .RETRY_CYCLES(20),.MAX_RETRIES(1)) dut(.*);
    i2c_master #(.QUARTER(5),.TIMEOUT(40)) bus(.clk_sys(clk_sys),.rst(rst),
        .start(start),.addr(addr),.write_count(write_count),.write_data(write_data),
        .read_count(read_count),.read_data(read_data),.done(done),.busy(),.error(bus_error),
        .scl_low(scl_low),.sda_low(sda_low),.scl(scl),.sda(sda));
    i2c_sensor_model #(.HYGRO(1)) part(.scl(scl),.sda(sda),.enabled(enabled),
        .bad_id(bad_id),.raw(32'h4000c000),.configured(configured),.reads());
    initial begin tick(); rst=0;
        wait(error); #1;
        if(update || configured) $fatal(1,"missing HYGRO");
        enabled=1;
        repeat(2300) tick();
        if(update || configured || !error) $fatal(1,"accepted wrong HYGRO ID");
        bad_id=0;
        wait(update); #1;
        if(error || !configured || temperature_centi!=125 || humidity_centi!=7500)
            $fatal(1,"HYGRO conversion %d %d",temperature_centi,humidity_centi);
        $display("PASS tb_hygro_driver"); $finish;
    end
endmodule
