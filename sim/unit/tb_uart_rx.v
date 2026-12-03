`timescale 1ns/1ps
module tb_uart_rx;
 reg clk=0,rst=1,rxd=1;always #5 clk=~clk;wire valid,error;wire [7:0] data;integer n=0,errors=0;
 uart_rx #(.CLKS_PER_BIT(8)) dut(clk,rst,rxd,valid,data,error);
 always @(posedge clk)begin if(valid)begin if(data!=8'ha5)$fatal(1,"UART byte");n=n+1;end if(error)errors=errors+1;end
 task bit_out;input b;begin rxd=b;repeat(8)@(negedge clk);end endtask
 task frame;input good;integer i;reg [7:0] b;begin b=8'ha5;bit_out(0);for(i=0;i<8;i=i+1)bit_out(b[i]);bit_out(good);bit_out(1);end endtask
 initial begin repeat(3)@(negedge clk);rst=0;
  rxd=0;@(negedge clk);rxd=1;repeat(10)@(negedge clk);if(n||errors)$fatal(1,"false start accepted");
  frame(1);frame(0);repeat(4)@(negedge clk);if(n!=1||errors!=1)$fatal(1,"stop-bit validation");
  $display("PASS tb_uart_rx");$finish;
 end
endmodule
