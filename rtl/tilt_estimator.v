`timescale 1ns/1ps
module tilt_estimator #(parameter integer FULL_TILT=0)(
    input wire clk_sys, rst,
    input wire in_valid,
    output wire in_ready,
    input wire signed [15:0] fx, fy, fz,
    output reg out_valid,
    input wire out_ready,
    output reg signed [15:0] roll, pitch,
    output reg in_range
);
    localparam [3:0] IDLE=0, SQ=1, ROOT_START=2, ROOT_WAIT=3, ROLL_START=4,
                     ROLL_WAIT=5, PITCH_START=6, PITCH_WAIT=7, RESULT=8;
    reg [3:0] state;
    reg [30:0] yy, zz;
    reg signed [15:0] x, y, z;
    reg roll_ok;
    reg [15:0] yz_root;
    wire root_ready, root_valid, cordic_ready, cordic_valid, bad_angle;
    wire [15:0] root;
    wire signed [15:0] angle;
    assign in_ready = state == IDLE;
    function signed [15:0] wrapped_angle;
        input signed [15:0] value;reg signed [16:0] a;
        begin a=value;if(a>23040)a=a-46080;if(a< -23040)a=a+46080;wrapped_angle=a[15:0];end
    endfunction

    fixed_sqrt sqrt_unit(.clk_sys(clk_sys), .rst(rst),
        .in_valid(state == ROOT_START), .in_ready(root_ready),
        .radicand({1'b0, yy} + {1'b0, zz}), .out_valid(root_valid),
        .out_ready(state == ROOT_WAIT), .root(root));

    cordic angle_unit(.clk_sys(clk_sys), .rst(rst),
        .in_valid(state == ROLL_START || state == PITCH_START), .in_ready(cordic_ready),
        .rotate(1'b0), .angle(16'sd0),
        .x(state == PITCH_START ? $signed({1'b0,yz_root}) : $signed({z[15],z})),
        .y(state == PITCH_START ? -$signed({x[15],x}) : $signed({y[15],y})),
        .out_valid(cordic_valid), .out_ready(state == ROLL_WAIT || state == PITCH_WAIT),
        .atan_angle(angle), .cos_value(), .sin_value(), .error(bad_angle));

    always @(posedge clk_sys) begin
        if (rst) begin
            state <= IDLE;
            x <= 0; y <= 0; z <= 0;
            yy <= 0; zz <= 0;
            yz_root <= 0;
            roll_ok <= 0;
            roll <= 0; pitch <= 0;
            in_range <= 0;
            out_valid <= 0;
        end else case (state)
            IDLE: if (in_valid) begin x <= fx; y <= fy; z <= fz; state <= SQ; end
            SQ: begin yy <= y*y; zz <= z*z; state <= ROOT_START; end
            ROOT_START: if (root_ready) state <= ROOT_WAIT;
            ROOT_WAIT: if (root_valid) begin yz_root <= root; state <= ROLL_START; end
            ROLL_START: if (cordic_ready) state <= ROLL_WAIT;
            ROLL_WAIT: if (cordic_valid) begin
                // At a +/-90 degree pitch, roll is indeterminate; choose zero.
                // The pitch CORDIC still supplies the valid vertical attitude.
                if(FULL_TILT && y==0 && z==0)begin roll<=0;roll_ok<=1;end
                else begin
                    roll <= FULL_TILT?wrapped_angle(angle):angle;
                    roll_ok <= !bad_angle && (FULL_TILT || (angle >= -16'sd5760 && angle <= 16'sd5760));
                end
                state <= PITCH_START;
            end
            PITCH_START: if (cordic_ready) state <= PITCH_WAIT;
            PITCH_WAIT: if (cordic_valid) begin
                pitch <= angle;
                in_range <= !bad_angle && roll_ok && (FULL_TILT ||
                            (z > 0 && angle >= -16'sd5760 && angle <= 16'sd5760));
                state <= RESULT;
                out_valid <= 1;
            end
            RESULT: if (out_ready) begin state <= IDLE; out_valid <= 0; end
            default: state <= IDLE;
        endcase
    end
endmodule
