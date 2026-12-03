module pixel_fetch(
 input wire clk_pix,rst_pix,input wire [9:0] x,y,input wire de,hs,vs,
 input wire front_page,input wire [15:0] rd_data,
 output wire [16:0] rd_addr,output reg [9:0] hud_x,hud_y,
 output reg hud_de,hud_hs,hud_vs,output wire [15:0] base_rgb
);
 reg seen_frame,page_previous;
 assign rd_addr=de?((y>>1)*17'd320+(x>>1)):17'd0;
 assign base_rgb=seen_frame && hud_de?rd_data:16'd0;
 always @(posedge clk_pix)begin
  if(rst_pix)begin seen_frame<=0;page_previous<=0;hud_x<=0;hud_y<=0;hud_de<=0;hud_hs<=1;hud_vs<=1;end
  else begin
   page_previous<=front_page;if(front_page!=page_previous)seen_frame<=1;
   hud_x<=x;hud_y<=y;hud_de<=de;hud_hs<=hs;hud_vs<=vs;
  end
 end
endmodule
