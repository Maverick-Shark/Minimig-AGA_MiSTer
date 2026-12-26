// Step 2 V2 testbench: ch96_pll_ctrl + ch96_diag against a model of pll_cfg
// and the PLL. Checks the register writes of PAL/NTSC switching and phase
// steps, the frequency meters, the phase sweep and the video raster, and
// prints the on-screen text as ASCII ("SCREEN" lines).
`timescale 1ps/1ps
`include "rtl/ch96_pll_plan.vh"

module tb_ch96_pll;

int errors = 0;
task automatic check(input bit ok, input string msg);
	if (!ok) begin
		errors++;
		$display("CH96-SIM FAIL %s (t=%0t)", msg, $time);
	end
endtask

// ------------------------------------------------------------- clocks
// clk_cap is clk_ram delayed by the model's phase (1 step = 1/64 period)
localparam int T_RAM = 7048;
int cap_taps = `CH96_CAP_TAPS;
int cap_delay;
always_comb cap_delay = (((cap_taps % 64) + 64) % 64) * T_RAM / 64;

reg clk_50m = 0, clk_114 = 0, clk_sys = 0, clk_ram = 0, clk_cap = 0;
always #10000 clk_50m = ~clk_50m;
initial begin #1234; forever #4405 clk_114 = ~clk_114; end
initial begin #777;  forever #17621 clk_sys = ~clk_sys; end
initial begin #311;  forever #(T_RAM / 2) clk_ram = ~clk_ram; end
always @(clk_ram) clk_cap <= #(cap_delay) clk_ram;

// ------------------------------------------------------------- DUT
wire        cfg_write;
wire  [5:0] cfg_address;
wire [31:0] cfg_data;
reg         waitreq = 0, locked = 0, ntsc = 0;
wire        dps_req, dps_up, dps_done, dps_err, ntsc_mode;
wire [15:0] switches, lock_losses;

ch96_pll_ctrl #(.RECONF_STABLE(100)) ctrl
(
	.clk(clk_50m), .ntsc(ntsc), .locked(locked),
	.req_tgl(dps_req), .req_up(dps_up), .done_tgl(dps_done), .err(dps_err),
	.cfg_waitrequest(waitreq), .cfg_write(cfg_write), .cfg_address(cfg_address), .cfg_data(cfg_data),
	.ntsc_mode(ntsc_mode), .switches(switches), .lock_losses(lock_losses)
);

wire       ce_pix, hs, vs, hbl, vbl;
wire [7:0] r, g, b;

ch96_diag #(.R(8'd5), .STEPS(64), .GATE_CYCLES(32'd5000), .SWEEP_PAUSE(32'd200)) diag
(
	.clk_50m(clk_50m), .clk_114(clk_114), .clk_sys(clk_sys), .clk_ram(clk_ram), .clk_cap(clk_cap),
	.ntsc_mode(ntsc_mode), .switches(switches), .lock_losses(lock_losses), .dps_err(dps_err),
	.dps_req_tgl(dps_req), .dps_req_up(dps_up), .dps_done_tgl(dps_done),
	.ce_pix(ce_pix), .r(r), .g(g), .b(b), .hs(hs), .vs(vs), .hbl(hbl), .vbl(vbl)
);

// ------------------------------------------------------------- pll_cfg + PLL model
// Waitrequest mode: a write is taken when write && !waitrequest; START keeps
// waitrequest high while the operation runs; a new M/K drops lock for a while.
reg  [5:0] ha[3];
reg [31:0] hd[3];
int        busy = 0, relock = 0, n_recfg = 0, n_dps = 0;
reg        dps_pending = 0;
reg [31:0] dps_word = 0;

function automatic [31:0] m_word(input int m);
	return {14'd0, m[0], 1'b0, 8'((m + 1) / 2), 8'(m / 2)};
endfunction

always @(posedge clk_50m) begin
	if (cfg_write && !waitreq) begin
		if (cfg_address == 6'd6) begin
			dps_pending <= 1;
			dps_word    <= cfg_data;
		end
		if (cfg_address == 6'd2) begin
			if (dps_pending) begin
				n_dps <= n_dps + 1;
				busy  <= 12;
				check(ha[0] == 6 && ha[1] == 0 && hd[1] == 0, "phase step writes MODE, DPS, START");
				check(dps_word[20:16] == 5'd3 && dps_word[15:0] == 16'd1, "one step on counter 3 (clk_cap)");
			end else begin
				n_recfg <= n_recfg + 1;
				busy    <= 60;
				relock  <= 150;
				locked  <= 0;
				check(ha[2] == 0 && hd[2] == 0 && ha[1] == 4 && ha[0] == 7, "reconfiguration writes MODE, M, K, START");
				check(hd[1] == m_word(ntsc_mode ? `CH96_M_NTSC : `CH96_M_PAL), "M value of the new mode");
				check(hd[0] == (ntsc_mode ? `CH96_K_NTSC : `CH96_K_PAL), "K value of the new mode");
			end
			waitreq <= 1;
		end
		ha[2] <= ha[1]; ha[1] <= ha[0]; ha[0] <= cfg_address;
		hd[2] <= hd[1]; hd[1] <= hd[0]; hd[0] <= cfg_data;
	end
	if (busy != 0) begin
		busy <= busy - 1;
		if (busy == 1) begin
			waitreq <= 0;
			if (dps_pending) begin
				cap_taps    <= cap_taps + (dps_word[21] ? int'(dps_word[15:0]) : -int'(dps_word[15:0]));
				dps_pending <= 0;
			end
		end
	end
	if (relock != 0) begin
		relock <= relock - 1;
		if (relock == 1) locked <= 1;
	end
end

// ------------------------------------------------------------- phase sweep
int          sweeps_ok = 0;
logic [15:0] sweeps_q = 0;
logic [63:0] rot;
always @(posedge clk_50m) if (diag.sweeps != sweeps_q) begin
	sweeps_q <= diag.sweeps;
	rot = {diag.map_r[0], diag.map_r[63:1]};
	check($countones(diag.map_r) >= 30 && $countones(diag.map_r) <= 34 && $countones(diag.map_r & ~rot) == 1,
	      $sformatf("sweep map %h is one run of about half the period", diag.map_r));
	check((cap_taps - `CH96_CAP_TAPS) % 64 == 0, "the phase is back at its start after a sweep");
	sweeps_ok++;
end

// ------------------------------------------------------------- raster and screen dump
int cnt_px = 0, cnt_act = 0, cnt_lines = 0, cnt_alines = 0, line_px = 0, line_act = 0;
int f_px = 0, f_lines = 0, f_act = 0, f_alines = 0, frames = 0, cx = 0, cy = 0;
bit hs_q = 0, vs_q = 0, hbl_q = 0, dumping = 0;
bit [383:0] img[128];

always @(posedge clk_114) if (ce_pix) begin
	cnt_px++;
	if (!hbl && !vbl) cnt_act++;
	if (hs && !hs_q) begin
		line_px = cnt_px;
		if (cnt_act != 0) begin
			cnt_alines++;
			line_act = cnt_act;
		end
		cnt_px = 0;
		cnt_act = 0;
		cnt_lines++;
	end
	if (vs && !vs_q) begin
		f_px = line_px;
		f_act = line_act;
		f_lines = cnt_lines;
		f_alines = cnt_alines;
		cnt_lines = 0;
		cnt_alines = 0;
		frames++;
	end
	if (hbl) begin
		if (!hbl_q && !vbl) cy++;
		cx = 0;
	end else begin
		if (dumping && !vbl && cx >= 16 && cx < 400 && cy >= 8 && cy < 136)
			img[cy - 8][383 - (cx - 16)] = (r == 8'hFF);
		cx++;
	end
	if (vbl) cy = 0;
	hs_q  = hs;
	vs_q  = vs;
	hbl_q = hbl;
end

task automatic check_raster(input int px, input int lines, input int alines, input string mode);
	$display("CH96-SIM %s raster: %0d pixels x %0d lines, active %0d x %0d", mode, f_px, f_lines, f_act, f_alines);
	check(f_px == px && f_lines == lines && f_act == 720 && f_alines == alines, {mode, " raster"});
endtask

function automatic int bcd2int(input [35:0] x);
	int v = 0;
	for (int i = 8; i >= 0; i--) v = v * 10 + int'(x[4*i +: 4]);
	return v;
endfunction

task automatic check_meter(input int k, input int expected, input int tol, input string name);
	int v;
	v = bcd2int(diag.bcd_r[k]);
	$display("CH96-SIM meter %s: %0d cycles per gate (expected %0d)", name, v, expected);
	check(v >= expected - tol && v <= expected + tol, {"meter ", name});
endtask

// ------------------------------------------------------------- sequence
int f0;
initial begin
	#(64'd2_000_000);
	locked <= 1;
	// meters: gate = 5000 x 20 ns = 100 us
	#(64'd700_000_000);
	check_meter(0, 2837, 2, "clk_sys");
	check_meter(1, 11351, 2, "clk_114");
	check_meter(2, 14188, 2, "clk_ram");
	check_meter(3, 14188, 3, "clk_cap");
	wait (sweeps_ok >= 2);

	wait (frames >= 2);
	check_raster(908, 312, 288, "PAL");
	f0 = frames;
	dumping = 1;
	wait (frames >= f0 + 1);
	dumping = 0;
	$display("CH96-SIM rows %h %h %h %h", diag.hex_overlay.row0, diag.hex_overlay.row1,
	         diag.hex_overlay.row2, diag.hex_overlay.row3);
	$display("CH96-SIM rows %h %h %h %h", diag.hex_overlay.row4, diag.hex_overlay.row5,
	         diag.hex_overlay.row6, diag.hex_overlay.row7);
	for (int y = 0; y < 128; y += 2) begin
		string s;
		s = "";
		for (int x = 0; x < 384; x += 2) s = {s, img[y][383 - x] ? "#" : "."};
		$display("SCREEN %s", s);
	end

	// 20 PAL/NTSC toggles, the V3 board check
	for (int i = 1; i <= 20; i++) begin
		ntsc = ~ntsc;
		wait (ntsc_mode == ntsc && n_recfg == i);
		wait (locked);
		#(64'd20_000_000);
	end
	check(switches == 16'd20 && lock_losses == 16'd20 && n_recfg == 20, "20 toggles: 20 switches, 20 lock losses");
	$display("CH96-SIM after 20 toggles: switches %0d, lock losses %0d, reconfigurations %0d", switches, lock_losses, n_recfg);

	ntsc = 1;
	wait (ntsc_mode && n_recfg == 21);
	f0 = frames;
	wait (frames >= f0 + 2);
	check_raster(910, 262, 240, "NTSC");

	check(!dps_err, "no request timed out");
	check(n_dps >= 128 * 2 && sweeps_ok >= 2, "phase steps ran");
	$display("CH96-SIM %0d phase steps, %0d sweeps checked, %0d errors", n_dps, sweeps_ok, errors);
	if (errors != 0) $fatal(1, "CH96-SIM FAILED");
	$display("CH96-SIM PASS");
	$finish;
end

initial begin
	#(64'd300_000_000_000);
	$display("CH96-SIM FAIL timeout: frames %0d, sweeps %0d, recfg %0d", frames, sweeps_ok, n_recfg);
	$fatal(1, "timeout");
end

endmodule
