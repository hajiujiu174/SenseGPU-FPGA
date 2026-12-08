`timescale 1ns/1ps
module system_top #(parameter integer CLK_HZ=100000000,DEBOUNCE=1000000)(
 input wire CLK100MHZ,CPU_RESETN,BTNC,BTNU,BTND,BTNL,BTNR,input wire [15:0] SW,
 input wire ACL_MISO,output wire ACL_CSN,ACL_SCLK,ACL_MOSI,
 inout wire HYGRO_SCL,HYGRO_SDA,TMP_SCL,TMP_SDA,
 input wire BLE_RXD,BLE_RTS_N,output wire BLE_TXD,BLE_CTS_N,BLE_RESET_N,BLE_CONFIG_N,
 input wire UART_TXD_IN,output wire UART_RXD_OUT,
 input wire ETH_CRSDV,ETH_RXERR,input wire [1:0] ETH_RXD,
 output wire ETH_REFCLK,ETH_RSTN,ETH_MDC,output wire [1:0] ETH_TXD,output wire ETH_TXEN,inout wire ETH_MDIO,
 output wire [3:0] VGA_R,VGA_G,VGA_B,output wire VGA_HS,VGA_VS,
 output wire [15:0] LED,output wire [7:0] AN,output wire CA,CB,CC,CD,CE,CF,CG,DP
);
 wire clk_sys,clk_pix,locked,rst,rst_pix,clk_eth,rst_eth;
 clock_reset u_clock(.clk100(CLK100MHZ),.reset_n(CPU_RESETN),.clk_sys(clk_sys),.clk_pix(clk_pix),.locked(locked),.rst(rst),.rst_pix(rst_pix),.clk_eth(clk_eth),.rst_eth(rst_eth));
 ODDR #(.DDR_CLK_EDGE("SAME_EDGE")) ethernet_clock_out(.C(clk_eth),.CE(1'b1),.D1(1'b1),.D2(1'b0),.R(1'b0),.S(1'b0),.Q(ETH_REFCLK));
 assign ETH_MDC=1'b0;assign ETH_MDIO=1'bz;
 reg [31:0] ms_div,ms;reg [3:0] ticks;reg ms_tick,tick;
 always @(posedge clk_sys)begin
  if(rst)begin ms_div<=0;ms<=0;ticks<=0;ms_tick<=0;tick<=0;end
  else begin ms_tick<=0;tick<=0;
   if(ms_div==CLK_HZ/1000-1)begin ms_div<=0;ms<=ms+1'b1;ms_tick<=1;if(ticks==9)begin ticks<=0;tick<=1;end else ticks<=ticks+1'b1;end
   else ms_div<=ms_div+1'b1;
  end
 end
 wire [4:0] press;wire center_short,center_long;wire [15:0] sw;
 input_control #(.CLK_HZ(CLK_HZ),.DEBOUNCE(DEBOUNCE)) inputs(.clk_sys(clk_sys),.rst(rst),.buttons({BTNR,BTNL,BTND,BTNU,BTNC}),.switches(SW),.press(press),.center_short(center_short),.center_long(center_long),.sw(sw));
 wire a_update;wire [15:0] a_flags;wire signed [15:0] raw_x,raw_y,raw_z,a_roll,a_pitch,a_gx,a_gy,a_temp,a_board;wire [15:0] a_rh;
 wire signed [15:0] temp_high,temp_clear;wire [15:0] rh_high,rh_clear;
 wire calibrate,calibrate_candidate,cfg_accepted,cfg_rejected,remote_cfg_write;
 // Resume can use phone validity; board calibration still needs board pose.
 wire signed [15:0] remote_th,remote_tc;wire [15:0] remote_rh,remote_rc;
 reg local_cfg_write;reg signed [15:0] local_th,local_tc;reg [15:0] local_rh,local_rc;
 wire [1:0] edit_parameter;
 sense_a #(.CLK_HZ(CLK_HZ),.RESPONSIVE(1),.SPI_HALF(CLK_HZ>=6000000?CLK_HZ/2000000:3),.I2C_QUARTER(CLK_HZ>=2000000?CLK_HZ/400000:5)) sensors(.clk_sys(clk_sys),.rst(rst),.calibrate(calibrate),
 .acl_miso(ACL_MISO),.acl_cs_n(ACL_CSN),.acl_sclk(ACL_SCLK),.acl_mosi(ACL_MOSI),
 .hygro_scl(HYGRO_SCL),.hygro_sda(HYGRO_SDA),.board_scl(TMP_SCL),.board_sda(TMP_SDA),
 .cfg_write(local_cfg_write||remote_cfg_write),.cfg_temp_high(local_cfg_write?local_th:remote_th),.cfg_temp_clear(local_cfg_write?local_tc:remote_tc),
 .cfg_rh_high(local_cfg_write?local_rh:remote_rh),.cfg_rh_clear(local_cfg_write?local_rc:remote_rc),.cfg_accepted(cfg_accepted),.cfg_rejected(cfg_rejected),
 .update(a_update),.flags(a_flags),.raw_x(raw_x),.raw_y(raw_y),.raw_z(raw_z),.roll(a_roll),.pitch(a_pitch),.game_x(a_gx),.game_y(a_gy),
 .env_temp(a_temp),.board_temp(a_board),.env_rh(a_rh),.temp_high(temp_high),.temp_clear(temp_clear),.rh_high(rh_high),.rh_clear(rh_clear));
 reg [15:0] flags;reg signed [15:0] roll,pitch,game_x,game_y,env_temp,board_temp;reg [15:0] env_rh;reg [31:0] sample_id,sample_ms;
 assign calibrate=calibrate_candidate && flags[1];
 always @(posedge clk_sys)begin
  if(rst)begin flags<=0;roll<=0;pitch<=0;game_x<=0;game_y<=0;env_temp<=0;env_rh<=0;board_temp<=0;sample_id<=0;sample_ms<=0;end
  else begin flags[14:13]<=0;if(a_update)begin flags<=a_flags;roll<=a_roll;pitch<=a_pitch;game_x<=a_gx;game_y<=a_gy;env_temp<=a_temp;env_rh<=a_rh;board_temp<=a_board;sample_id<=sample_id+1'b1;sample_ms<=ms;end end
 end
 wire [1:0] mode;wire signed [15:0] view_yaw,view_pitch;
 wire scene_abort,pause_req,resume_req,restart_req;
 wire [2:0] scene_state;wire signed [23:0] ball_x,ball_y;wire [31:0] scene_time,result_id;wire [15:0] collisions,level;wire scene_update,result_valid;
 wire mode_write,view_write,game_write,remote_calibrate,lost_pause;wire [1:0] requested_mode,game_action;wire signed [15:0] requested_yaw,requested_pitch;
 wire phone_active,phone_valid;wire signed [15:0] phone_x,phone_y;
 wire game_input_valid=phone_active?phone_valid:flags[1];
 wire signed [15:0] control_x=phone_active?phone_x:game_x;
 wire signed [15:0] control_y=phone_active?phone_y:game_y;
 wire signed [15:0] display_roll=phone_active?-phone_y:roll;
 wire signed [15:0] display_pitch=phone_active?phone_x:pitch;
 wire local_action=center_short||center_long||(|press);
 mode_controller controls(.clk_sys(clk_sys),.rst(rst),.sw(sw),.press(press),.center_short(center_short),.center_long(center_long),.scene_state(scene_state),
 .pose_valid(game_input_valid),.pose_hold(flags[2]),.remote_mode_write(mode_write),.remote_mode(requested_mode),.remote_view_write(view_write),.remote_yaw(requested_yaw),.remote_pitch(requested_pitch),
 .remote_game_write(game_write),.remote_game_action(game_action),.remote_pause(lost_pause),.remote_calibrate(remote_calibrate),
 .mode(mode),.view_yaw_cdeg(view_yaw),.view_pitch_cdeg(view_pitch),.scene_abort(scene_abort),.pause_req(pause_req),.resume_req(resume_req),.restart_req(restart_req),.calibrate(calibrate_candidate),.edit_parameter(edit_parameter));
 // SW3 edits the selected threshold instead of the view. A validates the final tuple.
 reg signed [31:0] edited;
 always @(posedge clk_sys)begin
  if(rst)begin local_cfg_write<=0;local_th<=3500;local_tc<=3300;local_rh<=8000;local_rc<=7500;edited<=0;end
  else begin local_cfg_write<=0;
   if(sw[3] && (press[3]||press[4]) && !remote_cfg_write)begin
    local_th<=temp_high;local_tc<=temp_clear;local_rh<=rh_high;local_rc<=rh_clear;local_cfg_write<=1;
    case(edit_parameter)
     0:if((press[4]&&temp_high<12500)|| (press[3]&&temp_high>temp_clear+100))local_th<=temp_high+(press[4]?100:-100);
     1:if((press[4]&&temp_clear<temp_high-100)|| (press[3]&&temp_clear> -4000))local_tc<=temp_clear+(press[4]?100:-100);
     2:if((press[4]&&rh_high<10000)|| (press[3]&&rh_high>rh_clear+100))local_rh<=rh_high+(press[4]?100:-100);
     3:if((press[4]&&rh_clear<rh_high-100)|| (press[3]&&rh_clear>=100))local_rc<=rh_clear+(press[4]?100:-100);
    endcase
   end
  end
 end
 game_engine #(.CLK_HZ(CLK_HZ)) game(.clk_sys(clk_sys),.rst(rst),.tick(tick),.enabled(mode==1),.input_valid(game_input_valid),.game_x(control_x),.game_y(control_y),
 .pause_req(pause_req),.resume_req(resume_req),.restart_req(restart_req),.scene_update(scene_update),.scene_ball_x(ball_x),.scene_ball_y(ball_y),.scene_level(level),
 .scene_state(scene_state),.scene_time_ms(scene_time),.scene_collisions(collisions),.result_valid(result_valid),.result_id(result_id));
 wire [9:0] x,y;wire de,hs,vs,vblank_start;
 vga_timing scan(.clk_pix(clk_pix),.rst_pix(rst_pix),.x(x),.y(y),.de(de),.hs(hs),.vs(vs),.vblank_start(vblank_start));
 wire renderer_busy,render_done,swap_pending,back_page,front_page,swap_done,wr_valid,wr_ready,oob;
 wire core_busy,core_done,aa_busy,aa_write;wire [16:0] aa_addr;wire [15:0] aa_data,aa_read_data;
 assign renderer_busy=core_busy||aa_busy;
 edge_smooth antialias(.clk_sys(clk_sys),.rst(rst||scene_abort),.start(core_done),.busy(aa_busy),.done(render_done),
 .write_pixel(aa_write),.memory_addr(aa_addr),.memory_data(aa_data),.read_data(aa_read_data));
 wire [31:0] swaps;wire [16:0] wr_addr,rd_addr;wire [15:0] wr_data,rd_data;
 reg frame_start;
 // One-cycle launch pulse; do not relaunch during the render_done-to-pending handoff.
 always @(posedge clk_sys)if(rst)frame_start<=0;else frame_start<=!frame_start && !renderer_busy && !core_done && !swap_pending && !render_done && !scene_abort;
 scene_renderer #(.SOLID(1)) renderer(.clk_sys(clk_sys),.rst(rst),.frame_start(frame_start),.scene_abort(scene_abort),.mode(mode),.roll(display_roll),.pitch(display_pitch),
 .view_yaw_cdeg(view_yaw),.view_pitch_cdeg(view_pitch),.scene_ball_x(ball_x),.scene_ball_y(ball_y),.busy(core_busy),.render_done(core_done),
 .pix_valid(wr_valid),.pix_ready(wr_ready),.pix_addr(wr_addr),.pix_color(wr_data));
 page_swap pages(.clk_sys(clk_sys),.rst_sys(rst),.render_done_sys(render_done),.back_page_sys(back_page),.swap_pending_sys(swap_pending),.swap_done_sys(swap_done),.swap_count_sys(swaps),
 .clk_pix(clk_pix),.rst_pix(rst_pix),.vblank_pix(vblank_start),.front_page_pix(front_page));
 framebuffer #(.VGA444_ONLY(1),.POSTFILTER(1)) buffer(.clk_sys(clk_sys),.rst_sys(rst),.back_page(back_page),.swap_pending(swap_pending),.wr_valid(wr_valid),.wr_ready(wr_ready),.wr_addr(wr_addr),.wr_data(wr_data),.oob_err(oob),
 .aa_active(aa_busy),.aa_write(aa_write),.aa_addr(aa_addr),.aa_data(aa_data),.aa_read_data(aa_read_data),
 .clk_pix(clk_pix),.front_page(front_page),.rd_addr(rd_addr),.rd_data(rd_data));
 wire [9:0] hx,hy;wire hde,hhs,hvs;wire [15:0] base_rgb,hud_rgb;wire out_de;
 pixel_fetch fetch(.clk_pix(clk_pix),.rst_pix(rst_pix),.x(x),.y(y),.de(de),.hs(hs),.vs(vs),.front_page(front_page),.rd_data(rd_data),.rd_addr(rd_addr),
 .hud_x(hx),.hud_y(hy),.hud_de(hde),.hud_hs(hhs),.hud_vs(hvs),.base_rgb(base_rgb));
 reg [31:0] previous_swaps;reg [15:0] fps;reg [9:0] fps_ms;
 wire [31:0] fps_delta=swaps-previous_swaps;
 always @(posedge clk_sys)if(rst)begin previous_swaps<=0;fps<=0;fps_ms<=0;end else if(ms_tick)begin
  if(fps_ms==999)begin fps_ms<=0;previous_swaps<=swaps;fps<=fps_delta>655?16'hffff:fps_delta*100;end else fps_ms<=fps_ms+1'b1;
 end
 hud_overlay u_hud(.clk_sys(clk_sys),.rst(rst),.flags(flags),.env_temp(env_temp),.board_temp(board_temp),.env_rh(env_rh),.mode(mode),.scene_state(scene_state),.scene_time_ms(scene_time),.render_fps_centi(fps),
 .clk_pix(clk_pix),.rst_pix(rst_pix),.vblank_start(vblank_start),.hud_x(hx),.hud_y(hy),.hud_base_rgb(base_rgb),.hud_de(hde),.hud_hs(hhs),.hud_vs(hvs),
 .hud_rgb(hud_rgb),.hud_de_o(out_de),.hud_hs_o(VGA_HS),.hud_vs_o(VGA_VS));
 assign VGA_R=out_de?hud_rgb[15:12]:4'd0;assign VGA_G=out_de?hud_rgb[10:7]:4'd0;assign VGA_B=out_de?hud_rgb[4:1]:4'd0;
 // Match the HUD output register: these coordinates describe the final VGA RGB.
 reg [9:0] preview_x,preview_y;
 always @(posedge clk_pix)if(rst_pix)begin preview_x<=0;preview_y<=0;end else begin preview_x<=hx;preview_y<=hy;end
 wire preview_txd,preview_busy;
 usb_frame_preview preview(.clk_sys(clk_sys),.rst_sys(rst),.clk_pix(clk_pix),.rst_pix(rst_pix),.enable(!sw[15]),
  .usb_rxd(UART_TXD_IN),.usb_txd(preview_txd),.busy(preview_busy),.pixel_de(out_de),
  .pixel_x(preview_x),.pixel_y(preview_y),.pixel_rgb({VGA_R,VGA_G,VGA_B}));
 wire [31:0] ethernet_dropped_lines,ethernet_sent_lines;
 wire ethernet_peer;
 ethernet_video network_preview(.clk_eth(clk_eth),.rst_eth(rst_eth),.phy_reset_n(ETH_RSTN),
  .rmii_crs_dv(ETH_CRSDV),.rmii_rxerr(ETH_RXERR),.rmii_rxd(ETH_RXD),.rmii_tx_en(ETH_TXEN),.rmii_txd(ETH_TXD),
  .clk_pix(clk_pix),.rst_pix(rst_pix),.pixel_de(out_de),.pixel_x(preview_x),.pixel_y(preview_y),.pixel_rgb({VGA_R,VGA_G,VGA_B}),
  .peer_active(ethernet_peer),.dropped_lines(ethernet_dropped_lines),.sent_lines(ethernet_sent_lines));
 wire rx_valid,rx_ready,tx_valid,tx_ready,link_error,ble_rx_pause;wire [7:0] rx_byte,tx_byte;wire ble_tx;
 wire [31:0] overflows,protocol_errors,dropped_results,dropped_events;wire online;
 (* ASYNC_REG="TRUE" *) reg [1:0] rts_sync;
 always @(posedge clk_sys)if(rst)rts_sync<=0;else rts_sync<={rts_sync[0],BLE_RTS_N};
 ble_link link(.clk_sys(clk_sys),.rst(rst||sw[15]),.rxd(BLE_RXD),.tx_allowed(!rts_sync[1]),.txd(ble_tx),
 .rx_valid(rx_valid),.rx_ready(rx_ready),.rx_byte(rx_byte),.rx_pause(ble_rx_pause),.tx_valid(tx_valid),.tx_ready(tx_ready),.tx_byte(tx_byte),.link_error(link_error),.overflow_count(overflows));
 // SW15 is a raw USB-UART console for RN4871 setup; business parser is reset there.
 assign BLE_TXD=sw[15]?UART_TXD_IN:ble_tx;assign UART_RXD_OUT=sw[15]?BLE_RXD:preview_txd;assign BLE_CTS_N=sw[15]?1'b0:ble_rx_pause;
 assign BLE_RESET_N=!rst;assign BLE_CONFIG_N=1'b1;
 wire req_valid,req_ready,rsp_valid,rsp_ready;wire [7:0] req_type,req_seq,req_len,rsp_type,rsp_seq,rsp_len;wire [383:0] req_payload,rsp_payload;
 ble_protocol protocol(.clk_sys(clk_sys),.rst(rst||sw[15]),.ms_tick(ms_tick),.link_error(link_error),.rx_valid(rx_valid),.rx_ready(rx_ready),.rx_byte(rx_byte),
 .req_valid(req_valid),.req_ready(req_ready),.req_type(req_type),.req_seq(req_seq),.req_len(req_len),.req_payload(req_payload),.error_count(protocol_errors),
 .rsp_valid(rsp_valid),.rsp_ready(rsp_ready),.rsp_type(rsp_type),.rsp_seq(rsp_seq),.rsp_len(rsp_len),.rsp_payload(rsp_payload),.tx_valid(tx_valid),.tx_ready(tx_ready),.tx_byte(tx_byte));
 command_router router(.clk_sys(clk_sys),.rst(rst||sw[15]),.ms_tick(ms_tick),.ms(ms),.remote_enable(sw[2]),.local_action(local_action||local_cfg_write),.mode(mode),.scene_state(scene_state),
 .sense_flags(flags),.roll(roll),.pitch(pitch),.env_temp(env_temp),.board_temp(board_temp),.env_rh(env_rh),.fps(fps),.scene_time_ms(scene_time),.scene_collisions(collisions),.result_valid(result_valid),.result_id(result_id),
 .req_valid(req_valid),.req_ready(req_ready),.req_type(req_type),.req_seq(req_seq),.req_len(req_len),.req_payload(req_payload),.rsp_valid(rsp_valid),.rsp_ready(rsp_ready),.rsp_type(rsp_type),.rsp_seq(rsp_seq),.rsp_len(rsp_len),.rsp_payload(rsp_payload),
 .online(online),.lost_remote_pause(lost_pause),.mode_write(mode_write),.requested_mode(requested_mode),.view_write(view_write),.requested_yaw(requested_yaw),.requested_pitch(requested_pitch),
 .game_write(game_write),.game_action(game_action),.calibrate(remote_calibrate),.cfg_write(remote_cfg_write),.cfg_temp_high(remote_th),.cfg_temp_clear(remote_tc),.cfg_rh_high(remote_rh),.cfg_rh_clear(remote_rc),
 .phone_active(phone_active),.phone_valid(phone_valid),.phone_x(phone_x),.phone_y(phone_y),
 .cfg_accepted(cfg_accepted),.cfg_rejected(cfg_rejected),.dropped_results(dropped_results),.dropped_events(dropped_events));
 wire [31:0] digits;wire [7:0] decimal_points;
 display_status numeric_status(.clk_sys(clk_sys),.rst(rst),.ms_tick(ms_tick),.ms(ms),.scene_time_ms(scene_time),.mode(mode),.edit_parameter(edit_parameter),.edit_mode(sw[3]),.flags(flags),
 .env_temp(env_temp),.board_temp(board_temp),.temp_high(temp_high),.temp_clear(temp_clear),.env_rh(env_rh),.rh_high(rh_high),.rh_clear(rh_clear),.digits(digits),.decimal_points(decimal_points));
 seg_display segments(.clk_sys(clk_sys),.rst(rst),.digits(digits),.decimal_points(decimal_points),.an(AN),.seg({CG,CF,CE,CD,CC,CB,CA}),.dp(DP));
 assign LED={sw[15],sw[14],sw[2],oob,|protocol_errors,|overflows,online,scene_state,flags[5:0]};
endmodule
