`timescale 1ns/1ps
// Sensor/control timeouts use CLK_HZ=100k for accelerated functional testing.
// VGA and MMCM retain their real 25 MHz / 800x525 timing.
module tb_system_top;
 reg clk=0,reset_n=0,center=0,ble_rx=1;reg [15:0] switches=0;always #5 clk=~clk;
 wire miso,cs,sclk,mosi,ble_tx;tri1 h_scl,h_sda,t_scl,t_sda;
 wire [3:0] r,g,b;wire hs,vs;wire [15:0] led;wire [7:0] an;wire ca,cb,cc,cd,ce,cf,cg,dp;
 system_top #(.CLK_HZ(100000),.DEBOUNCE(3)) dut(
 .CLK100MHZ(clk),.CPU_RESETN(reset_n),.BTNC(center),.BTNU(1'b0),.BTND(1'b0),.BTNL(1'b0),.BTNR(1'b0),.SW(switches),
 .ACL_MISO(miso),.ACL_CSN(cs),.ACL_SCLK(sclk),.ACL_MOSI(mosi),.HYGRO_SCL(h_scl),.HYGRO_SDA(h_sda),.TMP_SCL(t_scl),.TMP_SDA(t_sda),
 .BLE_RXD(ble_rx),.BLE_RTS_N(1'b0),.BLE_TXD(ble_tx),.BLE_CTS_N(),.BLE_RESET_N(),.BLE_CONFIG_N(),.UART_TXD_IN(1'b1),.UART_RXD_OUT(),
 .VGA_R(r),.VGA_G(g),.VGA_B(b),.VGA_HS(hs),.VGA_VS(vs),.LED(led),.AN(an),.CA(ca),.CB(cb),.CC(cc),.CD(cd),.CE(ce),.CF(cf),.CG(cg),.DP(dp));
 adxl362_model accel(.cs_n(cs),.sclk(sclk),.mosi(mosi),.miso(miso),.id_bad(1'b0),.data_ready(1'b1),.x(16'sd0),.y(16'sd0),.z(-16'sd1000),.configured());
 i2c_sensor_model #(.HYGRO(1)) hygro(.scl(h_scl),.sda(h_sda),.enabled(1'b1),.bad_id(1'b0),.raw(32'h65008000),.configured(),.reads());
 i2c_sensor_model board(.scl(t_scl),.sda(t_sda),.enabled(1'b1),.bad_id(1'b0),.raw(32'h00000c80),.configured(),.reads());
 wire byte_valid,byte_error;wire [7:0] byte_data;
 uart_rx monitor(.clk_sys(dut.clk_sys),.rst(dut.rst),.rxd(ble_tx),.valid(byte_valid),.data(byte_data),.error(byte_error));
 reg [7:0] received[0:255];integer count=0,frames=0;reg old_front=0,prior_blank=0;
 always @(posedge dut.clk_sys)if(!dut.rst)begin
  if(dut.wr_valid&&dut.wr_ready && (dut.back_page==dut.front_page||dut.wr_addr>76799))$fatal(1,"invalid framebuffer ownership/address");
  if(dut.aa_write && (dut.back_page==dut.front_page || dut.swap_pending || dut.aa_addr>76799))$fatal(1,"AA wrote outside its owned back page");
  if(byte_error)$fatal(1,"UART framing in system");
  if(byte_valid)begin received[count]=byte_data;count=count+1;end
 end
 always @(posedge dut.clk_pix)begin
  if(!dut.rst_pix)begin
   if(dut.front_page!=old_front)begin if(!prior_blank)$fatal(1,"page swapped outside vblank pulse");frames=frames+1;$display("SYSTEM_FRAME %d at %t",frames,$time);end
   if($isunknown({r,g,b,hs,vs}))$fatal(1,"unknown VGA output");
  end
  old_front=dut.front_page;prior_blank=dut.vblank_start;
 end
 task serial_byte;input [7:0] value;integer i;begin
  @(negedge clk);ble_rx=0;repeat(868)@(negedge clk);
  for(i=0;i<8;i=i+1)begin ble_rx=value[i];repeat(868)@(negedge clk);end
  ble_rx=1;repeat(868)@(negedge clk);
 end endtask
 initial begin
  #200;reset_n=1;
  wait(dut.flags[1]&&dut.flags[3]&&dut.flags[5]);
  switches=1;repeat(10)@(negedge clk);center=1;repeat(10)@(negedge clk);center=0;
  wait(dut.scene_state==1);wait(dut.scene_time>=20);
  center=1;repeat(10)@(negedge clk);center=0;wait(dut.scene_state==2);
  serial_byte('ha5);serial_byte('h5a);serial_byte(1);serial_byte(1);serial_byte(0);serial_byte(0);serial_byte('h44);serial_byte('hc5);
  wait(count>=15);
  if(received[0]!=8'ha5||received[1]!=8'h5a||received[3]!=8'h84||received[5]!=7||received[6]!=1)$fatal(1,"HELLO did not traverse system UART/protocol/router");
  wait(frames>=2);if(dut.oob)$fatal(1,"oob flag");
  switches=0;wait(dut.mode==0);wait(frames>=3);
  $display("PASS tb_system_top: three real VGA swaps, sensors, local game/pause, wire UART HELLO, TWIN mode");$finish;
 end
 initial begin #60000000;$fatal(1,"system timeout: flags=%h state=%d frames=%d bytes=%d",dut.flags,dut.scene_state,frames,count);end
endmodule
