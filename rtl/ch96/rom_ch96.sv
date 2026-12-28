`timescale 1ns/1ps

// rom_ch96 -- the ROM side of Minimig's chip bus (Kickstart $E00000/$F80000 and mirrors, HRTmon /
// Action Replay at $A00000) in DDR3, byte $18800000 + ram_address. The CPU is held (nrdy
// -> DTACK) until its word is there; Main's uploads use the same path with the CPU halted.
//
// A direct-mapped cache (2^LB lines of 8 bytes) looks up the address at every clk_28, before AS, so a
// word that is there costs no wait state (measured: Kickstart's memory clear loop runs at
// the speed of the stock memory). A miss fetches the line and the next one; a hit fetches
// the next line if it is missing. A write drops its line.

module rom_ch96 #(
	parameter integer LB = 8                 // log2(lines): 8 = 2 KB
) (
	// bus side, clk_28
	input  wire        clk_28,
	input  wire        rst,
	input  wire        as,               // bus cycle in progress
	input  wire        sel,              // to ROM / cartridge memory (from the address, any phase)
	input  wire        rd,
	input  wire        wr_ok,            // write data and lanes are valid
	input  wire  [1:0] be,
	input  wire [22:1] addr,             // as ram_address
	input  wire [15:0] wdata,
	output wire        nrdy,
	output wire [15:0] q,                // valid while ~nrdy

	// DDR3 side, clk_114 (Avalon)
	input  wire        clk_114,
	output reg  [28:0] m_address = 29'd0,
	output reg   [7:0] m_burstcount = 8'd1,
	output reg         m_read = 1'b0,
	output reg         m_write = 1'b0,
	output reg  [63:0] m_writedata = 64'd0,
	output reg   [7:0] m_byteenable = 8'd0,
	input  wire        m_waitrequest,
	input  wire [63:0] m_readdata,
	input  wire        m_readdatavalid
);

	localparam integer TB = 20 - LB;

	// ---------------------------------------------------------------- clk_28: cache
	reg    [63:0] dmem  [0:(1<<LB)-1];
	reg    [TB:0] tmem  [0:(1<<LB)-1];       // {valid, tag}
	reg    [TB:0] tmemn [0:(1<<LB)-1];       // copy, to look up the next line at the same time
	integer i;
	initial for (i = 0; i < (1<<LB); i = i + 1) begin tmem[i] = 0; tmemn[i] = 0; end

	wire [22:3] nx = addr[22:3] + 1'd1;
	reg  [22:1] aq = 22'd0;                  // address of the lookup results
	reg  [22:3] nq = 20'd0;
	reg  [63:0] dq = 64'd0;
	reg  [TB:0] tq = 0, tnq = 0;

	reg         f_we = 1'b0, f_v = 1'b0;     // line write: fill or invalidate
	reg  [22:3] f_a = 20'd0;
	reg  [63:0] f_d = 64'd0;

	always @(posedge clk_28) begin
		if (f_we) begin
			dmem [f_a[LB+2:3]] <= f_d;
			tmem [f_a[LB+2:3]] <= {f_v, f_a[22:LB+3]};
			tmemn[f_a[LB+2:3]] <= {f_v, f_a[22:LB+3]};
		end
		aq  <= addr;
		nq  <= nx;
		dq  <= dmem [addr[LB+2:3]];
		tq  <= tmem [addr[LB+2:3]];
		tnq <= tmemn[nx[LB+2:3]];
	end

	wire same = (aq == addr);
	wire hit  = same & tq[TB]  & (tq[TB-1:0]  == aq[22:LB+3]);
	wire hitn = same & tnq[TB] & (tnq[TB-1:0] == nq[22:LB+3]);
	reg  wdone = 1'b0;
	// once the word is there it is kept until the end of the cycle: a line fetched ahead earlier
	// may still replace the one it came from
	reg         held = 1'b0;
	reg  [22:1] ha = 22'd0;
	reg  [15:0] hq = 16'd0;
	wire        hold = held & (ha == addr);
	wire [15:0] cq   = dq[{aq[2:1], 4'b0000} +: 16];
	always @(posedge clk_28) begin
		held <= as & sel & rd & (hit | hold);
		if (~hold) begin ha <= addr; hq <= cq; end
	end
	assign nrdy = sel & ~(rd ? (hit | hold) : wdone);
	assign q    = hold ? hq : cq;

	// ---------------------------------------------------------------- clk_28: requests
	// one at a time; the fields are stable before `req` toggles and until the last answer
	reg         as0 = 1'b0, as1 = 1'b0;      // two clocks of AS: address and decode are settled
	reg         req = 1'b0, r_wr = 1'b0, busy = 1'b0;
	reg   [1:0] r_n = 2'd0, k = 2'd0;        // lines requested / already stored
	reg  [22:3] r_a = 20'd0;
	reg  [15:0] r_d = 16'd0;
	reg   [7:0] r_be = 8'd0;
	reg   [1:0] got = 2'd0, got28 = 2'd0;    // answers received (clk_114), sampled
	reg  [63:0] b0 = 64'd0, b1 = 64'd0;
	reg         settle = 1'b0;               // the lookup after a line write is not valid yet

	always @(posedge clk_28) begin
		as0    <= as;
		as1    <= as0 & as;
		got28  <= got;
		f_we   <= 1'b0;
		settle <= f_we;
		if (!as) wdone <= 1'b0;

		if (busy) begin
			if (got28 != k) begin
				k <= k + 1'd1;
				if (!r_wr) begin f_we <= 1'b1; f_v <= 1'b1; f_a <= r_a + k; f_d <= k[0] ? b1 : b0; end
				if (k + 1'd1 == r_n) busy <= 1'b0;
			end
		end
		else if (as1 & as & sel & same & ~f_we & ~settle & ~rst & got28 == 2'd0) begin
			if (rd ? (~hit | ~hitn) : (wr_ok & ~wdone)) begin
				r_wr <= ~rd;
				r_a  <= (rd & hit) ? nq : aq[22:3];
				// The last 64-bit word borders RTG. Never tag a framebuffer
				// read as the first line of the ROM window.
				r_n  <= (rd & ~hit & ~&aq[22:3]) ? 2'd2 : 2'd1;
				r_d  <= wdata;
				r_be <= {6'd0, be} << {aq[2:1], 1'b0};
				k    <= 2'd0;
				req  <= ~req;
				busy <= 1'b1;
				if (!rd) begin wdone <= 1'b1; f_we <= 1'b1; f_v <= 1'b0; f_a <= aq[22:3]; end   // posted
			end
		end
	end

	// ---------------------------------------------------------------- clk_114: DDR3
	reg [2:0] rq = 3'b000;
	reg       bz = 1'b0;
	reg [1:0] b28 = 2'b00;
	always @(posedge clk_114) begin
		rq  <= {rq[1:0], req};
		b28 <= {b28[0], busy};
		if (rq[2] != rq[1]) begin
			m_address    <= {9'b0001_1_00_01, r_a};
			m_burstcount <= {6'd0, r_n};
			m_read       <= ~r_wr;
			m_write      <= r_wr;
			m_writedata  <= {4{r_d}};
			m_byteenable <= r_wr ? r_be : 8'hFF;
			bz           <= 1'b1;
		end
		else if ((m_read | m_write) & ~m_waitrequest) begin
			m_read  <= 1'b0;
			m_write <= 1'b0;
			if (m_write) got <= 2'd1;
		end
		if (bz & m_readdatavalid) begin
			if (got[0]) b1 <= m_readdata; else b0 <= m_readdata;
			got <= got + 1'd1;
		end
		if (bz & (got == r_n) & ~b28[1]) begin got <= 2'd0; bz <= 1'b0; end      // clk_28 has taken everything
	end

endmodule
