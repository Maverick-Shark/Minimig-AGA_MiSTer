// bram.vhd's dpram as the M10K block behaves (altsyncram BIDIR_DUAL_PORT, a clock enable on both
// ports, read-during-write between the ports DONT_CARE):
//  * a port does nothing while its enable is low. Its output keeps the word of its last enabled clock
//  * both ports write one address in the same clock   -> the cell keeps an unknown mix of both words
//  * one port reads the address the other port writes -> the reader sees an unknown mix of old and new
// +hwram=0 turns the last two off (the newest data everywhere). Collisions are counted and reported,
// not with +hwquiet=1.
module dpram
#(
	parameter addr_width    = 8,
	parameter data_width    = 8,
	parameter mem_init_file = " "
)
(
	input                       clock,
	input      [addr_width-1:0] address_a,
	input      [data_width-1:0] data_a,
	input tri1                  enable_a,        // not connected = on, as in the VHDL
	input                       wren_a,
	output     [data_width-1:0] q_a,
	input tri1                  cs_a,
	input      [addr_width-1:0] address_b,
	input      [data_width-1:0] data_b,
	input tri1                  enable_b,
	input                       wren_b,
	output     [data_width-1:0] q_b,
	input tri1                  cs_b
);
localparam W = data_width;
reg [W-1:0] mem [0:(1<<addr_width)-1];
reg [W-1:0] qa = 0, qb = 0;
integer     n_ww = 0, n_rw = 0, on = 1, quiet = 0;

initial begin : init
	integer i;
	for (i = 0; i < (1<<addr_width); i = i + 1) mem[i] = '0;
	if (!$value$plusargs("hwram=%d", on)) on = 1;
	if (!$value$plusargs("hwquiet=%d", quiet)) quiet = 0;
end

function automatic [W-1:0] rnd();
	integer k;
	for (k = 0; k < W; k = k + 32) rnd = (rnd << 32) | W'($urandom);
endfunction

wire wa   = enable_a & wren_a & cs_a;
wire wb   = enable_b & wren_b & cs_b;
wire same = (address_a == address_b) && enable_a && enable_b;
always @(posedge clock) begin : ram
	reg [W-1:0] m, old;
	old = mem[address_a];
	m   = rnd();
	if (wa) mem[address_a] <= data_a;
	if (wb) mem[address_b] <= data_b;
	if (enable_a) qa <= wa ? data_a : mem[address_a];
	if (enable_b) qb <= wb ? data_b : mem[address_b];
	if (same && wa && wb) begin
		if (on != 0) mem[address_a] <= (data_a & m) | (data_b & ~m);
		n_ww <= n_ww + 1;
		if (!quiet && n_ww < 4) $display("[ram] %m both ports write %h: a=%h b=%h t=%0t", address_a, data_a, data_b, $time);
	end
	else if (same && wb) begin
		qa <= (on != 0) ? ((old & m) | (data_b & ~m)) : data_b;
		n_rw <= n_rw + 1;
	end
	else if (same && wa) qb <= (on != 0) ? ((old & m) | (data_a & ~m)) : data_a;
end
assign q_a = cs_a ? qa : '1;
assign q_b = cs_b ? qb : '1;
final if ((n_ww != 0 || n_rw != 0) && !quiet) $display("[ram] %m: %0d write/write and %0d read/write collisions", n_ww, n_rw);
endmodule
