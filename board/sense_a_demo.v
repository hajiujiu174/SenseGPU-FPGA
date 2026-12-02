module sense_a_demo (
    input wire CLK100MHZ, CPU_RESETN, BTNC,
    input wire ACL_MISO,
    output wire ACL_CSN, ACL_SCLK, ACL_MOSI,
    inout wire HYGRO_SCL, HYGRO_SDA, TMP_SCL, TMP_SDA,
    output wire UART_RXD_OUT,
    output wire [7:0] LED
);
    (* ASYNC_REG = "TRUE" *) reg [1:0] reset_pipe = 2'b11;
    (* ASYNC_REG = "TRUE" *) reg [1:0] button_pipe;
    wire clk = CLK100MHZ;
    wire rst = reset_pipe[1];
    reg [19:0] debounce;
    reg button, button_previous;
    wire [15:0] flags, x, y, z, roll, pitch, gx, gy, temp, rh, board_temp;
    wire [15:0] temp_high, temp_clear, rh_high, rh_clear;

    always @(posedge clk or negedge CPU_RESETN) begin
        if (!CPU_RESETN) reset_pipe <= 2'b11;
        else reset_pipe <= {reset_pipe[0], 1'b0};
    end

    always @(posedge clk) begin
        if (rst) begin
            button_pipe <= 0;
            debounce <= 0;
            button <= 0;
            button_previous <= 0;
        end else begin
            button_pipe <= {button_pipe[0], BTNC};
            button_previous <= button;
            if (button_pipe[1] == button) debounce <= 0;
            else if (debounce == 999999) begin
                debounce <= 0;
                button <= button_pipe[1];
            end else debounce <= debounce + 1'b1;
        end
    end

    sense_a sensors(.clk_sys(clk), .rst(rst), .calibrate(button && !button_previous),
        .acl_miso(ACL_MISO), .acl_cs_n(ACL_CSN), .acl_sclk(ACL_SCLK), .acl_mosi(ACL_MOSI),
        .hygro_scl(HYGRO_SCL), .hygro_sda(HYGRO_SDA), .board_scl(TMP_SCL), .board_sda(TMP_SDA),
        .cfg_write(1'b0), .cfg_temp_high(16'sd0), .cfg_temp_clear(16'sd0),
        .cfg_rh_high(16'd0), .cfg_rh_clear(16'd0), .cfg_accepted(), .cfg_rejected(), .update(),
        .flags(flags), .raw_x(x), .raw_y(y), .raw_z(z), .roll(roll), .pitch(pitch),
        .game_x(gx), .game_y(gy), .env_temp(temp), .env_rh(rh), .board_temp(board_temp),
        .temp_high(temp_high), .temp_clear(temp_clear), .rh_high(rh_high), .rh_clear(rh_clear));

    assign LED = {flags[12], flags[11], flags[5:0]};

    reg [23:0] interval;
    reg [239:0] line_data;
    reg [5:0] index;
    reg sending, launch, tx_start;
    reg [7:0] tx_byte;
    wire tx_busy;
    wire [3:0] nibble = line_data[239:236];
    wire [7:0] hex = nibble < 10 ? 8'h30 + nibble : 8'h41 + (nibble - 8'd10);
    uart_tx transmitter(.clk(clk), .rst(rst), .tx_start(tx_start), .tx_data(tx_byte),
                        .tx_busy(tx_busy), .txd(UART_RXD_OUT));

    always @(posedge clk) begin
        if (rst) begin
            interval <= 0; line_data <= 0; index <= 0;
            sending <= 0; launch <= 0; tx_start <= 0; tx_byte <= 0;
        end else begin
            tx_start <= 0;
            launch <= tx_start;
            if (interval == 9_999_999) begin
                interval <= 0;
                index <= 0;
                line_data <= {flags,x,y,z,roll,pitch,gx,gy,temp,rh,board_temp,
                              temp_high,temp_clear,rh_high,rh_clear};
                sending <= 1;
            end else interval <= interval + 1'b1;
            if (sending && !tx_start && !launch && !tx_busy) begin
                tx_start <= 1;
                if (index == 61) begin
                    tx_byte <= 8'h0a;
                    sending <= 0;
                end else if (index == 60) tx_byte <= 8'h0d;
                else begin
                    tx_byte <= hex;
                    line_data <= {line_data[235:0],4'b0};
                end
                index <= index + 1'b1;
            end
        end
    end
endmodule
