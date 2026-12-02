`timescale 1ns/1ps
module i2c_sensor_model #(
    parameter integer HYGRO=0
)(
    input wire scl,
    inout wire sda,
    input wire enabled, bad_id,
    input wire [31:0] raw,
    output reg configured=0,
    output integer reads=0
);
    localparam [6:0] ADDRESS = HYGRO ? 7'h40 : 7'h4b;
    reg drive_low=0, active=0, selected=0, loading_address=0, reading=0, master_ack=0;
    reg [7:0] received, pointer, send_byte;
    reg [15:0] config_data;
    integer bit_number, byte_number, read_index;
    assign sda=drive_low ? 1'b0 : 1'bz;
    function [7:0] byte_to_send(input [7:0] ptr, input integer idx);
        begin
            if (HYGRO && ptr==8'hff) byte_to_send=bad_id ? 0 : (idx==0 ? 8'h10 : 8'h50);
            else if (HYGRO && ptr==0 && configured) byte_to_send=raw[31-idx*8 -: 8];
            else if (!HYGRO && ptr==8'h0b) byte_to_send=bad_id ? 0 : 8'hcb;
            else if (!HYGRO && ptr==0 && configured) byte_to_send=raw[15-idx*8 -: 8];
            else byte_to_send=0;
        end
    endfunction

    always @(negedge sda) if (scl===1'b1 && !drive_low) begin
        active=1; loading_address=1; reading=0; selected=0;
        bit_number=0; byte_number=0; received=0; read_index=0;
    end
    always @(posedge sda) if (scl===1'b1 && !drive_low) begin
        active=0;
        if (selected && !reading) begin
            if (HYGRO && pointer==2 && byte_number>=3 && config_data==16'h1000) configured=1;
            if (!HYGRO && pointer==3 && byte_number>=2 && config_data[15:8]==8'h80) configured=1;
        end
    end
    always @(posedge scl) if (active) begin
        if (bit_number<8) begin
            if (!reading) received={received[6:0],sda};
        end else if (reading) master_ack=(sda==0);
        bit_number=bit_number+1;
    end
    always @(negedge scl) if (active) begin
        if (bit_number==8) begin
            if (loading_address) selected=enabled && received[7:1]==ADDRESS;
            drive_low=selected && !reading;
        end else if (bit_number==9) begin
            bit_number=0;
            drive_low=0;
            if (loading_address) begin
                loading_address=0;
                reading=received[0] && selected;
                read_index=0;
                master_ack=1;
            end else if (reading) begin
                if (master_ack) read_index=read_index+1;
                else begin
                    if (pointer==0) reads=reads+1;
                    active=0;
                end
            end else if (selected) begin
                if (byte_number==0) begin pointer=received; config_data=0; end
                if (byte_number==1) config_data[15:8]=received;
                if (byte_number==2) config_data[7:0]=received;
                byte_number=byte_number+1;
            end
            received=0;
            if (reading && active) begin
                send_byte=byte_to_send(pointer,read_index);
                drive_low=!send_byte[7];
            end
        end else if (reading) drive_low=!send_byte[7-bit_number];
    end
endmodule
