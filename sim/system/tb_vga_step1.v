`timescale 1ns/1ps
module tb_vga_step1;
    reg clk=0, reset_n=0;
    always #5 clk=~clk;
    wire [3:0] r,g,b;
    wire hs,vs;
    wire [2:0] led;
    vga_step1_top dut(.CLK100MHZ(clk),.CPU_RESETN(reset_n),
        .VGA_R(r),.VGA_G(g),.VGA_B(b),.VGA_HS(hs),.VGA_VS(vs),.LED(led));
    integer px,py,i,active_count,hs_count,vs_count,blank_count;
    reg [11:0] expected;
    reg expected_hs,expected_vs;
    realtime previous_edge;
    task check_frame;
        begin
            active_count=0;hs_count=0;vs_count=0;blank_count=0;
            previous_edge=0;
            for (i=0;i<420000;i=i+1) begin
                @(posedge dut.clk_pix);
                if (previous_edge!=0 && ($realtime-previous_edge < 39.99 || $realtime-previous_edge >40.01))
                    $fatal(1,"pixel clock period is not 40ns");
                previous_edge=$realtime;
                px=i%800;py=i/800;
                if (dut.x!==px || dut.y!==py) $fatal(1,"coordinate mismatch %d,%d",px,py);
                if (dut.vblank_start) blank_count=blank_count+1;
                if (px<640 && py<480) begin
                    active_count=active_count+1;
                    case(px/80)
                        0:expected=12'hfff;1:expected=12'hff0;2:expected=12'h0ff;3:expected=12'h0f0;
                        4:expected=12'hf0f;5:expected=12'hf00;6:expected=12'h00f;7:expected=12'h000;
                    endcase
                end else expected=0;
                expected_hs=!(px>=656 && px<752);
                expected_vs=!(py>=490 && py<492);
                if (!expected_hs) hs_count=hs_count+1;
                if (!expected_vs) vs_count=vs_count+1;
                #1;
                if ({r,g,b,hs,vs} !== {expected,expected_hs,expected_vs}) $fatal(1,"RGB/sync mismatch at %d,%d",px,py);
            end
            if(active_count!=307200 || hs_count!=50400 || vs_count!=1600 || blank_count!=1)
                $fatal(1,"frame counts incorrect");
        end
    endtask
    initial begin
        #200 reset_n=1;
        wait(!dut.rst_pix);
        check_frame;
        check_frame;
        @(negedge dut.clk_pix);reset_n=0;
        #1;if(!dut.rst || !dut.rst_pix) $fatal(1,"reset assertion failed");
        #200 reset_n=1;
        wait(!dut.rst_pix);
        check_frame;
        $display("PASS tb_vga_step1: MMCM 25MHz, 3 full frames, all colors/sync/blanking, reset and relock");
        $finish;
    end
    initial begin #60000000;$fatal(1,"timeout");end
endmodule
