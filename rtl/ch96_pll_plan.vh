// Chameleon96 clock plan (roadmap Step 2, Appendix B.2). One fractional PLL,
// reference 50 MHz, N = 1: VCO = 50 x (M + K / 2^32), output = VCO / C.
// outclk0 = clk_114, outclk1 = clk_sys, outclk2 = clk_ram = R x clk_sys,
// outclk3 = clk_cap = clk_ram delayed by CH96_CAP_TAPS phase steps (about 0.15 of
// its period), then moved at run time. One phase step is 1/8 of the VCO period,
// so clk_ram has 8 x CH96_CRAM steps per period.
// The ratio R is 5 by default; define CH96_SCLK_6X or CH96_SCLK_7X for 6 or 7.
// docs/ch96/verify/check_pll_plan.py checks these numbers.
`ifndef CH96_PLL_PLAN_VH
`define CH96_PLL_PLAN_VH

`ifdef CH96_SCLK_7X
	`define CH96_R           7
	`define CH96_VCO_STR     "794.504480 MHz"
	`define CH96_FRAM_STR    "198.626120 MHz"
	`define CH96_M_PAL       15
	`define CH96_M_PAL_HI    8
	`define CH96_M_PAL_LO    7
	`define CH96_M_PAL_ODD   "true"
	`define CH96_K_PAL_STR   "3822905723"
	`define CH96_K_PAL       32'd3822905723
	`define CH96_M_NTSC      16
	`define CH96_K_NTSC      32'd156180629
	`define CH96_C114        7
	`define CH96_C114_HI     4
	`define CH96_C114_LO     3
	`define CH96_C114_ODD    "true"
	`define CH96_CSYS        28
	`define CH96_CSYS_HALF   14
	`define CH96_CRAM        4
	`define CH96_CRAM_HALF   2
	`define CH96_CAP_TAPS    5
	`define CH96_CAP_PRST    1
	`define CH96_CAP_PHMUX   5
	`define CH96_CAP_STR     "787 ps"
`elsif CH96_SCLK_6X
	`define CH96_R           6
	`define CH96_VCO_STR     "1021.505760 MHz"
	`define CH96_FRAM_STR    "170.250960 MHz"
	`define CH96_M_PAL       20
	`define CH96_M_PAL_HI    10
	`define CH96_M_PAL_LO    10
	`define CH96_M_PAL_ODD   "false"
	`define CH96_K_PAL_STR   "1847330718"
	`define CH96_K_PAL       32'd1847330718
	`define CH96_M_NTSC      20
	`define CH96_K_NTSC      32'd2655070692
	`define CH96_C114        9
	`define CH96_C114_HI     5
	`define CH96_C114_LO     4
	`define CH96_C114_ODD    "true"
	`define CH96_CSYS        36
	`define CH96_CSYS_HALF   18
	`define CH96_CRAM        6
	`define CH96_CRAM_HALF   3
	`define CH96_CAP_TAPS    7
	`define CH96_CAP_PRST    1
	`define CH96_CAP_PHMUX   7
	`define CH96_CAP_STR     "857 ps"
`else
	`define CH96_R           5
	`define CH96_VCO_STR     "1135.006400 MHz"
	`define CH96_FRAM_STR    "141.875800 MHz"
	`define CH96_M_PAL       22
	`define CH96_M_PAL_HI    11
	`define CH96_M_PAL_LO    11
	`define CH96_M_PAL_ODD   "false"
	`define CH96_K_PAL_STR   "3007026863"
	`define CH96_K_PAL       32'd3007026863
	`define CH96_M_NTSC      22
	`define CH96_K_NTSC      32'd3904515724
	`define CH96_C114        10
	`define CH96_C114_HI     5
	`define CH96_C114_LO     5
	`define CH96_C114_ODD    "false"
	`define CH96_CSYS        40
	`define CH96_CSYS_HALF   20
	`define CH96_CRAM        8
	`define CH96_CRAM_HALF   4
	`define CH96_CAP_TAPS    10
	`define CH96_CAP_PRST    2
	`define CH96_CAP_PHMUX   2
	`define CH96_CAP_STR     "1101 ps"
`endif

`endif
