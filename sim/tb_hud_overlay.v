`timescale 1ns/1ps
module tb_hud_overlay;
    reg clk_sys=0, rst=1;
    reg clk_pix=0, rst_pix=1;
    always #5 clk_sys=~clk_sys;
    initial begin #3; forever #20 clk_pix=~clk_pix; end

    reg [15:0] flags=0;
    reg signed [15:0] env_temp=0, board_temp=0;
    reg [15:0] env_rh=0, render_fps_centi=0;
    reg [1:0] mode=0;
    reg [2:0] scene_state=0;
    reg [31:0] scene_time_ms=0;
    reg vblank_start=0;
    reg [9:0] hud_x=0, hud_y=0;
    reg [15:0] hud_base_rgb=16'h39e7;
    reg hud_de=1, hud_hs=1, hud_vs=1;
    wire [15:0] hud_rgb;
    wire hud_de_o, hud_hs_o, hud_vs_o;
    hud_overlay dut(.*);

    task advance_frame;
        begin
            @(negedge clk_pix); vblank_start=1;
            @(posedge clk_pix); #1; vblank_start=0;
        end
    endtask

    task expect_text(input integer row, start_col, count, input [319:0] expected);
        integer i;
        reg [7:0] wanted;
        begin
            hud_y=16*(row+1);
            for (i=0;i<count;i=i+1) begin
                hud_x=16*(start_col+i+1);
                #1;
                wanted=expected >> ((count-i-1)*8);
                if (dut.character !== wanted)
                    $fatal(1,"row %d col %d expected %c got %c",row,start_col+i,wanted,dut.character);
            end
        end
    endtask

    task expect_pixel(input integer x,y,input bit de,hs,vs,input [15:0] rgb);
        reg [18:0] before_value;
        begin
            @(negedge clk_pix);
            before_value={hud_rgb,hud_de_o,hud_hs_o,hud_vs_o};
            hud_x=x; hud_y=y; hud_de=de; hud_hs=hs; hud_vs=vs;
            #1;
            if ({hud_rgb,hud_de_o,hud_hs_o,hud_vs_o} !== before_value)
                $fatal(1,"overlay outputs must be registered");
            @(posedge clk_pix); #1;
            if ({hud_rgb,hud_de_o,hud_hs_o,hud_vs_o} !== {rgb,de,hs,vs})
                $fatal(1,"pixel (%d,%d) expected %h %b%b%b, got %h %b%b%b",
                       x,y,rgb,de,hs,vs,hud_rgb,hud_de_o,hud_hs_o,hud_vs_o);
        end
    endtask

    reg [115:0] launched;
    initial begin
        repeat(4) @(negedge clk_pix);
        rst_pix=0;
        repeat(2) @(negedge clk_sys); rst=0;
        expect_pixel(0,0,1,1,1,16'h39e7);
        expect_pixel(16,16,1,1,1,16'hffff); // Top-left dot of M.
        expect_pixel(18,16,1,1,0,16'h39e7); // Transparent part of M and sync alignment.
        expect_pixel(16,16,0,0,0,16'h0000);
        expect_text(1,0,10,"T:----.--C");
        expect_text(2,5,5,"-----");

        @(negedge clk_sys);
        mode=1; scene_state=1; flags=16'h003f;
        env_temp=-16'sd2539; env_rh=2948; board_temp=2660;
        scene_time_ms=1234567; render_fps_centi=5952;
        wait(dut.request != dut.ack_sync[1]);
        #1; launched=dut.held;
        @(negedge clk_sys);
        env_temp=-16'sd2540; env_rh=2950; flags[14]=1;
        @(negedge clk_sys);
        if (dut.request != dut.ack_sync[1] && dut.held != launched)
            $fatal(1,"in-flight mailbox changed");
        flags[14]=0;
        wait(dut.candidate_valid);
        expect_text(0,5,4,"TWIN");
        expect_text(1,0,10,"T:----.--C");
        advance_frame();
        expect_text(0,5,4,"GAME");
        expect_text(0,16,5,"RUN  ");
        expect_text(1,0,10,"T:-025.39C");
        expect_text(1,12,10,"RH:029.48%");
        expect_text(1,24,11,"BT:+026.60C");
        expect_text(2,5,5,"HOLD ");
        // H has a dot at its top-left, rendered in amber for HOLD.
        expect_pixel(96,48,1,1,1,16'hffe0);
        expect_text(3,0,13,"TIME:1234.56S");
        expect_text(3,15,10,"FPS:059.52");

        wait(dut.candidate_valid);
        expect_text(1,0,10,"T:-025.39C");
        advance_frame();
        expect_text(1,0,10,"T:-025.40C");
        expect_text(1,12,10,"RH:029.50%");
        expect_text(2,15,5,"FAIL ");
        expect_text(2,26,5,"ALARM");
        expect_pixel(256,48,1,1,1,16'hf800);
        repeat(59) advance_frame();
        expect_text(2,15,5,"FAIL ");
        advance_frame();
        expect_text(2,15,5,"-----");

        @(negedge clk_sys);
        mode=2; scene_state=2; flags=16'h0280; scene_time_ms=32'hffffffff;
        render_fps_centi=65535;
        env_temp=16'sh8000;
        wait(dut.candidate_valid); advance_frame();
        expect_text(0,5,4,"MONI");
        expect_text(0,16,5,"PAUSE");
        expect_text(1,0,10,"T:----.--C");
        expect_text(1,12,10,"RH:---.--%");
        expect_text(1,24,11,"BT:----.--C");
        expect_text(2,26,5,"STALE");
        expect_text(3,0,13,"TIME:9999.99S");
        expect_text(3,15,10,"FPS:655.35");

        // A joint reset drops outstanding data; publishing restarts cleanly.
        @(negedge clk_sys); flags=16'h2808;
        @(negedge clk_pix); rst_pix=1; rst=1;
        repeat(4) @(negedge clk_pix);
        flags=16'h100a;
        rst_pix=0; rst=0;
        wait(dut.candidate_valid); advance_frame();
        expect_text(2,15,5,"DONE ");
        $display("PASS tb_hud_overlay");
        $finish;
    end
    initial begin #1_000_000; $fatal(1,"HUD test timeout"); end
endmodule
