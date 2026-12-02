`timescale 1ns/1ps
module hud_overlay (
    input wire clk_sys, rst,
    input wire [15:0] flags,
    input wire signed [15:0] env_temp, board_temp,
    input wire [15:0] env_rh,
    input wire [1:0] mode,
    input wire [2:0] scene_state,
    input wire [31:0] scene_time_ms,
    input wire [15:0] render_fps_centi,
    input wire clk_pix, rst_pix, vblank_start,
    input wire [9:0] hud_x, hud_y,
    input wire [15:0] hud_base_rgb,
    input wire hud_de, hud_hs, hud_vs,
    output reg [15:0] hud_rgb,
    output reg hud_de_o, hud_hs_o, hud_vs_o
);
    wire [113:0] live = {flags[12:0], mode, scene_state, env_temp, env_rh, board_temp,
                         scene_time_ms, render_fps_centi};
    wire [1:0] incoming_event = flags[14] ? 2'd2 : flags[13] ? 2'd1 : 2'd0;
    reg [1:0] saved_event;
    wire [1:0] send_event = incoming_event != 0 ? incoming_event : saved_event;
    (* KEEP = "TRUE" *) reg [115:0] held;
    reg request, ack;
    (* ASYNC_REG = "TRUE" *) reg [1:0] ack_sync, request_sync;

    // One outstanding request. Updates can coalesce, but the launched word stays stable.
    always @(posedge clk_sys) begin
        if (rst) begin
            ack_sync <= 0;
            request <= 0;
            held <= 0;
            saved_event <= 0;
        end else begin
            ack_sync <= {ack_sync[0], ack};
            if (request == ack_sync[1] && (held[113:0] != live || send_event != 0)) begin
                held <= {send_event, live};
                request <= !request;
                saved_event <= 0;
            end else if (incoming_event != 0) saved_event <= incoming_event;
        end
    end

    localparam [1:0] RX_IDLE=0, CONVERT_LOAD=1, CONVERT_SHIFT=2, CONVERT_SAVE=3;
    reg [1:0] state;
    (* KEEP = "TRUE" *) reg [115:0] ingress;
    wire [1:0] ingress_event, ingress_mode;
    wire [2:0] ingress_scene;
    wire [12:0] ingress_flags;
    wire [15:0] ingress_temp, ingress_rh, ingress_board, ingress_fps;
    wire [31:0] ingress_ms;
    assign {ingress_event, ingress_flags, ingress_mode, ingress_scene, ingress_temp,
            ingress_rh, ingress_board, ingress_ms, ingress_fps} = ingress;

    reg [2:0] field_index;
    reg [4:0] bit_index;
    reg [31:0] binary;
    reg [27:0] bcd;
    reg [27:0] adjusted;
    integer digit_index;
    always @* begin
        adjusted = bcd;
        for (digit_index=0; digit_index<7; digit_index=digit_index+1)
            if (bcd[digit_index*4 +: 4] >= 5)
                adjusted[digit_index*4 +: 4] = bcd[digit_index*4 +: 4] + 4'd3;
    end
    function [15:0] magnitude;
        input [15:0] number;
        begin magnitude = number[15] ? -number : number; end
    endfunction

    reg candidate_valid;
    reg [19:0] staged_temp, staged_rh, staged_board;
    reg [23:0] staged_time;
    reg [123:0] candidate, display_word;
    reg [1:0] candidate_event, display_event;
    reg [5:0] event_frames;
    wire [12:0] visible_flags;
    wire [1:0] visible_mode;
    wire [2:0] visible_scene;
    wire negative_temp, negative_board;
    wire [19:0] visible_temp, visible_rh, visible_board, visible_fps;
    wire [23:0] visible_time;
    assign {visible_flags, visible_mode, visible_scene, negative_temp, negative_board,
            visible_temp, visible_rh, visible_board, visible_time, visible_fps} = display_word;

    always @(posedge clk_pix) begin
        if (rst_pix) begin
            request_sync <= 0;
            ack <= 0;
            state <= RX_IDLE;
            ingress <= 0;
            field_index <= 0;
            bit_index <= 0;
            binary <= 0;
            bcd <= 0;
            candidate_valid <= 0;
            staged_temp <= 0; staged_rh <= 0; staged_board <= 0; staged_time <= 0;
            candidate <= 0;
            display_word <= 0;
            candidate_event <= 0;
            display_event <= 0;
            event_frames <= 0;
        end else begin
            request_sync <= {request_sync[0],request};
            if (vblank_start) begin
                if (candidate_valid) begin
                    display_word <= candidate;
                    candidate_valid <= 0;
                end
                if (candidate_event != 0) begin
                    display_event <= candidate_event;
                    candidate_event <= 0;
                    event_frames <= 60;
                end else if (event_frames != 0) begin
                    event_frames <= event_frames - 1'b1;
                    if (event_frames == 1) display_event <= 0;
                end
            end
            case (state)
                RX_IDLE: if (request_sync[1] != ack) begin
                    ingress <= held;
                    ack <= request_sync[1];
                    field_index <= 0;
                    state <= CONVERT_LOAD;
                end
                CONVERT_LOAD: begin
                    case (field_index)
                        0: binary <= {16'd0, magnitude(ingress_temp)};
                        1: binary <= {16'd0, ingress_rh};
                        2: binary <= {16'd0, magnitude(ingress_board)};
                        3: binary <= ingress_ms > 32'd9_999_990 ? 32'd9_999_990 : ingress_ms;
                        default: binary <= {16'd0, ingress_fps};
                    endcase
                    bit_index <= 0;
                    bcd <= 0;
                    state <= CONVERT_SHIFT;
                end
                CONVERT_SHIFT: begin
                    bcd <= {adjusted[26:0], binary[31]};
                    binary <= {binary[30:0],1'b0};
                    bit_index <= bit_index + 1'b1;
                    if (bit_index == 31) state <= CONVERT_SAVE;
                end
                CONVERT_SAVE: begin
                    case (field_index)
                        0: staged_temp <= bcd[19:0];
                        1: staged_rh <= bcd[19:0];
                        2: staged_board <= bcd[19:0];
                        3: staged_time <= bcd[27:4]; // Omit milliseconds below 0.01s.
                        4: begin
                            candidate <= {ingress_flags, ingress_mode, ingress_scene,
                                          ingress_temp[15], ingress_board[15], staged_temp,
                                          staged_rh, staged_board, staged_time, bcd[19:0]};
                            candidate_valid <= 1;
                            if (ingress_event != 0) candidate_event <= ingress_event;
                        end
                        default: begin end
                    endcase
                    field_index <= field_index + 1'b1;
                    state <= field_index == 4 ? RX_IDLE : CONVERT_LOAD;
                end
                default: state <= RX_IDLE;
            endcase
        end
    end

    function [7:0] digit;
        input [23:0] packed_digits;
        input [2:0] index;
        reg [3:0] numeral;
        begin
            numeral = packed_digits >> (index * 4);
            digit = "0" + numeral;
        end
    endfunction

    function [7:0] text_column;
        input [39:0] text5;
        input [2:0] index;
        begin text_column = text5 >> ((3'd4-index)*8); end
    endfunction

    function [34:0] glyph;
        input [7:0] letter;
        begin
            case (letter)
            "0": glyph = 35'h3a33ae62e;
            "1": glyph = 35'h11842108e;
            "2": glyph = 35'h3a211111f;
            "3": glyph = 35'h78213063e;
            "4": glyph = 35'h8ca97c42;
            "5": glyph = 35'h7e10f043e;
            "6": glyph = 35'h1a10f462e;
            "7": glyph = 35'h7c2222108;
            "8": glyph = 35'h3a317462e;
            "9": glyph = 35'h3a317842e;
            "A": glyph = 35'h3a31fc631;
            "B": glyph = 35'h7a31f463e;
            "C": glyph = 35'h3e108420f;
            "D": glyph = 35'h7a318c63e;
            "E": glyph = 35'h7e10f421f;
            "F": glyph = 35'h7e10f4210;
            "G": glyph = 35'h3e10bc62f;
            "H": glyph = 35'h4631fc631;
            "I": glyph = 35'h38842108e;
            "K": glyph = 35'h4654c5251;
            "L": glyph = 35'h42108421f;
            "M": glyph = 35'h4775ac631;
            "N": glyph = 35'h47359c631;
            "O": glyph = 35'h3a318c62e;
            "P": glyph = 35'h7a31f4210;
            "R": glyph = 35'h7a31f5251;
            "S": glyph = 35'h3e107043e;
            "T": glyph = 35'h7c8421084;
            "U": glyph = 35'h46318c62e;
            "V": glyph = 35'h46318C544;
            "W": glyph = 35'h4631ad771;
            "Y": glyph = 35'h462a21084;
            "%": glyph = 35'h672222273;
            "+": glyph = 35'h84f9080;
            "-": glyph = 35'hf8000;
            ".": glyph = 35'h18c;
            ":": glyph = 35'h18c03180;
            default: glyph = 0;
            endcase
        end
    endfunction

    wire [5:0] column = hud_x[9:4] - 1'b1;
    wire [2:0] dot_x = hud_x[3:1];
    wire [2:0] dot_y = hud_y[3:1];
    wire in_text = hud_x >= 16 && hud_x < 624 && hud_y >= 16 && hud_y < 80;
    reg [39:0] mode_text, scene_text, tilt_text, cal_text, env_text;
    reg [15:0] tilt_ink, cal_ink, env_ink;
    reg [7:0] character;
    reg [15:0] ink;
    reg [34:0] bitmap;
    reg [4:0] row_bits;
    localparam [15:0] WHITE=16'hffff, RED=16'hf800, GREEN=16'h07e0, AMBER=16'hffe0;

    always @* begin
        case (visible_mode)
            0: mode_text = "TWIN ";
            1: mode_text = "GAME ";
            2: mode_text = "MONI ";
            default: mode_text = "REND ";
        endcase
        case (visible_scene)
            0: scene_text = "READY";
            1: scene_text = "RUN  ";
            2: scene_text = "PAUSE";
            3: scene_text = "WIN  ";
            4: scene_text = "FAIL ";
            default: scene_text = "-----";
        endcase
        if (!visible_flags[1]) begin tilt_text="-----"; tilt_ink=RED; end
        else if (visible_flags[2]) begin tilt_text="HOLD "; tilt_ink=AMBER; end
        else begin tilt_text="OK   "; tilt_ink=GREEN; end
        if (visible_flags[11]) begin cal_text="RUN  "; cal_ink=AMBER; end
        else if (display_event == 2) begin cal_text="FAIL "; cal_ink=RED; end
        else if (display_event == 1 || visible_flags[12]) begin cal_text="DONE "; cal_ink=GREEN; end
        else begin cal_text="-----"; cal_ink=WHITE; end
        if (visible_flags[9]) begin env_text="STALE"; env_ink=AMBER; end
        else if (visible_flags[7]) begin env_text="FAULT"; env_ink=RED; end
        else if (!visible_flags[3]) begin env_text="-----"; env_ink=AMBER; end
        else if (visible_flags[4]) begin env_text="ALARM"; env_ink=RED; end
        else begin env_text="OK   "; env_ink=GREEN; end
    end

    always @* begin
        character = " ";
        ink = WHITE;
        case (hud_y[6:4])
            1: case (column)
                0: character="M"; 1: character="O"; 2: character="D";
                3: character="E"; 4: character=":";
                5,6,7,8: character=text_column(mode_text,column-6'd5);
                11: character="G"; 12: character="A"; 13: character="M";
                14: character="E"; 15: character=":";
                16,17,18,19,20: character=text_column(scene_text,column-6'd16);
                default: begin end
            endcase
            2: case (column)
                0: character="T"; 1: character=":";
                2: character=!visible_flags[3] || negative_temp ? "-" : "+";
                3,4,5: character=visible_flags[3] ? digit({4'b0,visible_temp},6'd7-column) : "-";
                6: character=".";
                7,8: character=visible_flags[3] ? digit({4'b0,visible_temp},6'd8-column) : "-";
                9: character="C";
                12: character="R"; 13: character="H"; 14: character=":";
                15,16,17: character=visible_flags[3] ? digit({4'b0,visible_rh},6'd19-column) : "-";
                18: character=".";
                19,20: character=visible_flags[3] ? digit({4'b0,visible_rh},6'd20-column) : "-";
                21: character="%";
                24: character="B"; 25: character="T"; 26: character=":";
                27: character=!visible_flags[5] || negative_board ? "-" : "+";
                28,29,30: character=visible_flags[5] ? digit({4'b0,visible_board},6'd32-column) : "-";
                31: character=".";
                32,33: character=visible_flags[5] ? digit({4'b0,visible_board},6'd33-column) : "-";
                34: character="C";
                default: begin end
            endcase
            3: case (column)
                0: character="T"; 1: character="I"; 2: character="L";
                3: character="T"; 4: character=":";
                5,6,7,8,9: begin character=text_column(tilt_text,column-6'd5); ink=tilt_ink; end
                11: character="C"; 12: character="A"; 13: character="L"; 14: character=":";
                15,16,17,18,19: begin character=text_column(cal_text,column-6'd15); ink=cal_ink; end
                22: character="E"; 23: character="N"; 24: character="V"; 25: character=":";
                26,27,28,29,30: begin character=text_column(env_text,column-6'd26); ink=env_ink; end
                default: begin end
            endcase
            4: case (column)
                0: character="T"; 1: character="I"; 2: character="M";
                3: character="E"; 4: character=":";
                5,6,7,8: character=digit(visible_time,6'd10-column);
                9: character=".";
                10,11: character=digit(visible_time,6'd11-column);
                12: character="S";
                15: character="F"; 16: character="P"; 17: character="S"; 18: character=":";
                19,20,21: character=digit({4'b0,visible_fps},6'd23-column);
                22: character=".";
                23,24: character=digit({4'b0,visible_fps},6'd24-column);
                default: begin end
            endcase
            default: begin end
        endcase
        bitmap = glyph(character);
        row_bits = bitmap >> ((3'd6-dot_y)*5);
    end

    always @(posedge clk_pix) begin
        if (rst_pix) begin
            hud_rgb <= 0;
            hud_de_o <= 0;
            hud_hs_o <= 1;
            hud_vs_o <= 1;
        end else begin
            hud_de_o <= hud_de;
            hud_hs_o <= hud_hs;
            hud_vs_o <= hud_vs;
            if (!hud_de) hud_rgb <= 0;
            else if (in_text && dot_x < 5 && dot_y < 7 && row_bits[4-dot_x]) hud_rgb <= ink;
            else hud_rgb <= hud_base_rgb;
        end
    end
endmodule
