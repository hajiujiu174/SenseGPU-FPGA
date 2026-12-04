`timescale 1ns/1ps
// Explicit 8K banks avoid Vivado padding a 75K deep array to 96K words.
// Four-bit color planes need ten RAMB36; sixteen-bit depth needs forty.
// Dual clocks, independent write/read, one-cycle synchronous read latency.
module banked_pixel_ram #(parameter integer DATA_BITS=4,WORDS=76800,WRITE_READ=0)(
 input wire wr_clk,wr_enable,input wire [16:0] wr_addr,input wire [DATA_BITS-1:0] wr_data,
 input wire rd_clk,rd_enable,input wire [16:0] rd_addr,output wire [DATA_BITS-1:0] rd_data,
 output wire [DATA_BITS-1:0] wr_read_data
);
 localparam BANKS=(WORDS+8191)/8192;
 wire [DATA_BITS-1:0] bank_output[0:BANKS-1];reg [3:0] read_bank;
 wire [DATA_BITS-1:0] write_read_output[0:BANKS-1];reg [3:0] write_read_bank;
 always @(posedge wr_clk)if(WRITE_READ)write_read_bank<=wr_addr[16:13];
 always @(posedge rd_clk)if(rd_enable)read_bank<=rd_addr[16:13];
 genvar b;
 generate for(b=0;b<BANKS;b=b+1)begin: bank
  (* ram_style="block" *) reg [DATA_BITS-1:0] memory[0:8191];
  reg [DATA_BITS-1:0] q;
  always @(posedge wr_clk)if(wr_enable && wr_addr[16:13]==b)memory[wr_addr[12:0]]<=wr_data;
  always @(posedge rd_clk)if(rd_enable)q<=memory[rd_addr[12:0]];
  assign bank_output[b]=q;
  if(WRITE_READ)begin: read_on_write_port
   reg [DATA_BITS-1:0] qa;
   always @(posedge wr_clk)qa<=memory[wr_addr[12:0]];
   assign write_read_output[b]=qa;
  end else begin: no_write_read
   assign write_read_output[b]=0;
  end
 end endgenerate
 assign rd_data=read_bank<BANKS?bank_output[read_bank]:{DATA_BITS{1'b0}};
 assign wr_read_data=WRITE_READ && write_read_bank<BANKS?write_read_output[write_read_bank]:{DATA_BITS{1'b0}};
endmodule
