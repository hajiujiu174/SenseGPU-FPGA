`timescale 1ns/1ps
module adxl362_driver #(
    parameter integer SPI_HALF = 50,
    parameter integer BOOT_CYCLES = 5_000_000,
    parameter integer POLL_CYCLES = 100_000,
    parameter integer NO_DATA_CYCLES = 10_000_000
)(
    input wire clk_sys, rst,
    input wire miso,
    output wire cs_n, sclk, mosi,
    output reg signed [15:0] x, y, z,
    output reg update, valid, error
);
    localparam [2:0] ID=0, FILTER=1, POWER=2, STATUS=3, XYZ=4;
    localparam [1:0] WAIT_DELAY=0, ISSUE=1, RESPONSE=2;
    localparam integer SPI_LIMIT = SPI_HALF*132 + 8;
    reg [2:0] step;
    reg [1:0] state;
    reg [31:0] delay_left, deadline, no_data;
    reg [3:0] count;
    reg [63:0] tx;
    wire spi_done, spi_error;
    wire [63:0] rx;
    wire abort = state == RESPONSE && deadline == SPI_LIMIT;

    always @* begin
        case (step)
            ID:     begin count=5; tx=64'h0b00000000000000; end
            FILTER: begin count=3; tx=64'h0a2c130000000000; end
            POWER:  begin count=3; tx=64'h0a2d020000000000; end
            STATUS: begin count=3; tx=64'h0b0b000000000000; end
            default:begin count=8; tx=64'h0b0e000000000000; end
        endcase
    end

    spi_master #(.HALF_CYCLES(SPI_HALF)) bus(
        .clk_sys(clk_sys), .rst(rst), .start(state == ISSUE), .abort(abort),
        .byte_count(count), .tx_data(tx), .rx_data(rx), .busy(),
        .done(spi_done), .error(spi_error), .cs_n(cs_n), .sclk(sclk), .mosi(mosi), .miso(miso)
    );

    function signed [15:0] decode;
        input [7:0] low_byte, high_byte;
        begin decode = {{4{high_byte[3]}}, high_byte[3:0], low_byte}; end
    endfunction

    always @(posedge clk_sys) begin
        if (rst) begin
            step <= ID;
            state <= WAIT_DELAY;
            delay_left <= BOOT_CYCLES-1;
            deadline <= 0;
            no_data <= 0;
            x <= 0;
            y <= 0;
            z <= 0;
            update <= 0;
            valid <= 0;
            error <= 0;
        end else begin
            update <= 0;
            if (step >= STATUS && no_data < NO_DATA_CYCLES)
                no_data <= no_data + 1'b1;
            case (state)
                WAIT_DELAY: if (delay_left == 0) state <= ISSUE;
                            else delay_left <= delay_left - 1'b1;
                ISSUE: begin
                    deadline <= 0;
                    state <= RESPONSE;
                end
                RESPONSE: begin
                    if (deadline < SPI_LIMIT) deadline <= deadline + 1'b1;
                    if (spi_done) begin
                        state <= WAIT_DELAY;
                        delay_left <= SPI_HALF;
                        if (spi_error || (step == ID && rx[23:0] != 24'had1df2) ||
                            (step >= STATUS && no_data >= NO_DATA_CYCLES && step != XYZ) ||
                            (step == STATUS && rx[7:0] == 8'hff)) begin
                            step <= ID;
                            delay_left <= BOOT_CYCLES-1;
                            no_data <= 0;
                            valid <= 0;
                            error <= 1;
                        end else begin
                            case (step)
                                ID: step <= FILTER;
                                FILTER: step <= POWER;
                                POWER: begin step <= STATUS; delay_left <= POLL_CYCLES-1; end
                                STATUS: begin
                                    if (rx[0]) step <= XYZ;
                                    else delay_left <= POLL_CYCLES-1;
                                end
                                XYZ: begin
                                    x <= decode(rx[47:40],rx[39:32]);
                                    y <= decode(rx[31:24],rx[23:16]);
                                    z <= decode(rx[15:8],rx[7:0]);
                                    update <= 1;
                                    valid <= 1;
                                    error <= 0;
                                    no_data <= 0;
                                    step <= STATUS;
                                    delay_left <= POLL_CYCLES-1;
                                end
                                default: step <= ID;
                            endcase
                        end
                    end
                end
                default: state <= WAIT_DELAY;
            endcase
        end
    end
endmodule
