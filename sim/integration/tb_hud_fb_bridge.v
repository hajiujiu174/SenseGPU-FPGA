`timescale 1ns/1ps
module tb_hud_fb_bridge;
    reg clk_sys=0, clk_pix=0, rst=1, rst_pix=1;
    always #5 clk_sys=~clk_sys;
    always #20 clk_pix=~clk_pix;

    reg [16:0] wr_addr=0;
    reg [15:0] wr_data=0;
    reg wr_valid=0, front_page=0;
    wire wr_ready;
    reg [9:0] x=0, y=0, delayed_x=0, delayed_y=0;
    reg de=0, hs=1, vs=1, delayed_de=0, delayed_hs=1, delayed_vs=1;
    wire [16:0] rd_addr=de ? (y>>1)*320+(x>>1) : 0;
    wire [15:0] rd_data, rgb;
    wire out_de, out_hs, out_vs;

    framebuffer buffer(
        .clk_sys(clk_sys), .rst_sys(rst), .back_page(1'b1), .swap_pending(1'b0),
        .wr_valid(wr_valid), .wr_ready(wr_ready), .wr_addr(wr_addr), .wr_data(wr_data),
        .oob_err(), .clk_pix(clk_pix), .front_page(front_page), .rd_addr(rd_addr), .rd_data(rd_data)
    );

    // The framebuffer captures rd_addr on this same edge.
    always @(posedge clk_pix) begin
        delayed_x <= x; delayed_y <= y;
        delayed_de <= de; delayed_hs <= hs; delayed_vs <= vs;
    end

    hud_overlay hud(
        .clk_sys(clk_sys), .rst(rst), .flags(16'd0), .env_temp(16'd0), .board_temp(16'd0),
        .env_rh(16'd0), .mode(2'd0), .scene_state(3'd0), .scene_time_ms(32'd0),
        .render_fps_centi(16'd0), .clk_pix(clk_pix), .rst_pix(rst_pix), .vblank_start(1'b0),
        .hud_x(delayed_x), .hud_y(delayed_y), .hud_base_rgb(rd_data),
        .hud_de(delayed_de), .hud_hs(delayed_hs), .hud_vs(delayed_vs),
        .hud_rgb(rgb), .hud_de_o(out_de), .hud_hs_o(out_hs), .hud_vs_o(out_vs)
    );

    task write_pixel(input [16:0] address,input [15:0] color);
        begin
            @(negedge clk_sys);
            if (!wr_ready) $fatal(1,"unexpected framebuffer backpressure");
            wr_addr=address; wr_data=color; wr_valid=1;
            @(negedge clk_sys); wr_valid=0;
        end
    endtask

    reg [18:0] expected=19'b011;
    task scan_pixel(input integer px,py,input bit active,h,v,input [15:0] color);
        begin
            @(negedge clk_pix); x=px; y=py; de=active; hs=h; vs=v;
            @(posedge clk_pix); #1;
            if ({rgb,out_de,out_hs,out_vs} !== expected)
                $fatal(1,"framebuffer/HUD delay mismatch: expected %h, got %h",
                       expected,{rgb,out_de,out_hs,out_vs});
            expected={color,active,h,v};
        end
    endtask

    initial begin
        repeat(3) @(negedge clk_pix); rst=0; rst_pix=0;
        write_pixel(0,16'h1357); write_pixel(1,16'h2468);
        write_pixel(76799,16'h9abc); write_pixel(2568,16'h5678);
        front_page=1;
        scan_pixel(0,0,1,1,1,16'h1357);
        scan_pixel(1,1,1,1,1,16'h1357);
        scan_pixel(2,0,1,1,1,16'h2468);
        scan_pixel(639,479,1,1,1,16'h9abc);
        scan_pixel(16,16,1,1,1,16'hffff);
        scan_pixel(18,16,0,0,1,16'h0000);
        scan_pixel(0,480,0,0,0,16'h0000);
        scan_pixel(0,481,0,1,0,16'h0000);
        scan_pixel(0,482,0,1,1,16'h0000);
        $display("PASS tb_hud_fb_bridge");
        $finish;
    end
    initial begin #10000; $fatal(1,"framebuffer/HUD bridge timeout"); end
endmodule
