// SPDX-License-Identifier: GPL-3.0-or-later

module memory_router
(
	input  [31:0] cpu_addr,

	input         cchip,
	input         ckick,
	input         wr,

	input         bootrom,
	input         cdtv_mode,
	input         ar_on,

	input         z2ram_ena,
`ifdef MISTER_CHAMELEON96
	input       [1:0] z2ram_size, // 0/2/4/8 MiB
`endif
	input   [4:0] z3ram_base0,
	input         z3ram_ena0,
	input   [3:0] z3ram_base1,
	input         z3ram_ena1,
	input         rtg_ena,
	input   [8:0] rtg_base,

	output        sel_chipram,
	output        sel_kickram,
	output        sel_kicklower,
	output        sel_z2ram,
	output        sel_z3ram0,
	output        sel_z3ram1,
	output        sel_zram,
	output        sel_dd,
	output        sel_rtg,

	output [28:1] ramaddr
);

assign sel_z3ram0   = (cpu_addr[31:27] == z3ram_base0) && z3ram_ena0;
assign sel_z3ram1   = (cpu_addr[31:28] == z3ram_base1) && z3ram_ena1;
`ifdef MISTER_CHAMELEON96
// Zorro II starts at $200000. Do not respond beyond the board advertised
// by AutoConfig. The CPU and CD DMA must translate the same address.
wire [2:0] z2_page = cpu_addr[23:21];
wire [2:0] z2_pages = (z2ram_size == 2'd3) ? 3'd4 : {1'b0, z2ram_size};
assign sel_z2ram = !cpu_addr[31:24] && z2ram_ena && |z2_page && z2_page <= z2_pages;
`else
assign sel_z2ram    = !cpu_addr[31:24] && (cpu_addr[23] ^ |cpu_addr[22:21]) && z2ram_ena; // addr[23:21] = 1..4
`endif
assign sel_zram     = sel_z3ram0 | sel_z3ram1 | sel_z2ram;
assign sel_dd       = (cpu_addr[31:16] == 16'h00DD) && (cpu_addr[15:13] == 3'b010);
assign sel_rtg      = (rtg_ena && (cpu_addr[31:23] == rtg_base)) || (cpu_addr[31:24] == 8'h02);

// don't sel_kickram when writing
assign sel_kickram   = !cpu_addr[31:24] && (&cpu_addr[23:19] || (!cdtv_mode && cpu_addr[23:19] == 5'b11100) || (cpu_addr[23:19] == 5'b10101 && !ar_on) || (cpu_addr[23:19] == 5'b10110)) && ckick && wr;
assign sel_kicklower = !cpu_addr[31:24] && (cpu_addr[23:18] == 6'b111110);
assign sel_chipram   = !cpu_addr[31:21] && cchip;

//       Main  DDx  RTG  8M  128M  256M
//       ----  ---  ---  --  ----  ----
//        SDR  DDR  RTG  Z2  Z3_0  Z3_1
// 28      0    0    0   1    0     1
// 27      0    0    0   1    1     X
// 26      0    1    1   0    X     X
// 25-23   0   111  110  0    X     X
// supported configs: SDR + (Z2, Z3_1, Z3_0+Z3_1)
//
// This is the mapping to the sram

assign ramaddr[28]    = sel_z2ram | sel_z3ram1;
assign ramaddr[27]    = sel_z3ram0 | (sel_z3ram1 & cpu_addr[27]);
`ifdef MISTER_CHAMELEON96
// Kickstart is in DDR3 too: 26 = 1, 25..23 = 101
assign ramaddr[26:23] = (sel_z3ram0 | sel_z3ram1) ? cpu_addr[26:23] : sel_kickram ? 4'b1101 : (sel_rtg ? 4'b1110 : {4{sel_dd}});
`else
assign ramaddr[26:23] = (sel_z3ram0 | sel_z3ram1) ? cpu_addr[26:23] : (sel_rtg ? 4'b1110 : {4{sel_dd}});
`endif
`ifdef MISTER_CHAMELEON96
// Keep the full 8 MiB contiguous at physical $18000000. Otherwise the
// CPU's $7fffff/$800000 transition wraps into the bottom of the window.
// Turbo instruction fetches must see the same Kickstart mirrors as Gary.
wire [3:0] kick_page = (cpu_addr[23:19] == 5'b10101) ? 4'hf :
                       (cpu_addr[23:19] == 5'b10110) ? 4'hc : cpu_addr[22:19];
assign ramaddr[22:19] = sel_z2ram ? {z2_page[1:0] - 2'd1, cpu_addr[20:19]} :
                        sel_kickram ? kick_page : ({4{sel_dd}} | cpu_addr[22:19]);
`else
assign ramaddr[22:19] = {4{sel_dd}} | cpu_addr[22:19];
`endif
assign ramaddr[18]    =    sel_dd   | (sel_kicklower & bootrom) | cpu_addr[18];
assign ramaddr[17:16] = {2{sel_dd}} | cpu_addr[17:16];
assign ramaddr[15:1]  = cpu_addr[15:1];

endmodule
