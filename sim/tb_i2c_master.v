`timescale 1ns/1ps
module tb_i2c_master;
    reg clk_sys=0, rst=1;
    always #5 clk_sys=~clk_sys;
    task tick;
        begin @(posedge clk_sys); #1; end
    endtask
    initial begin #50_000_000; $fatal(1, "timeout: i2c_master"); end

    reg start=0, enabled=1, stuck_scl=0, stuck_sda=0;
    reg [6:0] addr=7'h4b;
    reg [1:0] write_count=1;
    reg [23:0] write_data=24'h0b0000;
    reg [2:0] read_count=1;
    wire [31:0] read_data;
    wire busy,done,error,scl_low,sda_low;
    tri1 scl,sda;
    assign scl=(scl_low || stuck_scl) ? 1'b0 : 1'bz;
    assign sda=(sda_low || stuck_sda) ? 1'b0 : 1'bz;
    i2c_master #(.QUARTER(250),.TIMEOUT(1800)) dut(.*);
    i2c_sensor_model part(.scl(scl),.sda(sda),.enabled(enabled),.bad_id(1'b0),
        .raw(32'h00000c80),.configured(),.reads());
    task issue;
        begin start=1; tick(); start=0; end
    endtask
    task completed(input bit err);
        begin wait(done); #1;
            if(error!==err || busy || scl_low || sda_low) $fatal(1,"I2C result fail");
            tick();
        end
    endtask
    initial begin tick(); rst=0; repeat(5) tick();
        issue(); completed(0);
        if(read_data!=32'hcb) $fatal(1,"I2C restart read %h",read_data);
        enabled=0; issue(); completed(1);
        enabled=1; stuck_scl=1; repeat(4) tick(); issue(); completed(1);
        stuck_scl=0; stuck_sda=1; repeat(4) tick(); issue(); completed(1);
        stuck_sda=0; repeat(4) tick();
        issue(); completed(0);
        if(read_data!=32'hcb) $fatal(1,"I2C after bus released");
        $display("PASS tb_i2c_master"); $finish;
    end
endmodule
