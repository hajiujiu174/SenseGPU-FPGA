`timescale 1ns/1ps
module adt7420_driver #(
    parameter integer PERIOD_CYCLES = 100_000_000,
    parameter integer FIRST_CYCLES = 25_000_000,
    parameter integer RETRY_CYCLES = 5_000_000,
    parameter integer MAX_RETRIES = 2
)(
    input wire clk_sys, rst,
    output wire start,
    output wire [6:0] addr,
    output reg [1:0] write_count,
    output reg [23:0] write_data,
    output reg [2:0] read_count,
    input wire done, bus_error,
    input wire [31:0] read_data,
    output reg signed [15:0] temperature_centi,
    output reg update, error
);
    localparam [1:0] ID=0, CONFIG=1, READ=2;
    localparam [1:0] DELAY=0, ISSUE=1, RESPONSE=2;
    reg [1:0] step, state;
    reg [31:0] timer, retries, period_left;
    wire signed [31:0] scaled = $signed(read_data[15:0]) * 32'sd100;
    // Round to nearest, ties away from zero, before the binary shift.
    wire signed [31:0] rounded = (scaled + (scaled < 0 ? 32'sd63 : 32'sd64)) >>> 7;
    assign addr = 7'h4b;
    assign start = state == ISSUE;
    always @* begin
        case (step)
            ID: begin write_count=1; write_data=24'h0b0000; read_count=1; end
            CONFIG: begin write_count=2; write_data=24'h038000; read_count=0; end
            default: begin write_count=1; write_data=0; read_count=2; end
        endcase
    end
    always @(posedge clk_sys) begin
        if (rst) begin
            step <= ID;
            state <= DELAY;
            timer <= 0;
            period_left <= 0;
            retries <= 0;
            temperature_centi <= 0;
            update <= 0;
            error <= 0;
        end else begin
            update <= 0;
            if (period_left != 0) period_left <= period_left - 1'b1;
            case (state)
                DELAY: if (timer != 0) timer <= timer - 1'b1;
                       else if (step != READ || period_left == 0) state <= ISSUE;
                ISSUE: begin
                    state <= RESPONSE;
                    if (step == READ) period_left <= PERIOD_CYCLES-1;
                end
                RESPONSE: if (done) begin
                    state <= DELAY;
                    timer <= 0;
                    if (bus_error || (step == ID && (read_data[7:0] & 8'hf8) != 8'hc8)) begin
                        step <= ID;
                        period_left <= 0;
                        error <= 1;
                        if (retries < MAX_RETRIES) begin
                            timer <= RETRY_CYCLES-1;
                            retries <= retries + 1'b1;
                        end else begin
                            timer <= PERIOD_CYCLES-1;
                            retries <= 0;
                        end
                    end else case (step)
                        ID: step <= CONFIG;
                        CONFIG: begin step <= READ; timer <= FIRST_CYCLES-1; end
                        READ: begin
                            temperature_centi <= rounded[15:0];
                            update <= 1;
                            error <= 0;
                            retries <= 0;
                        end
                        default: step <= ID;
                    endcase
                end
                default: state <= DELAY;
            endcase
        end
    end
endmodule
