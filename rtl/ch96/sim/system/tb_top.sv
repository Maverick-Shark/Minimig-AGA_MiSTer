// The core's emu (Minimig.sv) as Quartus builds it for the Chameleon96, with models of the PLL, the DDR3
// port and Chip RAM (or, with REALPS, the real PSRAM controller and two modelled chips). sim_main.cpp
// drives the clocks and the HPS bus. Every word the CPU takes from RAM or ROM is compared with a
// reference, which the CPU's own writes and the chipset's DMA writes update.
module tb_top
(
	input             clk_50,
	input             reset,

	// Main's side of hps_io
	input             hps_fpga,
	input             hps_uio,
	input             hps_strobe,
	input      [15:0] hps_din,
	output     [15:0] hps_dout,

	// the CPU's writes on the chip bus, one pulse each
	output reg        mon_wr = 1'b0,
	output reg [23:1] mon_addr,
	output reg [15:0] mon_data,

	output      [2:0] dbg_ide_req,
	output            video_clk, video_ce, video_de, video_vs,
	output      [7:0] video_r, video_g, video_b,
	output reg [31:0] chk_err, chk_rd, chk_wr, chk_if, chk_chip
);
initial begin chk_err=0; chk_rd=0; chk_wr=0; chk_if=0; chk_chip=0; end

// ---------------------------------------------------------------- what the CPU takes, at the clk_28 edge where it takes it
reg [15:0] ref_ [0:(1<<23)-1] /*verilator public_flat_rw*/;
wire        take = emu.cpu_wrapper.clkena_p_throttled;
wire  [1:0] st   = emu.cpu_wrapper.cpustate_p;          // 0 fetch, 1 no access, 2 read, 3 write
wire [31:0] a    = emu.cpu_wrapper.cpu_addr_m;
wire        la   = emu.cpu_wrapper.long_ack;
wire  [2:0] fcfg = emu.memcfg[6:4];
wire  [3:0] mb   = fcfg[2] ? 4'd8 : fcfg[1:0]==3 ? 4'd8 : fcfg[1:0]==2 ? 4'd4 : fcfg[1:0]==1 ? 4'd2 : 4'd0;
wire        chip = a[23:21]==0;
wire        slow = (a[23:19]>=5'b11000 && a[23:19] < 5'b11000 + emu.minimig.memory_config[3:2]);
wire        rom  = a[23:19]==5'b11111 || a[23:19]==5'b11100;
wire        fast = emu.z2ram_ena && a[23:20]>=2 && a[23:20] < 4'd2 + mb;
wire        area = a[31:24]==0 && (chip | slow | rom | fast);
reg  [31:0] lastf[0:15];
integer     shown=0;
task bad(input [8*14:1] what, input [31:0] ad, input [15:0] got, input [15:0] want);
	chk_err <= chk_err + 1;
	if (shown < 12) begin
		shown = shown + 1;
		$display("  MISMATCH %0s a=%h got %h want %h  cacr=%h fetches %0d reads %0d writes %0d  last pc %h %h %h %h", what, ad, got, want, emu.cpu_wrapper.cacr_x, chk_if, chk_rd, chk_wr, lastf[0], lastf[1], lastf[2], lastf[3]);
	end
endtask
always @(posedge emu.clk_sys) if (emu.cpu_rst && |emu.cpucfg[1:0] && take && st != 1 && !emu.cpu_wrapper.skip_rd) begin
	if (st == 0) begin for (int i=15;i>0;i--) lastf[i] <= lastf[i-1]; lastf[0] <= a; end
	if (area) begin
		if (st == 3) begin
			chk_wr <= chk_wr + 1;
			if (!rom) begin
				if (la) begin ref_[a[23:1]] <= emu.cpu_wrapper.cpu_dout_p; ref_[a[23:1]+1] <= emu.cpu_wrapper.cpu_dout_lo_p; end
				else begin
					if (!emu.cpu_wrapper.uds_p) ref_[a[23:1]][15:8] <= emu.cpu_wrapper.cpu_dout_p[15:8];
					if (!emu.cpu_wrapper.lds_p) ref_[a[23:1]][7:0]  <= emu.cpu_wrapper.cpu_dout_p[7:0];
				end
			end
		end
		else if (!(emu.minimig.ovl && chip)) begin
			if (st == 0) chk_if <= chk_if + 1; else chk_rd <= chk_rd + 1;
			if (chip) chk_chip <= chk_chip + 1;
			if (la) begin
				if (emu.cpu_wrapper.ramdout_hi !== ref_[a[23:1]]) bad("long hi", a, emu.cpu_wrapper.ramdout_hi, ref_[a[23:1]]);
				if (emu.cpu_wrapper.cpu_din !== ref_[a[23:1]+1]) bad("long lo", a+2, emu.cpu_wrapper.cpu_din, ref_[a[23:1]+1]);
			end
			else if (emu.cpu_wrapper.cpu_din !== ref_[a[23:1]]) bad(st==0 ? "fetch" : "read", a, emu.cpu_wrapper.cpu_din, ref_[a[23:1]]);
		end
	end
end

`ifdef REALPS
// ---------------------------------------------------------------- the PSRAM bridge: what Agnus and the CPU ask for, and what they take
integer n_pred /*verilator public_flat_rd*/=0, n_dr /*verilator public_flat_rd*/=0, n_dr48 /*verilator public_flat_rd*/=0, n_dbad /*verilator public_flat_rd*/=0;
integer n_cw /*verilator public_flat_rd*/=0, n_cr /*verilator public_flat_rd*/=0, n_cbad /*verilator public_flat_rd*/=0;
// clk_ram edges between the last change of the bridge's outputs and their use, the smallest seen
integer h_cpu /*verilator public_flat_rd*/=1000, h_cpu2 /*verilator public_flat_rd*/=1000, h_dma /*verilator public_flat_rd*/=1000, h_48 /*verilator public_flat_rd*/=1000;
reg [15:0] refm [0:(1<<22)-1] /*verilator public_flat_rw*/;     // Chip and Slow RAM as the bus sees it, CPU writes included when they happen
wire kc = emu.cck;
reg  kc_q=0, kdw=0, k48=0, klr=0;
reg  [2:0] kn=0;
wire [2:0] knn = (kc & ~kc_q) ? 3'd1 : kn + 3'd1;               // number of this clk_28 edge in the colour clock
wire [22:1] kra = emu.ram_address[22:1];
reg  [22:1] k48a=0, klra=0;
reg  [1:0] kf=0;
wire kmem = emu.ram_is_psram, kcpu = emu.minimig.CPU1.enable & ~emu.minimig.dbr;
wire [15:0] kq = emu.chipram_q, kq2 = emu.chip_rd2;
wire [47:0] kq48 = emu.chip48;
function [15:0] rm4(input [22:1] x, input [1:0] k); rm4 = refm[{x[22:3], x[2:1]+k}]; endfunction
integer ck=0, tq=0, tq2=0, t48=0;
reg [15:0] kqq=0, kq2q=0;
reg [47:0] k48q=0;
always @(posedge emu.clk_ram) begin
	ck<=ck+1;
	kqq<=kq;    if (kqq!==kq) tq<=ck;
	kq2q<=kq2;  if (kq2q!==kq2) tq2<=ck;
	k48q<=kq48; if (k48q!==kq48) t48<=ck;
end
task dbad(input [8*10:1] what, input [22:1] ad, input [47:0] got, input [47:0] want);
	n_dbad <= n_dbad + 1;
	if (n_dbad < 12) $display("  BUS MISMATCH %0s a=%h got %h want %h  v%0d h%h", what, {ad,1'b0}, got, want, emu.minimig.AGNUS1.vpos, emu.minimig.AGNUS1.hpos);
endtask
wire k_dskaud = emu.minimig.AGNUS1.dma_dsk|emu.minimig.AGNUS1.dma_ref|emu.minimig.AGNUS1.dma_aud;
always @(posedge emu.clk_sys) if (emu.cpu_rst) begin
	kc_q <= kc; kn <= knn;
	if (knn == 3'd5) begin                                       // what the bridge samples for Agnus
		kdw <= emu.pk_dma & emu.pk_dma_we & emu.pk_dma_dsk;
		if (emu.pk_dma) n_pred <= n_pred + 1;
		if (emu.pk_dma & emu.pk_dma_we & ~emu.pk_dma_dsk) begin
			refm[emu.pk_dma_addr] <= emu.pk_dma_data;
			if (!emu.pk_dma_addr[22]) ref_[{1'b0,emu.pk_dma_addr}] <= emu.pk_dma_data;
		end
	end
	if (knn == 3'd1 && emu.slot_dma_we && kdw) begin refm[kra] <= emu.ram_data; if (!kra[22]) ref_[{1'b0,kra}] <= emu.ram_data; end
	// Agnus takes word 0 at the end of its slot, the other words of a wide fetch in the middle of the next half
	if (kc && emu.clk7_en && emu.minimig.dbr && ~emu._ram_oe && emu.minimig.reg_address != 8'hFF && kmem) begin
		n_dr <= n_dr + 1;
		if (kq !== refm[kra]) dbad("dma read", kra, kq, refm[kra]);
		if (ck-tq+1 < h_dma) h_dma <= ck-tq+1;
		k48 <= (emu.minimig.AGNUS1.dma_bpl | emu.minimig.AGNUS1.dma_spr) & ~k_dskaud;
		kf <= emu.minimig.AGNUS1.dma_bpl ? emu.minimig.AGNUS1.bpd1.fmode[1:0] : emu.minimig.AGNUS1.spr1.fmode[3:2];
		k48a <= kra;
	end
	if (!kc && emu.c1 && emu.c3) begin
		k48 <= 0;
		if (k48 && kf != 0) begin
			n_dr48 <= n_dr48 + 1;
			if (ck-t48+1 < h_48) h_48 <= ck-t48+1;
			if (kf == 3 ? kq48 !== {rm4(k48a,2'd1),rm4(k48a,2'd2),rm4(k48a,2'd3)} : kq48[47:32] !== rm4(k48a,2'd1))
				dbad("dma wide", k48a, kq48, {rm4(k48a,2'd1),rm4(k48a,2'd2),rm4(k48a,2'd3)});
		end
	end
	// the CPU's slot
	if (!kc && !emu.c1 && emu.c3 && kcpu && ~emu._ram_oe && kmem) begin
		n_cr <= n_cr + 1; klr <= emu.ram_long; klra <= kra;
		if (kq !== refm[kra]) begin n_cbad <= n_cbad + 1; dbad("cpu read", kra, kq, refm[kra]); end
		if (ck-tq+1 < h_cpu) h_cpu <= ck-tq+1;
	end
	if (!kc && knn == 3'd0) begin
		if (klr) begin
			klr <= 0;
			if (kq2 !== rm4(klra,2'd1)) begin n_cbad <= n_cbad + 1; dbad("cpu word 2", klra, kq2, rm4(klra,2'd1)); end
			if (ck-tq2+1 < h_cpu2) h_cpu2 <= ck-tq2+1;
		end
		if (kcpu && ~emu._ram_we && kmem) begin
			n_cw <= n_cw + 1;
			if (~emu._ram_bhe | emu.ram_long) refm[kra][15:8] <= emu.ram_data[15:8];
			if (~emu._ram_ble | emu.ram_long) refm[kra][7:0]  <= emu.ram_data[7:0];
			if (emu.ram_long) refm[{kra[22:2],1'b1}] <= emu.chip_din2;
		end
	end
end
`endif

// ---------------------------------------------------------------- activity: blits, copper slots, cache clears, lookups during a clear
integer n_blt /*verilator public_flat_rd*/=0, n_cop /*verilator public_flat_rd*/=0, n_clr /*verilator public_flat_rd*/=0, n_inclr /*verilator public_flat_rd*/=0;
reg bb_q=0, clr_q=0;
always @(posedge emu.clk_sys) if (emu.cpu_rst && emu.clk7_en && emu.cck) begin
	bb_q <= emu.minimig.AGNUS1.blit_busy;
	if (emu.minimig.AGNUS1.blit_busy && !bb_q) n_blt <= n_blt + 1;
	if (emu.minimig.AGNUS1.ack_cop) n_cop <= n_cop + 1;
end
always @(posedge emu.clk_114) if (emu.cpu_rst) begin
	clr_q <= emu.ram2.cpu_cache.cc_clr;
	if (emu.ram2.cpu_cache.cc_clr && !clr_q) n_clr <= n_clr + 1;
	if ((emu.ram2.cpu_cache.cc_clr | !emu.ram2.cpu_cache.cache_init_done) && emu.ram2.cpu_cache.cpu_sm_state == 4) n_inclr <= n_inclr + 1;
end

assign dbg_ide_req = emu.ide_fast ? emu.ide_f_req[2:0] : emu.ide_c_req[2:0];

wire [45:0] HPS_BUS;                                            // hps_io and hps_ext take the words straight from the ports, see build.sh
assign HPS_BUS[45:38] = 8'd0;
assign HPS_BUS[35:33] = {hps_fpga, hps_uio, hps_strobe};
assign HPS_BUS[31:16] = hps_din;
assign hps_dout = emu.hps_ext.sim_dout;

wire        dd_clk, dd_busy, dd_rd, dd_we, dd_dout_ready;
wire  [7:0] dd_burstcnt, dd_be;
wire [28:0] dd_addr;
wire [63:0] dd_dout, dd_din;
wire  [1:0] ps_ce /*verilator public_flat_rd*/;
wire  [3:0] ps_o0 /*verilator public_flat_rd*/, ps_o1 /*verilator public_flat_rd*/, ps_e0 /*verilator public_flat_rd*/, ps_e1 /*verilator public_flat_rd*/;
reg   [3:0] ps_i0 /*verilator public_flat_rw*/ = 4'd0, ps_i1 /*verilator public_flat_rw*/ = 4'd0;
emu emu
(
	.CLK_50M(clk_50), .RESET(reset), .HPS_BUS(HPS_BUS),
	.CLK_VIDEO(video_clk), .CE_PIXEL(video_ce), .VIDEO_ARX(), .VIDEO_ARY(),
	.VGA_R(video_r), .VGA_G(video_g), .VGA_B(video_b), .VGA_HS(), .VGA_VS(video_vs), .VGA_DE(video_de), .VGA_F1(), .VGA_SL(), .VGA_SCALER(), .VGA_DISABLE(),
	.HDMI_WIDTH(12'd1920), .HDMI_HEIGHT(12'd1080), .HDMI_FREEZE(), .HDMI_BLACKOUT(), .HDMI_BOB_DEINT(),
	.FB_EN(), .FB_FORMAT(), .FB_WIDTH(), .FB_HEIGHT(), .FB_BASE(), .FB_STRIDE(), .FB_VBL(1'b0), .FB_LL(1'b0), .FB_FORCE_BLANK(),
	.FB_PAL_CLK(), .FB_PAL_ADDR(), .FB_PAL_DOUT(), .FB_PAL_DIN(24'd0), .FB_PAL_WR(),
	.LED_USER(), .LED_POWER(), .LED_DISK(), .BUTTONS(),
	.CLK_AUDIO(1'b0), .AUDIO_L(), .AUDIO_R(), .AUDIO_S(), .AUDIO_MIX(), .ADC_BUS(),
	.SD_SCK(), .SD_MOSI(), .SD_MISO(1'b1), .SD_CS(), .SD_CD(1'b1),
	.DDRAM_CLK(dd_clk), .DDRAM_BUSY(dd_busy), .DDRAM_BURSTCNT(dd_burstcnt), .DDRAM_ADDR(dd_addr), .DDRAM_DOUT(dd_dout), .DDRAM_DOUT_READY(dd_dout_ready),
	.DDRAM_RD(dd_rd), .DDRAM_DIN(dd_din), .DDRAM_BE(dd_be), .DDRAM_WE(dd_we),
	.UART_CTS(1'b0), .UART_RTS(), .UART_RXD(1'b1), .UART_TXD(), .UART_DTR(), .UART_DSR(1'b0), .USER_IN(7'h7F), .USER_OUT(),
	.CLK_100M(1'b0), .PSRAM_SCLK(), .PSRAM_CE_N(ps_ce[0]), .PSRAM_SIO_OUT(ps_o0), .PSRAM_SIO_OE(ps_e0), .PSRAM_SIO_IN(ps_i0),
	.PSRAM2_SCLK(), .PSRAM2_CE_N(ps_ce[1]), .PSRAM2_SIO_OUT(ps_o1), .PSRAM2_SIO_OE(ps_e1), .PSRAM2_SIO_IN(ps_i1),
	.OSD_STATUS(1'b0)
);

ddr3_sys ddr3(.clk(dd_clk), .busy(dd_busy), .burstcnt(dd_burstcnt), .addr(dd_addr), .dout(dd_dout), .dout_ready(dd_dout_ready),
	.rd(dd_rd), .din(dd_din), .be(dd_be), .we(dd_we));

// a write cycle on the chip bus, reported when AS goes away
reg as_d = 1'b1, wcyc = 1'b0;
always @(posedge emu.clk_sys) begin
	mon_wr <= 1'b0;
	as_d   <= emu.chip_as;
	if (!emu.chip_as && !emu.chip_rw && (!emu.chip_uds || !emu.chip_lds)) begin
		wcyc     <= 1'b1;
		mon_addr <= emu.chip_addr;
		mon_data <= emu.chip_din;
	end
	if (emu.chip_as && !as_d && wcyc) begin mon_wr <= 1'b1; wcyc <= 1'b0; end
end
endmodule
