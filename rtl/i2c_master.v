`timescale 1ns/1ps
module i2c_master #(
    parameter integer QUARTER = 250,
    parameter integer TIMEOUT = 100_000
)(
    input wire clk_sys, rst, start,
    input wire [6:0] addr,
    input wire [1:0] write_count,
    input wire [23:0] write_data,
    input wire [2:0] read_count,
    output reg [31:0] read_data,
    output reg busy, done, error,
    output reg scl_low, sda_low,
    input wire scl, sda
);
    localparam [3:0] IDLE=0, START_FREE=1, START_HOLD=2,
        BIT_SETUP=3, BIT_LOW=4, BIT_RISE=5, BIT_HIGH=6,
        RESTART_LOW=7, STOP_LOW=8, STOP_RISE=9, STOP_FREE=10, RESTART_RISE=11;
    (* ASYNC_REG = "TRUE" *) reg [1:0] scl_sync, sda_sync;
    wire scl_in = scl_sync[1];
    wire sda_in = sda_sync[1];
    reg [3:0] state, bit_index;
    reg [$clog2(2*QUARTER+1)-1:0] phase;
    reg [$clog2(TIMEOUT+1)-1:0] stalled;
    reg [6:0] device;
    reg [1:0] writes_left;
    reg [2:0] reads_left;
    reg [23:0] writes;
    reg [7:0] tx, rx;
    reg direction, address_byte, nack;
    wire sending = address_byte || !direction;
    wire ready_high = state == START_FREE ? scl_in && sda_in :
                      state == STOP_FREE ? scl_in && sda_in : scl_in;
    wire needs_high = state == START_FREE || state == BIT_RISE ||
                      (state == STOP_RISE && !scl_low) || state == STOP_FREE;
    wire waiting = needs_high && !ready_high;
    wire extended = state == START_FREE || state == START_HOLD ||
                    (state == STOP_RISE && !scl_low);
    wire phase_complete = extended ? phase == 2*QUARTER-1 : phase == QUARTER-1;

    always @(posedge clk_sys) begin
        if (rst) begin
            scl_sync <= 2'b11;
            sda_sync <= 2'b11;
        end else begin
            scl_sync <= {scl_sync[0], scl};
            sda_sync <= {sda_sync[0], sda};
        end
    end

    always @(posedge clk_sys) begin
        if (rst) begin
            state <= IDLE;
            bit_index <= 0;
            phase <= 0;
            stalled <= 0;
            device <= 0;
            writes_left <= 0;
            reads_left <= 0;
            writes <= 0;
            tx <= 0;
            rx <= 0;
            direction <= 0;
            address_byte <= 0;
            nack <= 0;
            read_data <= 0;
            busy <= 0;
            done <= 0;
            error <= 0;
            scl_low <= 0;
            sda_low <= 0;
        end else begin
            done <= 0;
            if (state == IDLE) begin
                if (start) begin
                    if (read_count > 4 || (read_count == 0 && write_count == 0)) begin
                        error <= 1;
                        done <= 1;
                    end else begin
                        device <= addr;
                        writes_left <= write_count;
                        reads_left <= read_count;
                        writes <= write_data;
                        tx <= {addr, write_count == 0};
                        direction <= write_count == 0;
                        address_byte <= 1;
                        bit_index <= 0;
                        read_data <= 0;
                        error <= 0;
                        busy <= 1;
                        phase <= 0;
                        stalled <= 0;
                        state <= START_FREE;
                    end
                end
            end else if (waiting) begin
                phase <= 0;
                if (stalled == TIMEOUT-1) begin
                    scl_low <= 0;
                    sda_low <= 0;
                    error <= 1;
                    busy <= 0;
                    done <= 1;
                    state <= IDLE;
                end else stalled <= stalled + 1'b1;
            end else if (!phase_complete) begin
                phase <= phase + 1'b1;
            end else begin
                phase <= 0;
                stalled <= 0;
                case (state)
                    START_FREE: begin sda_low <= 1; state <= START_HOLD; end
                    START_HOLD: begin scl_low <= 1; state <= BIT_SETUP; end
                    BIT_SETUP: begin
                        if (bit_index == 8)
                            sda_low <= !sending && reads_left > 1;
                        else
                            sda_low <= sending && !tx[7-bit_index];
                        state <= BIT_LOW;
                    end
                    BIT_LOW: begin scl_low <= 0; state <= BIT_RISE; end
                    BIT_RISE: begin
                        if (bit_index == 8) nack <= sending && sda_in;
                        else if (!sending) rx <= {rx[6:0], sda_in};
                        state <= BIT_HIGH;
                    end
                    BIT_HIGH: begin
                        scl_low <= 1;
                        if (bit_index != 8) begin
                            bit_index <= bit_index + 1'b1;
                            state <= BIT_SETUP;
                        end else begin
                            bit_index <= 0;
                            if (nack) begin
                                error <= 1;
                                state <= STOP_LOW;
                            end else if (!sending) begin
                                read_data <= {read_data[23:0], rx};
                                reads_left <= reads_left - 1'b1;
                                state <= reads_left > 1 ? BIT_SETUP : STOP_LOW;
                            end else if (direction) begin
                                address_byte <= 0;
                                state <= BIT_SETUP;
                            end else if (writes_left != 0) begin
                                address_byte <= 0;
                                writes_left <= writes_left - 1'b1;
                                tx <= writes[23:16];
                                writes <= {writes[15:0], 8'h00};
                                state <= BIT_SETUP;
                            end else if (reads_left != 0) begin
                                direction <= 1;
                                address_byte <= 1;
                                tx <= {device, 1'b1};
                                state <= RESTART_LOW;
                            end else state <= STOP_LOW;
                        end
                    end
                    RESTART_LOW: begin
                        sda_low <= 0;
                        state <= RESTART_RISE;
                    end
                    RESTART_RISE: begin
                        scl_low <= 0;
                        state <= START_FREE;
                    end
                    STOP_LOW: begin
                        sda_low <= 1;
                        // Hold SDA low for a full quarter before releasing SCL.
                        state <= STOP_RISE;
                    end
                    STOP_RISE: begin
                        if (scl_low) scl_low <= 0;
                        else begin sda_low <= 0; state <= STOP_FREE; end
                    end
                    STOP_FREE: begin
                        busy <= 0;
                        done <= 1;
                        state <= IDLE;
                    end
                    default: state <= IDLE;
                endcase
            end
        end
    end
endmodule
