// The cache's RAM (dpram of bram.vhd) for this test: rtl/sim/system/sim_lib/dpram.sv without its
// port defaults, which the CI's Verilator 5.020 cannot parse. cpu_cache_new connects these ports only.

module dpram #(parameter addr_width = 8, parameter data_width = 8)
(
	input                   clock,

	input  [addr_width-1:0] address_a,
	input  [data_width-1:0] data_a,
	input                   wren_a,
	output [data_width-1:0] q_a,

	input  [addr_width-1:0] address_b,
	input  [data_width-1:0] data_b,
	input                   wren_b,
	output [data_width-1:0] q_b
);

	reg [data_width-1:0] mem [0:(1<<addr_width)-1];
	reg [addr_width-1:0] ra, rb;

	initial for (int i = 0; i < (1<<addr_width); i++) mem[i] = '0;

	always @(posedge clock) begin
		ra <= address_a;
		rb <= address_b;
		if (wren_a) mem[address_a] <= data_a;
		if (wren_b) mem[address_b] <= data_b;
	end

	assign q_a = mem[ra];
	assign q_b = mem[rb];

endmodule
