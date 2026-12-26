// Chameleon96 PLL wrapper (roadmap Step 2).  Instance names pll (in emu) and
// pll_inst keep the clock names of the DE10 PLL, so Minimig.sdc applies.
module pll_ch96 (
	input  wire        refclk,
	input  wire        rst,
	output wire        outclk_0,          // clk_114
	output wire        outclk_1,          // clk_sys
	output wire        outclk_2,          // clk_ram
	output wire        outclk_3,          // clk_cap
	output wire        locked,
	input  wire [63:0] reconfig_to_pll,
	output wire [63:0] reconfig_from_pll
);

	pll_ch96_0002 pll_inst (
		.refclk            (refclk),
		.rst               (rst),
		.outclk_0          (outclk_0),
		.outclk_1          (outclk_1),
		.outclk_2          (outclk_2),
		.outclk_3          (outclk_3),
		.locked            (locked),
		.reconfig_to_pll   (reconfig_to_pll),
		.reconfig_from_pll (reconfig_from_pll)
	);

endmodule
