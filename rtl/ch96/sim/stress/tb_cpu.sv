// CPU and Fast RAM stress bench. The real TG68K, cpu_wrapper, memory_router, DDR3 controller and caches
// run a program of prog68k.py. Every word the CPU takes from RAM is compared with a reference memory,
// which is updated when the CPU's write is accepted. The DDR3 port has random latency, waitrequest and
// gaps, and accepts reads while others are in flight, as the HPS bridge does.
module tb_cpu
(
	input clk114, input clk28, input first, input rst_n,     // first: the clk114 cycle after a clk28 edge
	input [4:0] cpucfg, input [2:0] fastcfg, input [2:0] cachecfg, input c32en, input mc, input irqs,
	input [7:0] lat_min, input [7:0] lat_rnd, input [7:0] busy_p, input [7:0] gap_p, input [7:0] hog_p,
	output reg [31:0] n_err, output reg [31:0] n_rd, output reg [31:0] n_wr, output reg [31:0] n_if,
	output reg [31:0] n_done, output reg [31:0] n_irq, output reg [31:0] n_ddr_rd, output reg [31:0] n_ddr_wr, output reg [31:0] n_chip
);
initial begin n_err=0; n_rd=0; n_wr=0; n_if=0; n_done=0; n_irq=0; n_ddr_rd=0; n_ddr_wr=0; n_chip=0; end

function automatic [31:0] rnd32(); rnd32 = $urandom; endfunction

// ---------------------------------------------------------------- clocks and the ram_cs logic of Minimig.sv
wire c1, c3, cck, clk7_en, clk7n_en;
wire [9:0] eclk;
amiga_clk amiga_clk(.clk_28(clk28), .clk7_en(clk7_en), .clk7n_en(clk7n_en), .c1(c1), .c3(c3), .cck(cck), .eclk(eclk), .reset_n(1'b1));

wire        ram_sel, ram_uds, ram_lds, ramshared, ram_l1, lw, dcache_sw_en;
wire [28:1] ram_addr;
wire [15:0] ram_din, ram_din_lo, ram_dout2, ram_dout2_hi;
wire  [1:0] cpu_state;
wire  [3:0] cacr;
wire        ram_ready2, ram_ready2_l;
wire        zram_sel  = |ram_addr[28:26];
wire        ram_ready = zram_sel & ram_ready2;

// What the clk_114 domain sees of the signals launched by clk_28. With +mc=1 the first clk_114 cycle after a
// change is random: a register that the constraints allow two cycles for may not rely on that sample.
typedef struct packed { logic sel, uds, lds, shared, l1, lw; logic [28:1] a; logic [15:0] d, dlo; logic [1:0] st; logic [3:0] cc; } x_t;
x_t x_now, x_old, x_see;
reg [79:0] g;
assign x_now = '{ram_sel, ram_uds, ram_lds, ramshared, ram_l1, lw, ram_addr, ram_din, ram_din_lo, cpu_state, cacr};
always @(posedge clk114) begin
	if (!first) x_old <= x_now;
	g <= {rnd32(), rnd32(), rnd32()};
end
always @* begin
	x_see = x_now;
	if (mc && first) begin       // the cache control bits are registers of their own: they only move when CACR is written
		if (x_now[$bits(x_t)-1:4] != x_old[$bits(x_t)-1:4]) x_see[$bits(x_t)-1:4] = g[$bits(x_t)-1:4];
		if (x_now.cc != x_old.cc) x_see.cc = g[3:0];
	end
end

reg cpu_ph1=0, cpu_ph2=0, ram_cs=0, cyc=0, cyc_d=0;
wire cpu_rst = rst_n;
wire cpu_type = cpucfg[1];
reg [3:0] div=0;
reg c1d=0;
always @(posedge clk114) begin
	div <= div + 1'd1; c1d <= c1; if (~c1d & c1) div <= 3;
	if (~cpu_rst) begin cyc <= 0; cpu_ph1 <= 0; cpu_ph2 <= 0; end
	else begin
		cyc <= !div[1:0];
		if (div[1] & ~div[0]) begin cpu_ph1 <= 0; cpu_ph2 <= 0; case (div[3:2]) 0: cpu_ph2 <= 1; 2: cpu_ph1 <= 1; default:; endcase end
	end
	ram_cs <= ~(ram_ready & cyc & cpu_type) & x_see.sel;
	cyc_d <= cyc;
end

// ---------------------------------------------------------------- CPU
wire [23:1] ca;
wire [15:0] cdi, cdi2;
wire        cas, cuds, clds, crw, clong, z2ena, rst_out;
reg  [15:0] cdo, cdo2;
reg         cdtack=1;
reg   [2:0] ipl=7;
cpu_wrapper cpu(
	.reset(cpu_rst), .reset_out(rst_out), .clk(clk28), .ph1(cpu_ph1), .ph2(cpu_ph2), .cpucfg(cpucfg), .ntsc(1'b0), .fastramcfg(fastcfg), .cachecfg(cachecfg), .bootrom(1'b0),
	.chip_addr(ca), .chip_dout(cdo), .chip_din(cdi), .chip_as(cas), .chip_uds(cuds), .chip_lds(clds), .chip_rw(crw), .chip_dtack(cdtack), .chip_ipl(ipl),
	.chip32_en(c32en), .chip_long(clong), .chip_din2(cdi2), .chip_dout2(cdo2),
	.fastchip_dout(16'd0), .fastchip_sel(), .fastchip_lds(), .fastchip_uds(), .fastchip_rnw(), .fastchip_lw(lw), .fastchip_selack(1'b0), .fastchip_ready(1'b0),
	.ramsel(ram_sel), .ramaddr(ram_addr), .ramdin(ram_din), .ramdout(16'd0), .ramdout2(ram_dout2), .ramready(ram_ready), .ramlds(ram_lds), .ramuds(ram_uds), .ramshared(ramshared),
	.cdtv_mode(1'b0), .ar_on(1'b0), .cdtv_din(16'd0), .cdtv_selack(1'b0), .cpustate(cpu_state), .cacr(cacr), .z2ram_ena(z2ena),
	.ramlong1(ram_l1), .ramdin_lo(ram_din_lo), .ramdout_hi(ram_dout2_hi), .ramready_l(zram_sel & ram_ready2_l), .dcache_sw_en(dcache_sw_en)
);

// ---------------------------------------------------------------- DDR3 controller
wire        dbusy, drd, dwe, dvalid;
wire  [7:0] dcnt, dbe;
wire [28:0] dadr;
wire [63:0] dq, ddin;
wire        zs = |x_see.a[28:26];
ddram_ctrl ram2(
	.sysclk(clk114), .reset_n(rst_n), .cache_rst(cpu_rst), .cache_inhibit(1'b0), .cpu_cache_ctrl(x_see.cc), .dcache_sw_en(dcache_sw_en),
`ifdef SETTLE
	.cpu_settling(cyc_d),
`endif
	.DDRAM_CLK(), .DDRAM_BUSY(dbusy), .DDRAM_BURSTCNT(dcnt), .DDRAM_ADDR(dadr), .DDRAM_DOUT(dq), .DDRAM_DOUT_READY(dvalid), .DDRAM_RD(drd), .DDRAM_DIN(ddin), .DDRAM_BE(dbe), .DDRAM_WE(dwe),
	.mem2_address(m2a), .mem2_burstcount(8'd1), .mem2_read(m2r), .mem2_readdata(), .mem2_readdatavalid(m2v), .mem2_writedata(64'd0), .mem2_byteenable(8'hFF), .mem2_write(1'b0), .mem2_waitrequest(m2w),
	.blt_barrier_req(1'b0), .blt_barrier_ack(),
	.cpuWR(x_see.d), .cpuAddr(x_see.a), .cpuU(x_see.uds), .cpuL(x_see.lds), .cpustate(x_see.st), .cpuCS(zs & ram_cs), .cpuRD(ram_dout2), .ramshared(x_see.shared),
	.cpuLong(x_see.lw & ~x_see.a[1]), .ramready(ram_ready2), .cpuLong1(x_see.l1 & zs), .cpuWR_lo(x_see.dlo), .cpuRD_hi(ram_dout2_hi), .ramready_l(ram_ready2_l),
	.dmaAddr(28'd0), .dmaCS(1'b0), .dmaWE(1'b0), .dmaL(1'b0), .dmaU(1'b0), .dmaWR(16'd0), .dmaRD(), .dmaACK()
);

`ifdef SETTLE
// The cache memories may not take an address that is moving: port A is off in the clock where the CPU signals
// change, except for a write whose address comes from a register.
integer n_mov=0, n_ph=0, n_chg=0;
reg started=0;
reg [7:0] st_c=0;
wire mov = rst_n && first && (x_now != x_old);
// The request has to be off while the CPU signals move, or registers that sample them could disagree.
// The end of the cache clear pulse is the one exception: only the edge detector behind it looks at it.
wire mov_req = {x_now[$bits(x_t)-1:4], x_now.cc[2:0]} != {x_old[$bits(x_t)-1:4], x_old.cc[2:0]} || (x_now.cc[3] && !x_old.cc[3]);
integer n_cs=0, n_clre=0;
always @(posedge clk114) if (mov && started && ram_cs) begin
	if (!mov_req) n_clre <= n_clre + 1;
	else begin
		n_cs <= n_cs + 1; n_err <= n_err + 1;
		if (n_cs < 4) $display("request on while the CPU signals move, t=%0t: %h > %h", $time, x_old, x_now);
	end
end
always @(posedge clk114) begin
	if (!started) begin if (rst_n) st_c <= st_c + 1'd1; if (&st_c) started <= 1; end
	if (rst_n && cyc_d != first && started) n_ph <= n_ph + 1;
	if (mov) begin
		n_chg <= n_chg + 1;
		if ((ram2.cpu_cache.itram.enable_a | ram2.cpu_cache.dtram.enable_a) & ~ram2.cpu_cache.inv_sel
		    | ram2.cpu_cache.idram0.enable_a & ~ram2.cpu_cache.cpu_sm_iram0_we
		    | ram2.cpu_cache.idram1.enable_a & ~ram2.cpu_cache.cpu_sm_iram1_we
		    | ram2.cpu_cache.dlines.bank[0].d0.enable_a & ~(ram2.cpu_cache.cpu_sm_dline0_we | ram2.cpu_cache.cpu_sm_dram0_we)
		    | ram2.cpu_cache.dlines.bank[0].d1.enable_a & ~(ram2.cpu_cache.cpu_sm_dline1_we | ram2.cpu_cache.cpu_sm_dram1_we)) begin
			n_mov <= n_mov + 1; n_err <= n_err + 1;
			if (n_mov < 4) $display("cache memory on while its address moves, t=%0t", $time);
		end
	end
end
final if (n_ph != 0) $display("the CPU phase mark was wrong in %0d clocks", n_ph);
`endif

// the second memory port: Kickstart data for the chipset, drive sounds and so on
reg [28:0] m2a=0;
reg        m2r=0, m2o=0;
wire       m2v, m2w;
reg  [7:0] m2t=0;
always @(posedge clk114) begin
	if (m2r && !m2w) begin m2r <= 0; m2o <= 1; end
	if (m2v) m2o <= 0;
	m2t <= m2t + 1'd1;
	if (!m2r && !m2o && &m2t[5:0] && $urandom_range(3)==0) begin m2r <= 1; m2a <= {8'h18, 21'h100000} + ($urandom & 29'hFFFF); end
end

ddr3_rand ddr(.clk(clk114), .busy(dbusy), .cnt(dcnt), .addr(dadr), .q(dq), .valid(dvalid), .rd(drd), .d(ddin), .be(dbe), .we(dwe),
	.lat_min(lat_min), .lat_rnd(lat_rnd), .busy_p(busy_p), .gap_p(gap_p), .hog_p(hog_p));
always @(posedge clk114) if (rst_n && !dbusy) begin n_ddr_rd <= n_ddr_rd + drd; n_ddr_wr <= n_ddr_wr + dwe; end

// ---------------------------------------------------------------- chip bus: RAM, ROM data, interrupts, test port
reg [15:0] bus  [0:(1<<23)-1] /*verilator public_flat_rw*/;    // what the chip bus holds
reg [15:0] ref_ [0:(1<<23)-1] /*verilator public_flat_rw*/;    // what the program must see
reg [5:0] w=0, dly=0;
reg busw=0;
always @(posedge clk28) begin
	if (cas) begin cdtack <= 1; w <= 0; dly <= 6'(4 + (($urandom & 3)==0 ? $urandom_range(20) : 0)); busw <= 0; end
	else begin
		w <= w + 1'd1;
		if (w == dly || &w) begin
			cdtack <= 0;
			if (cdtack) n_chip <= n_chip + 1;
			if (crw) begin cdo <= bus[ca[23:1]]; cdo2 <= bus[{ca[23:2],1'b1}]; end
			else if (!busw) begin
				busw <= 1;
				if (ca[23:21]==0) begin
					if (!cuds) bus[ca[23:1]][15:8] <= cdi[15:8];
					if (!clds) bus[ca[23:1]][7:0]  <= cdi[7:0];
					if (clong) bus[{ca[23:2],1'b1}] <= cdi2;
				end
				if ({ca,1'b0} == 24'hDFF09C) ipl <= 7;
				if ({ca,1'b0} == 24'hDFF180) n_done <= n_done + 1;
				if ({ca,1'b0} == 24'hDFF182) begin $display("SELF-CHECK failed in the program, code %h", cdi); n_err <= n_err + 1; end
			end
		end
	end
	if (irqs && rst_n && ipl == 7 && z2ena && ($urandom & 32'hFFF) == 0) ipl <= ~3'($urandom_range(6,1));
end
always @(posedge clk28) if (rst_n && ipl != 7 && cpu.cpu_ipl == 7) n_irq <= n_irq + 1;

// ---------------------------------------------------------------- the check, at the clk_28 edge where the CPU takes the word
wire        take = cpu.clkena_p_throttled;
wire  [1:0] st = cpu.cpustate_p;          // 0 fetch, 1 no access, 2 read, 3 write
wire [31:0] a = cpu.cpu_addr_m;
wire        la = cpu.long_ack;
wire        ram_area = a[31:24]==0 && (a[23:21]==0 || a[23:19]==5'b11111 || (z2ena && a[23:21]>=1 && a[23:21]<=4));
reg  [31:0] lastf[0:15];
integer     shown=0;
task bad(input [8*14:1] what, input [31:0] ad, input [15:0] got, input [15:0] want);
	n_err <= n_err + 1;
	if (shown < 6) begin
		shown = shown + 1;
		$display("  MISMATCH %0s a=%h got %h want %h  cacr=%h fetches %0d reads %0d writes %0d  last pc %h %h %h %h", what, ad, got, want, cpu.cacr_x, n_if, n_rd, n_wr, lastf[0], lastf[1], lastf[2], lastf[3]);
	end
endtask
always @(posedge clk28) if (rst_n && |cpucfg[1:0] && take && st != 1 && !cpu.skip_rd) begin
	if (st == 0) begin for (int i=15;i>0;i--) lastf[i] <= lastf[i-1]; lastf[0] <= a; end
	if (ram_area) begin
		if (st == 3) begin
			n_wr <= n_wr + 1;
			if (la) begin ref_[a[23:1]] <= cpu.cpu_dout_p; ref_[a[23:1]+1] <= cpu.cpu_dout_lo_p; end
			else begin
				if (!cpu.uds_p) ref_[a[23:1]][15:8] <= cpu.cpu_dout_p[15:8];
				if (!cpu.lds_p) ref_[a[23:1]][7:0]  <= cpu.cpu_dout_p[7:0];
			end
		end
		else begin
			if (st == 0) n_if <= n_if + 1; else n_rd <= n_rd + 1;
			if (la) begin
				if (cpu.ramdout_hi !== ref_[a[23:1]]) bad("long hi", a, cpu.ramdout_hi, ref_[a[23:1]]);
				if (cpu.cpu_din !== ref_[a[23:1]+1]) bad("long lo", a+2, cpu.cpu_din, ref_[a[23:1]+1]);
			end
			else if (cpu.cpu_din !== ref_[a[23:1]]) bad(st==0 ? "fetch" : "read", a, cpu.cpu_din, ref_[a[23:1]]);
		end
	end
end
endmodule

// DDR3 behind the HPS bridge: commands accepted while reads are outstanding, data in order
module ddr3_rand
(
	input clk, output busy, input [7:0] cnt, input [28:0] addr, output reg [63:0] q, output reg valid, input rd, input [63:0] d, input [7:0] be, input we,
	input [7:0] lat_min, input [7:0] lat_rnd, input [7:0] busy_p, input [7:0] gap_p, input [7:0] hog_p
);
reg [63:0] mem [0:(1<<21)-1] /*verilator public_flat_rw*/;   // 16 MB: Fast RAM, then Kickstart
localparam N = 32;
reg [63:0] fq [0:N-1];
reg [31:0] ft [0:N-1];
reg  [5:0] wp=0, rp=0;
reg [31:0] now=0, tlast=0;
reg        b=0;
reg  [7:0] hog=0, wl=0;
reg [28:0] wa=0;
wire [5:0] used = wp - rp;
assign busy = b | (used > N-8);
initial valid = 0;
always @(posedge clk) begin
	logic [31:0] t;
	now <= now + 1;
	valid <= 0; q <= {$urandom, $urandom};                 // junk when not valid
	if (hog != 0) hog <= hog - 1'd1; else if (hog_p != 0 && $urandom_range(4095) < hog_p) hog <= 8'($urandom_range(120, 30));
	b <= (hog != 0) || ($urandom_range(255) < busy_p);
	if (!busy) begin
		if (rd && we) $display("DDR: read and write together");
`ifdef SETTLE
		if ((rd || (we && wl==0)) && addr[28:21] != 8'h18) $display("DDR: address %h outside 18000000-18FFFFFF (rd %b we %b)", {addr,3'b0}, rd, we);
`endif
		if (rd) begin
			t = now + lat_min + ((lat_rnd!=0) ? $urandom_range(lat_rnd) : 0);
			if (t <= tlast) t = tlast + 1;
			for (int i=0;i<cnt;i++) begin
				fq[(wp+6'(i))%N] = mem[addr[20:0]+21'(i)]; ft[(wp+6'(i))%N] = t;
				if ($urandom_range(255) < gap_p) t = t + $urandom_range(6,1);
				t = t + 1;
			end
			tlast <= t - 1; wp <= wp + cnt[5:0];
		end
		if (we) begin
			for (int i=0;i<8;i++) if (be[i]) mem[(wl!=0) ? wa[20:0] : addr[20:0]][8*i+:8] <= d[8*i+:8];
			if (wl!=0) begin wl <= wl - 1'd1; wa <= wa + 1'd1; end
			else if (cnt > 1) begin wl <= cnt - 1'd1; wa <= addr + 1'd1; end
		end
	end
	if (used != 0 && now >= ft[rp[4:0]]) begin q <= fq[rp[4:0]]; valid <= 1; rp <= rp + 1'd1; end
end
endmodule
