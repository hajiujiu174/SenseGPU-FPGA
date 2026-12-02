`timescale 1ns/1ps
module spi_master #(
    parameter integer HALF_CYCLES = 50
)(
    input wire clk_sys, rst, start, abort,
    input wire [3:0] byte_count,
    input wire [63:0] tx_data,
    output reg [63:0] rx_data,
    output reg busy, done, error,
    output reg cs_n, sclk, mosi,
    input wire miso
);
    localparam integer DIV_BITS = HALF_CYCLES > 1 ? $clog2(HALF_CYCLES) : 1;
    reg [DIV_BITS-1:0] divider;
    reg [6:0] remaining;
    reg [63:0] tx_shift, rx_shift;

    always @(posedge clk_sys) begin
        if (rst) begin
            cs_n <= 1;
            sclk <= 0;
            mosi <= 0;
            busy <= 0;
            done <= 0;
            error <= 0;
            rx_data <= 0;
            divider <= 0;
            remaining <= 0;
            tx_shift <= 0;
            rx_shift <= 0;
        end else begin
            done <= 0;
            error <= 0;
            if (abort && busy) begin
                cs_n <= 1;
                sclk <= 0;
                busy <= 0;
                done <= 1;
                error <= 1;
            end else if (!busy && start) begin
                if (byte_count == 0 || byte_count > 8) begin
                    done <= 1;
                    error <= 1;
                end else begin
                    cs_n <= 0;
                    mosi <= tx_data[63];
                    busy <= 1;
                    divider <= 0;
                    remaining <= {byte_count, 3'b000};
                    tx_shift <= tx_data;
                    rx_shift <= 0;
                end
            end else if (busy) begin
                if (divider != HALF_CYCLES-1) begin
                    divider <= divider + 1'b1;
                end else begin
                    divider <= 0;
                    if (remaining == 0 && !sclk) begin
                        cs_n <= 1;
                        busy <= 0;
                        done <= 1;
                        rx_data <= rx_shift;
                    end else if (!sclk) begin
                        sclk <= 1;
                        rx_shift <= {rx_shift[62:0], miso};
                        remaining <= remaining - 1'b1;
                    end else begin
                        sclk <= 0;
                        mosi <= tx_shift[62];
                        tx_shift <= {tx_shift[62:0], 1'b0};
                    end
                end
            end
        end
    end
endmodule
