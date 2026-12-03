`timescale 1ns / 1ps
// ============================================================================
// Module: model_rom
// Description:
//   Stores 3D wireframe/solid geometry in signed24 (scale 2^-12) fixed-point
//   format per SenseGPU-FPGA Table 6.1.
//   Models:
//     model_sel = 2'd0: Unit Cube (8 vertices, 12 edges, 12 triangles)
//                       Coordinates: (+/-1.0, +/-1.0, +/-1.0) = +/-24'sd4096
//     model_sel = 2'd1: Nexys A7 Board Slab (8 vertices, 12 edges, 12 triangles)
//                       Coordinates: (+/-1.5, +/-0.25, +/-1.0)
//   Synchronous 1-cycle read interface.
// ============================================================================
module model_rom (
    input  wire               clk_sys,
    input  wire [1:0]         model_sel,

    // Model metadata
    output reg  [7:0]         num_vertices,
    output reg  [7:0]         num_edges,

    // Vertex read port (1-cycle latency)
    input  wire [7:0]         vtx_idx,
    output reg  signed [23:0] vtx_x,
    output reg  signed [23:0] vtx_y,
    output reg  signed [23:0] vtx_z,

    // Edge read port (1-cycle latency)
    input  wire [7:0]         edge_idx,
    output reg  [7:0]         edge_v0,
    output reg  [7:0]         edge_v1,
    output reg  [15:0]        edge_color
);

    // Fixed-point constants (scale 2^-12)
    localparam signed [23:0] FP_POS_1P00 =  24'sd4096;  // +1.00
    localparam signed [23:0] FP_NEG_1P00 = -24'sd4096;  // -1.00
    localparam signed [23:0] FP_POS_1P50 =  24'sd6144;  // +1.50
    localparam signed [23:0] FP_NEG_1P50 = -24'sd6144;  // -1.50
    localparam signed [23:0] FP_POS_0P25 =  24'sd1024;  // +0.25
    localparam signed [23:0] FP_NEG_0P25 = -24'sd1024;  // -0.25

    // RGB565 colors for clear visual distinction of front/back/side edges
    localparam [15:0] COL_CYAN   = 16'h07FF; // Front face edges
    localparam [15:0] COL_YELLOW = 16'hFFE0; // Back face edges
    localparam [15:0] COL_WHITE  = 16'hFFFF; // Connecting edges
    localparam [15:0] COL_GREEN  = 16'h07E0; // Board top edges
    localparam [15:0] COL_BLUE   = 16'h001F; // Board bottom edges
    localparam [15:0] COL_ORANGE = 16'hFD20; // Board side edges

    // Model metadata (combinational)
    always @(*) begin
        case (model_sel)
            2'd3: begin
                num_vertices = 8'd6;
                num_edges = 8'd12;
            end
            2'd0: begin
                num_vertices = 8'd8;
                num_edges    = 8'd12;
            end
            2'd1: begin
                num_vertices = 8'd8;
                num_edges    = 8'd12;
            end
            default: begin
                num_vertices = 8'd8;
                num_edges    = 8'd12;
            end
        endcase
    end

    // Synchronous vertex ROM lookup
    always @(posedge clk_sys) begin
        if (model_sel == 2'd3) begin
            // Octahedron: a six-vertex, eight-face low-polygon ball.
            vtx_x <= 0; vtx_y <= 0; vtx_z <= 0;
            case (vtx_idx)
                0: vtx_z <= FP_POS_1P00;
                1: vtx_x <= FP_POS_1P00;
                2: vtx_y <= FP_POS_1P00;
                3: vtx_x <= FP_NEG_1P00;
                4: vtx_y <= FP_NEG_1P00;
                5: vtx_z <= FP_NEG_1P00;
                default: begin end
            endcase
        end else if (model_sel == 2'd1) begin
            // Board slab: X in [-1.5, 1.5], Y in [-0.25, 0.25], Z in [-1.0, 1.0]
            case (vtx_idx[2:0])
                3'd0: begin vtx_x <= FP_NEG_1P50; vtx_y <= FP_NEG_0P25; vtx_z <= FP_POS_1P00; end
                3'd1: begin vtx_x <= FP_POS_1P50; vtx_y <= FP_NEG_0P25; vtx_z <= FP_POS_1P00; end
                3'd2: begin vtx_x <= FP_POS_1P50; vtx_y <= FP_POS_0P25; vtx_z <= FP_POS_1P00; end
                3'd3: begin vtx_x <= FP_NEG_1P50; vtx_y <= FP_POS_0P25; vtx_z <= FP_POS_1P00; end
                3'd4: begin vtx_x <= FP_NEG_1P50; vtx_y <= FP_NEG_0P25; vtx_z <= FP_NEG_1P00; end
                3'd5: begin vtx_x <= FP_POS_1P50; vtx_y <= FP_NEG_0P25; vtx_z <= FP_NEG_1P00; end
                3'd6: begin vtx_x <= FP_POS_1P50; vtx_y <= FP_POS_0P25; vtx_z <= FP_NEG_1P00; end
                3'd7: begin vtx_x <= FP_NEG_1P50; vtx_y <= FP_POS_0P25; vtx_z <= FP_NEG_1P00; end
            endcase
        end else begin
            // Unit Cube: X, Y, Z in [-1.0, +1.0]
            // v0..v3: front face (z = +1), v4..v7: back face (z = -1)
            case (vtx_idx[2:0])
                3'd0: begin vtx_x <= FP_NEG_1P00; vtx_y <= FP_NEG_1P00; vtx_z <= FP_POS_1P00; end
                3'd1: begin vtx_x <= FP_POS_1P00; vtx_y <= FP_NEG_1P00; vtx_z <= FP_POS_1P00; end
                3'd2: begin vtx_x <= FP_POS_1P00; vtx_y <= FP_POS_1P00; vtx_z <= FP_POS_1P00; end
                3'd3: begin vtx_x <= FP_NEG_1P00; vtx_y <= FP_POS_1P00; vtx_z <= FP_POS_1P00; end
                3'd4: begin vtx_x <= FP_NEG_1P00; vtx_y <= FP_NEG_1P00; vtx_z <= FP_NEG_1P00; end
                3'd5: begin vtx_x <= FP_POS_1P00; vtx_y <= FP_NEG_1P00; vtx_z <= FP_NEG_1P00; end
                3'd6: begin vtx_x <= FP_POS_1P00; vtx_y <= FP_POS_1P00; vtx_z <= FP_NEG_1P00; end
                3'd7: begin vtx_x <= FP_NEG_1P00; vtx_y <= FP_POS_1P00; vtx_z <= FP_NEG_1P00; end
            endcase
        end
    end

    // Synchronous edge ROM lookup (12 edges of cube/slab)
    always @(posedge clk_sys) begin
      if (model_sel == 2'd3) begin
        edge_color <= COL_ORANGE;
        case (edge_idx)
          0:begin edge_v0<=0;edge_v1<=1;end
          1:begin edge_v0<=0;edge_v1<=2;end
          2:begin edge_v0<=0;edge_v1<=3;end
          3:begin edge_v0<=0;edge_v1<=4;end
          4:begin edge_v0<=5;edge_v1<=1;end
          5:begin edge_v0<=5;edge_v1<=2;end
          6:begin edge_v0<=5;edge_v1<=3;end
          7:begin edge_v0<=5;edge_v1<=4;end
          8:begin edge_v0<=1;edge_v1<=2;end
          9:begin edge_v0<=2;edge_v1<=3;end
          10:begin edge_v0<=3;edge_v1<=4;end
          default:begin edge_v0<=4;edge_v1<=1;end
        endcase
      end else begin
        case (edge_idx[3:0])
            // Front face (z = +1)
            4'd0:  begin edge_v0 <= 8'd0; edge_v1 <= 8'd1; edge_color <= (model_sel == 2'd1) ? COL_BLUE   : COL_CYAN;   end
            4'd1:  begin edge_v0 <= 8'd1; edge_v1 <= 8'd2; edge_color <= (model_sel == 2'd1) ? COL_ORANGE : COL_CYAN;   end
            4'd2:  begin edge_v0 <= 8'd2; edge_v1 <= 8'd3; edge_color <= (model_sel == 2'd1) ? COL_GREEN  : COL_CYAN;   end
            4'd3:  begin edge_v0 <= 8'd3; edge_v1 <= 8'd0; edge_color <= (model_sel == 2'd1) ? COL_ORANGE : COL_CYAN;   end
            // Back face (z = -1)
            4'd4:  begin edge_v0 <= 8'd4; edge_v1 <= 8'd5; edge_color <= (model_sel == 2'd1) ? COL_BLUE   : COL_YELLOW; end
            4'd5:  begin edge_v0 <= 8'd5; edge_v1 <= 8'd6; edge_color <= (model_sel == 2'd1) ? COL_ORANGE : COL_YELLOW; end
            4'd6:  begin edge_v0 <= 8'd6; edge_v1 <= 8'd7; edge_color <= (model_sel == 2'd1) ? COL_GREEN  : COL_YELLOW; end
            4'd7:  begin edge_v0 <= 8'd7; edge_v1 <= 8'd4; edge_color <= (model_sel == 2'd1) ? COL_ORANGE : COL_YELLOW; end
            // Connecting edges
            4'd8:  begin edge_v0 <= 8'd0; edge_v1 <= 8'd4; edge_color <= (model_sel == 2'd1) ? COL_BLUE   : COL_WHITE;  end
            4'd9:  begin edge_v0 <= 8'd1; edge_v1 <= 8'd5; edge_color <= (model_sel == 2'd1) ? COL_BLUE   : COL_WHITE;  end
            4'd10: begin edge_v0 <= 8'd2; edge_v1 <= 8'd6; edge_color <= (model_sel == 2'd1) ? COL_GREEN  : COL_WHITE;  end
            4'd11: begin edge_v0 <= 8'd3; edge_v1 <= 8'd7; edge_color <= (model_sel == 2'd1) ? COL_GREEN  : COL_WHITE;  end
            default: begin edge_v0 <= 8'd0; edge_v1 <= 8'd0; edge_color <= 16'h0000; end
        endcase
      end
    end

endmodule
