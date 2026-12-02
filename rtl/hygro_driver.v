`timescale 1ns/1ps
module hygro_driver #(
    parameter integer BOOT_CYCLES = 2_000_000,
    parameter integer PERIOD_CYCLES = 100_000_000,
    parameter integer CONVERT_CYCLES = 2_000_000,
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
    output reg [15:0] humidity_centi,
    output reg update, error
);
    localparam [2:0] ID=0, CONFIG=1, TRIGGER=2, READ=3;
    localparam [1:0] DELAY=0, ISSUE=1, RESPONSE=2;
    reg [2:0] step;
    reg [1:0] state;
    reg [31:0] timer, retries, period_left;
    wire [31:0] temp_scaled = read_data[31:16] * 32'd16500 + 32'd32768;
    wire [31:0] rh_scaled = read_data[15:0] * 32'd10000 + 32'd32768;
    assign addr = 7'h40;
    assign start = state == ISSUE;
    always @* begin
        read_count = 0;
        case (step)
            ID: begin write_count=1; write_data=24'hff0000; read_count=2; end
            CONFIG: begin write_count=3; write_data=24'h021000; end
            TRIGGER: begin write_count=1; write_data=0; end
            default: begin write_count=0; write_data=0; read_count=4; end
        endcase
    end
    always @(posedge clk_sys) begin
        if (rst) begin
            state <= DELAY;
            step <= ID;
            timer <= BOOT_CYCLES-1;
            period_left <= 0;
            retries <= 0;
            temperature_centi <= 0;
            humidity_centi <= 0;
            update <= 0;
            error <= 0;
        end else begin
            update <= 0;
            if (period_left != 0) period_left <= period_left - 1'b1;
            case (state)
                DELAY: if (timer != 0) timer <= timer - 1'b1;
                       else if (step != TRIGGER || period_left == 0) state <= ISSUE;
                ISSUE: begin
                    state <= RESPONSE;
                    if (step == TRIGGER) period_left <= PERIOD_CYCLES-1;
                end
                RESPONSE: if (done) begin
                    timer <= 0;
                    state <= DELAY;
                    if (bus_error || (step == ID && read_data[15:0] != 16'h1050)) begin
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
                        CONFIG: step <= TRIGGER;
                        TRIGGER: begin step <= READ; timer <= CONVERT_CYCLES-1; end
                        READ: begin
                            temperature_centi <= $signed(temp_scaled[31:16]) - 16'sd4000;
                            humidity_centi <= rh_scaled[31:16];
                            update <= 1;
                            error <= 0;
                            retries <= 0;
                            step <= TRIGGER;
                        end
                        default: step <= ID;
                    endcase
                end
                default: state <= DELAY;
            endcase
        end
    end
endmodule
