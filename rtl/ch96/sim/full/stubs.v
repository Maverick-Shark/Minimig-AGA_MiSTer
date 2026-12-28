module altsyncram(address_a,byteena_a,clock0,data_a,wren_a,address_b,clocken0,q_b,aclr0,aclr1,addressstall_a,addressstall_b,byteena_b,clock1,clocken1,clocken2,clocken3,data_b,eccstatus,q_a,rden_a,rden_b,wren_b);
parameter address_aclr_b="",address_reg_b="",byte_size=8,clock_enable_input_a="",clock_enable_input_b="",clock_enable_output_b="",intended_device_family="",lpm_type="",numwords_a=256,numwords_b=256,operation_mode="",outdata_aclr_b="",outdata_reg_b="",power_up_uninitialized="",read_during_write_mode_mixed_ports="",widthad_a=8,widthad_b=8,width_a=32,width_b=32,width_byteena_a=4;
input [7:0] address_a,address_b; input [3:0] byteena_a; input clock0,wren_a,clocken0,aclr0,aclr1,addressstall_a,addressstall_b,byteena_b,clock1,clocken1,clocken2,clocken3,rden_a,rden_b,wren_b; input [31:0] data_a,data_b; output reg [31:0] q_b; output [31:0] q_a; output [2:0] eccstatus;
reg [31:0] m[0:255]; integer i; always @(posedge clock0) if(clocken0) begin q_b<=m[address_b]; if(wren_a) for(i=0;i<4;i=i+1) if(byteena_a[i]) m[address_a][8*i +: 8]<=data_a[8*i +: 8]; end
endmodule
module dpram #(parameter addr_width=8, data_width=8, mem_init_file="") (input clock, input [addr_width-1:0] address_a, input [data_width-1:0] data_a, input enable_a, wren_a, output reg [data_width-1:0] q_a, input cs_a, input [addr_width-1:0] address_b, input [data_width-1:0] data_b, input enable_b, wren_b, output reg [data_width-1:0] q_b, input cs_b);
reg [data_width-1:0] m[0:(1<<addr_width)-1];
always @(posedge clock) begin q_a<=wren_a?data_a:m[address_a]; if(wren_a) m[address_a]<=data_a; end always @(posedge clock) begin q_b<=wren_b?data_b:m[address_b]; if(wren_b) m[address_b]<=data_b; end
endmodule
module a2065(input clk_sys,rst_n_sys, input [23:1] cpu_addr, input [15:0] cpu_data_in, output [15:0] cpu_data_out, input cpu_rw,cpu_as_n,cpu_uds_n,cpu_lds_n,sel, output nrdy,int2, input [7:0] card_base, input card_configured, input clk_ddr, output [28:0] mem_address, output [7:0] mem_burstcount, output mem_read, input [63:0] mem_readdata, input mem_readdatavalid, output [63:0] mem_writedata, output [7:0] mem_byteenable, output mem_write, input mem_waitrequest);
assign cpu_data_out=0, nrdy=0, int2=0, mem_read=0, mem_write=0; endmodule
module toccata #(parameter CLK_FREQUENCY=1)(input clk,rst,hsync, input [15:0] data_in, output [15:0] data_out, input [15:1] addr, input rd,hwr,lwr,sel, output toc_int, output [15:0] out_left,out_right);
assign data_out=0, toc_int=0; endmodule
