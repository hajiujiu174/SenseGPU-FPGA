`timescale 1ns/1ps
module tb_ethernet_video_full;
 tb_ethernet_video #(.W(320),.H(240),.ROW_BLANK(959),.LEASE(1000000),.TIMEOUT(30000000),.TEST_NAME("tb_ethernet_video_full")) suite();
endmodule
