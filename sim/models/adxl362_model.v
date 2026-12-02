`timescale 1ns/1ps
module adxl362_model (
    input wire cs_n, sclk, mosi, id_bad, data_ready,
    input wire signed [15:0] x,y,z,
    output reg miso=0,
    output reg configured=0
);
    integer bits;
    reg [7:0] command, address, incoming, response;
    reg filter_written=0;
    reg [63:0] incoming_trace;
    function [7:0] read_reg(input [7:0] addr);
        begin
            case (addr)
                8'h00: read_reg=id_bad ? 0 : 8'had;
                8'h01: read_reg=8'h1d;
                8'h02: read_reg=8'hf2;
                8'h0b: read_reg={7'b0100000,(data_ready && configured)};
                8'h0e: read_reg=x[7:0];
                8'h0f: read_reg=x[15:8];
                8'h10: read_reg=y[7:0];
                8'h11: read_reg=y[15:8];
                8'h12: read_reg=z[7:0];
                8'h13: read_reg=z[15:8];
                default: read_reg=0;
            endcase
        end
    endfunction
    always @(negedge cs_n) begin bits=0; incoming=0; command=0; address=0; miso=0; incoming_trace=0; end
    always @(posedge sclk) if (!cs_n) begin
        incoming={incoming[6:0],mosi};
        incoming_trace={incoming_trace[62:0],mosi};
        bits=bits+1;
        if (bits==8) command=incoming;
        if (bits==16) address=incoming;
    end
    always @(negedge sclk) if (!cs_n && bits>=16 && command==8'h0b) begin
        response=read_reg(address+(bits-16)/8);
        miso=response[7-(bits%8)];
    end
    always @(posedge cs_n) if (bits>=16) begin
        if (command==8'h0a && bits==24) begin
            if (address==8'h2c && incoming==8'h13) filter_written=1;
            else if (address==8'h2d && incoming==8'h02 && filter_written) configured=1;
            else $fatal(1,"bad ADXL configuration");
        end else if (command==8'h0b) begin
            case (address)
                8'h00: if (bits!=40) $fatal(1,"ID CS split");
                8'h0b: if (bits!=24) $fatal(1,"STATUS CS split");
                8'h0e: if (bits!=64) $fatal(1,"XYZ CS split");
                default: $fatal(1,"unexpected ADXL read address");
            endcase
        end else $fatal(1,"bad ADXL command");
    end
endmodule
