`timescale 1ns/1ps

// The three DDR3 arbiters and the two register stages (ddr_pipe) as Minimig.sv wires them on the
// Chameleon96 (run.sh cuts that wiring out of Minimig.sv into chain.vh), in front of the real
// ddram_ctrl and a DDR3 model that stalls at random, with CPU traffic beside them. Models of the four
// other masters behave as the real ones: one read outstanding, a command held until it is accepted.
// Checked:
//   - every read returns what its own region holds, and no master gets data it did not ask for;
//   - every write reaches DDR3 with its byte enables;
//   - the blitter's barrier reaches ddram_ctrl only after the blitter's earlier writes did;
//   - nothing hangs.
// Known, and older than the register stages (it also happens without them): a CPU access while the
// barrier clears the cache can write back a tag read before the clear, and the CPU later reads stale
// data (cpu_cache_new). The CPU model therefore waits out the clear; +cpuclear lets it run into it.

module tb_ddr_chain;

localparam int N_MB = 1500, N_DS = 1500, N_BL = 3000, N_RM = 2000, N_CPU = 1500;

reg clk_114 = 1'b0;
always #4.4 clk_114 = ~clk_114;

reg reset_d = 1'b1;

// ---------------------------------------------------------------- DDR3
wire        ddram_clk, ddram_dout_ready, model_busy;
wire  [7:0] ddram_burstcount, ddram_be;
wire [28:0] ddram_addr;
wire [63:0] ddram_dout, ddram_din;
wire        ddram_rd, ddram_we;
reg         stall = 1'b0;

always @(posedge clk_114) stall <= $urandom_range(0, 3) == 0;

ddr3_model #(.LAT(5)) ddr
(
	.clk(ddram_clk), .busy(model_busy), .burstcnt(ddram_burstcount), .addr(ddram_addr),
	.dout(ddram_dout), .dout_ready(ddram_dout_ready), .rd(ddram_rd & ~stall),
	.din(ddram_din), .be(ddram_be), .we(ddram_we & ~stall)
);

// ---------------------------------------------------------------- the wiring of Minimig.sv
// declared outside the part that run.sh cuts out
wire [28:0] romm_address;
wire  [7:0] romm_burstcount, romm_byteenable;
wire        romm_read, romm_write, romm_waitrequest, romm_readdatavalid;
wire [63:0] romm_writedata, romm_readdata;
wire        rtg_blt_barrier_req, rtg_blt_barrier_ack, blt_barrier_req_q;

`include "chain.vh"

// ---------------------------------------------------------------- the memory controller, CPU side
reg         reset_n = 1'b0, cache_rst = 1'b0;
reg  [28:1] cpu_addr = 0;
reg         cpu_cs = 1'b0;
reg   [1:0] cpu_state = 2'd0;
reg  [15:0] cpu_wr = 16'd0;
wire [15:0] cpu_rd, cpu_rd_hi, dma_rd;
wire        ramready, ramready_l, dma_ack;

ddram_ctrl ram2
(
	.sysclk(clk_114), .reset_n(reset_n), .cache_rst(cache_rst), .cache_inhibit(1'b0),
	.cpu_cache_ctrl(4'b0001), .dcache_sw_en(1'b1),
	.DDRAM_CLK(ddram_clk), .DDRAM_BUSY(model_busy | stall), .DDRAM_BURSTCNT(ddram_burstcount),
	.DDRAM_ADDR(ddram_addr), .DDRAM_DOUT(ddram_dout), .DDRAM_DOUT_READY(ddram_dout_ready),
	.DDRAM_RD(ddram_rd), .DDRAM_DIN(ddram_din), .DDRAM_BE(ddram_be), .DDRAM_WE(ddram_we),
	.mem2_address(mem2_address), .mem2_burstcount(mem2_burstcount), .mem2_read(mem2_read),
	.mem2_readdata(mem2_readdata), .mem2_readdatavalid(mem2_readdatavalid),
	.mem2_writedata(mem2_writedata), .mem2_byteenable(mem2_byteenable), .mem2_write(mem2_write),
	.mem2_waitrequest(mem2_waitrequest),
	.blt_barrier_req(blt_barrier_req_q), .blt_barrier_ack(rtg_blt_barrier_ack),
	.cpuAddr(cpu_addr), .cpuCS(cpu_cs), .cpustate(cpu_state), .cpuL(1'b0), .cpuU(1'b0),
	.cpuWR(cpu_wr), .cpuRD(cpu_rd), .ramshared(1'b0), .cpuLong(1'b0), .ramready(ramready),
	.cpuLong1(1'b0), .cpuWR_lo(16'd0), .cpuRD_hi(cpu_rd_hi), .ramready_l(ramready_l),
	.dmaAddr(28'd0), .dmaCS(1'b0), .dmaWE(1'b0), .dmaL(1'b0), .dmaU(1'b0), .dmaWR(16'd0),
	.dmaRD(dma_rd), .dmaACK(dma_ack)
);

// ---------------------------------------------------------------- expected memory contents
logic [63:0] shadow [int unsigned];

function automatic logic [63:0] expected(input [28:0] a);
	expected = shadow.exists(32'(a)) ? shadow[32'(a)] : 64'd0;
endfunction

function automatic void put(input [28:0] a, input [63:0] d, input [7:0] be);
	logic [63:0] v;
	v = expected(a);
	for (int i = 0; i < 8; i++) if (be[i]) v[i*8 +: 8] = d[i*8 +: 8];
	shadow[32'(a)] = v;
endfunction

function automatic void verify(input [28:0] base, input int words, input string what);
	for (int i = 0; i < words; i++) begin
		logic [28:0] a;
		logic [63:0] got;
		a = base + 29'(i);
		got = ddr.mem[longint'(a)];                    // 0 where nothing was written
		if (got != expected(a)) $fatal(1, "%s: word %h holds %h, expected %h", what, a, got, expected(a));
	end
endfunction

function automatic int rnd(input int n);
	rnd = int'($urandom_range(0, n - 1));
endfunction

// ---------------------------------------------------------------- A2065 mailbox: single beats
localparam [28:0] MB = 29'h033E0000;
localparam int    MB_WORDS = 64;
reg         mb_rd = 0, mb_wr = 0, mb_wait = 0;
reg  [28:0] mb_a = MB;
reg  [63:0] mb_d = 0;
reg   [7:0] mb_be = 8'hFF;
int         mb_done = 0;

assign a2065_mem_address    = mb_a;
assign a2065_mem_burstcount = 8'd1;
assign a2065_mem_read       = mb_rd;
assign a2065_mem_write      = mb_wr;
assign a2065_mem_writedata  = mb_d;
assign a2065_mem_byteenable = mb_be;

always @(posedge clk_114) if (!reset_d) begin
	if (a2065_mem_readdatavalid) begin
		if (!mb_wait) $fatal(1, "mailbox: data it did not ask for");
		if (a2065_mem_readdata != expected(mb_a))
			$fatal(1, "mailbox: read %h got %h, expected %h", mb_a, a2065_mem_readdata, expected(mb_a));
		mb_wait <= 0;
		mb_done++;
	end
	if (mb_rd || mb_wr) begin
		if (!a2065_mem_waitrequest) begin
			if (mb_wr) begin put(mb_a, mb_d, mb_be); mb_done++; end
			else mb_wait <= 1;
			mb_rd <= 0;
			mb_wr <= 0;
		end
	end
	else if (!mb_wait && mb_done < N_MB && rnd(4) == 0) begin
		mb_a  <= MB + 29'(rnd(MB_WORDS));
		mb_d  <= {$urandom, $urandom};
		mb_be <= rnd(2) == 0 ? 8'hFF : 8'($urandom);
		if (rnd(2) == 0) mb_wr <= 1; else mb_rd <= 1;
	end
end

// ---------------------------------------------------------------- drive sounds: single-beat reads
localparam [28:0] DS = 29'h03300000;              // drive_sounds #(10'h066)
localparam int    DS_WORDS = 256;
reg         ds_rd = 0, ds_wait = 0;
reg  [28:0] ds_a = DS;
int         ds_done = 0;

assign dsnd_addr = ds_a;
assign dsnd_rd   = ds_rd;

always @(posedge clk_114) if (!reset_d) begin
	if (dsnd_ready) begin
		if (!ds_wait) $fatal(1, "drive sounds: data they did not ask for");
		if (io_mem_readdata != expected(ds_a))            // what Minimig.sv feeds them
			$fatal(1, "drive sounds: read %h got %h, expected %h", ds_a, io_mem_readdata, expected(ds_a));
		ds_wait <= 0;
		ds_done++;
	end
	if (ds_rd) begin
		if (!dsnd_busy) begin ds_rd <= 0; ds_wait <= 1; end
	end
	else if (!ds_wait && ds_done < N_DS && rnd(4) == 0) begin
		ds_a  <= DS + 29'(rnd(DS_WORDS));
		ds_rd <= 1;
	end
end

// ---------------------------------------------------------------- RTG blitter: writes, read bursts, barriers
localparam [28:0] BL = 29'h03200000;
localparam int    BL_WORDS = 512;
reg         bl_rd = 0, bl_wr = 0, bl_wait = 0, bl_bar = 0;
reg  [28:0] bl_a = BL, bl_ra = BL;
reg   [7:0] bl_n = 8'd1, bl_be = 8'hFF;
reg  [63:0] bl_d = 0;
int         bl_left = 0, bl_done = 0, barriers = 0;
int         bl_beats = 0, mc_beats = 0;             // write beats: left the blitter / reached ddram_ctrl
reg         bar_d = 0;

assign rtg_mem_address     = bl_a;
assign rtg_mem_burstcount  = bl_n;
assign rtg_mem_read        = bl_rd;
assign rtg_mem_write       = bl_wr;
assign rtg_mem_writedata   = bl_d;
assign rtg_mem_byteenable  = bl_be;
assign rtg_blt_barrier_req = bl_bar;

always @(posedge clk_114) if (!reset_d) begin
	// the barrier as ddram_ctrl sees it: all earlier writes must be in already
	bar_d <= blt_barrier_req_q;
	if (blt_barrier_req_q && !bar_d) bar_t = $time;
	if (blt_barrier_req_q && !bar_d && mc_beats != bl_beats)
		$fatal(1, "barrier before the blitter's writes: %0d of %0d beats in", mc_beats, bl_beats);
	if (mem2_write && !mem2_waitrequest && mem2_address[28:16] == BL[28:16]) mc_beats <= mc_beats + 1;

	if (rtg_mem_readdatavalid) begin
		if (!bl_wait) $fatal(1, "blitter: data it did not ask for");
		if (rtg_mem_readdata != expected(bl_ra))
			$fatal(1, "blitter: read %h got %h, expected %h", bl_ra, rtg_mem_readdata, expected(bl_ra));
		bl_ra <= bl_ra + 1'd1;
		bl_left <= bl_left - 1;
		if (bl_left == 1) begin bl_wait <= 0; bl_done++; end
	end

	if (bl_rd) begin
		if (!rtg_mem_waitrequest) begin bl_rd <= 0; bl_wait <= 1; end
	end
	else if (bl_wr) begin
		if (!rtg_mem_waitrequest) begin
			put(bl_a + 29'(32'(bl_n) - bl_left), bl_d, bl_be);
			bl_beats <= bl_beats + 1;
			if (bl_left == 1) begin
				bl_wr <= 0;
				bl_done++;
				if (rnd(8) == 0) bl_bar <= 1;                 // end of a blit: barrier at once
			end
			else begin
				bl_left <= bl_left - 1;
				bl_d    <= {$urandom, $urandom};
				bl_be   <= 8'($urandom);
			end
		end
	end
	else if (bl_bar) begin
		// The acknowledge may belong to an earlier barrier (the controller starts a second one when the
		// request is still up in the acknowledge clock), so the contents are checked at the end only.
		if (rtg_blt_barrier_ack) begin bl_bar <= 0; barriers++; end
	end
	else if (!bl_wait && bl_done < N_BL && rnd(3) == 0) begin
		automatic int kind = rnd(8);
		automatic int n = 1;
		if (kind == 0) n = 2 + rnd(3);                    // write burst (allowed by the port, unused today)
		if (kind >= 6) n = rnd(4) == 0 ? 64 : 1 + rnd(16);
		bl_a    <= BL + 29'(rnd(BL_WORDS - 64));
		bl_n    <= 8'(n);
		bl_left <= n;
		bl_d    <= {$urandom, $urandom};
		bl_be   <= rnd(2) == 0 ? 8'hFF : 8'($urandom);
		if (kind >= 6) bl_rd <= 1; else bl_wr <= 1;
	end
	// the first read beat's address
	if (bl_rd && !rtg_mem_waitrequest) bl_ra <= bl_a;
end

// ---------------------------------------------------------------- Kickstart cache: 1 or 2 beats
localparam [28:0] RM = 29'h03100000;
localparam int    RM_WORDS = 128;
reg         rm_rd = 0, rm_wr = 0, rm_wait = 0;
reg  [28:0] rm_a = RM, rm_ra = RM;
reg   [7:0] rm_n = 8'd1, rm_be = 8'hFF;
reg  [63:0] rm_d = 0;
int         rm_left = 0, rm_done = 0;

assign romm_address    = rm_a;
assign romm_burstcount = rm_n;
assign romm_read       = rm_rd;
assign romm_write      = rm_wr;
assign romm_writedata  = rm_d;
assign romm_byteenable = rm_be;

always @(posedge clk_114) if (!reset_d) begin
	if (romm_readdatavalid) begin
		if (!rm_wait) $fatal(1, "rom: data it did not ask for");
		if (romm_readdata != expected(rm_ra))
			$fatal(1, "rom: read %h got %h, expected %h", rm_ra, romm_readdata, expected(rm_ra));
		rm_ra <= rm_ra + 1'd1;
		rm_left <= rm_left - 1;
		if (rm_left == 1) begin rm_wait <= 0; rm_done++; end
	end
	if (rm_rd) begin
		if (!romm_waitrequest) begin rm_rd <= 0; rm_wait <= 1; rm_ra <= rm_a; end
	end
	else if (rm_wr) begin
		if (!romm_waitrequest) begin put(rm_a, rm_d, rm_be); rm_wr <= 0; rm_done++; end
	end
	else if (!rm_wait && rm_done < N_RM && rnd(6) == 0) begin
		automatic bit w = rnd(8) == 0;
		automatic int n = w ? 1 : 1 + rnd(2);
		rm_a    <= RM + 29'(rnd(RM_WORDS - 2));
		rm_n    <= 8'(n);
		rm_left <= n;
		rm_d    <= {$urandom, $urandom};
		rm_be   <= 8'($urandom);
		if (w) rm_wr <= 1; else rm_rd <= 1;
	end
end

// ---------------------------------------------------------------- CPU (fast RAM, ddram_ctrl's own port)
// Zorro III: DDR3 byte $10000000 up (ddram_ctrl), away from the four regions above. ($03800000, which
// rtl/sim/rtg_ddr uses, is the RTG memory on the Chameleon96.)
localparam [28:1] CPU_BASE = 28'h04000000;
logic [15:0] cpu_shadow [int];
int          cpu_done = 0;
time         cpu_wt [int];
time         bar_t = 0;
bit          cpuclear;
initial      cpuclear = $test$plusargs("cpuclear") != 0;

task automatic cpu_access(input [28:1] a, input bit write, input [15:0] value, output [15:0] got);
	@(negedge clk_114);
	cpu_addr = a;
	cpu_wr = value;
	cpu_cs = 1'b1;
	cpu_state = write ? 2'd3 : 2'd2;
	while (!ramready) @(negedge clk_114);
	got = cpu_rd;
	@(negedge clk_114);
	cpu_cs = 1'b0;
	cpu_state = 2'd0;
endtask

// No CPU access while the blitter's barrier clears the cache: that can leave stale lines (see above).
task automatic cpu_hold_off;
	while (!cpuclear && (bl_bar || ram2.barrier_state != 0 || !ram2.cache_init_done)) @(negedge clk_114);
endtask

initial begin : cpu_traffic
	logic [15:0] got;
	while (reset_d) @(negedge clk_114);
	// Downwards to the first 8 bytes of Zorro III: line 1, then line 0. The DDR3 address map jumps
	// there, so the controller must not fetch line 0 as the second word of a burst from the line below.
	for (int i = 0; i < 8; i++) begin
		automatic logic [15:0] v = 16'($urandom) | 16'h0001;    // not what empty DDR3 reads as
		cpu_hold_off();
		cpu_access(CPU_BASE + 28'(i), 1'b1, v, got);
		cpu_shadow[i] = v;
		cpu_wt[i] = $time;
	end
	for (int i = 4; i >= 0; i -= 4) begin
		cpu_hold_off();
		cpu_access(CPU_BASE + 28'(i), 1'b0, 16'd0, got);
		if (got != cpu_shadow[i])
			$fatal(1, "cpu: downward read of the start of Zorro III: word %0d got %h, expected %h", i, got, cpu_shadow[i]);
	end
	while (cpu_done < N_CPU) begin
		automatic int i = rnd(256);
		cpu_hold_off();
		if (!cpu_shadow.exists(i) || rnd(2) == 0) begin
			automatic logic [15:0] v = 16'($urandom);
			cpu_access(CPU_BASE + 28'(i), 1'b1, v, got);
			cpu_shadow[i] = v;
			cpu_wt[i] = $time;
		end
		else begin
			cpu_access(CPU_BASE + 28'(i), 1'b0, 16'd0, got);
			if (got != cpu_shadow[i])
				$fatal(1, "cpu: read %h got %h, expected %h; DDR3 %h; barrier state %0d, clear %b, init done %b; written %0t, barrier %0t",
				       i, got, cpu_shadow[i], ddr.mem[longint'(29'h02000000 + 29'(i >> 2))], ram2.barrier_state,
				       ram2.blt_cache_clr, ram2.cache_init_done, cpu_wt[i], bar_t);
		end
		cpu_done++;
		repeat (rnd(12)) @(negedge clk_114);
	end
end

// ---------------------------------------------------------------- run
initial begin
	for (int i = 0; i < DS_WORDS; i++) begin
		automatic logic [63:0] v = {$urandom, $urandom};
		ddr.mem[longint'(DS + 29'(i))] = v;
		shadow[32'(DS + 29'(i))] = v;
	end
	repeat (8) @(negedge clk_114);
	reset_n = 1'b1;
	cache_rst = 1'b1;
	repeat (600) @(negedge clk_114);
	reset_d = 1'b0;

	while (mb_done < N_MB || ds_done < N_DS || bl_done < N_BL || rm_done < N_RM || cpu_done < N_CPU ||
	       bl_bar || bl_wait)
		@(negedge clk_114);
	repeat (2000) @(negedge clk_114);
	verify(MB, MB_WORDS, "mailbox");
	verify(BL, BL_WORDS, "blitter");
	verify(RM, RM_WORDS, "rom");
	if (barriers < 50) $fatal(1, "only %0d barriers", barriers);
	$display("DDR chain: PASS  mailbox %0d, drive sounds %0d, blitter %0d, rom %0d, cpu %0d operations, %0d barriers, %0t",
	         mb_done, ds_done, bl_done, rm_done, cpu_done, barriers, $time);
	$finish;
end

initial begin
	#20000000;
	$fatal(1, "timeout: mailbox %0d, drive sounds %0d, blitter %0d, rom %0d, cpu %0d, barriers %0d",
	       mb_done, ds_done, bl_done, rm_done, cpu_done, barriers);
end

endmodule
