// Chameleon96 bring-up screen (roadmap Step 2). While the Amiga is held in
// reset it draws a 15 kHz picture with the measured clock frequencies and a
// phase sweep of clk_cap, so the board check reads them off the monitor.
//
// Rows (hex, frequencies in decimal Hz):
//   0  C9 60 02 RR 0N 00 SSSS    step 2, R = clk_ram ratio, N = 1 in NTSC, sweeps
//   1  clk_sys    2  clk_114    3  clk_ram    4  clk_cap
//   5  clk_ram as sampled by clk_cap at each phase step (first step on the left)
//   6  PPPP LLLL 000E 0000       PAL/NTSC switches, lock losses, step error
//   7  seconds since start

module ch96_diag #(
	parameter  [7:0] R           = 8'd5,
	parameter        STEPS       = 64,              // phase steps per clk_ram period
	parameter [31:0] GATE_CYCLES = 32'd50_000_000,  // 1 s at clk_50m
	parameter [31:0] SWEEP_PAUSE = 32'd25_000_000
)
(
	input             clk_50m,
	input             clk_114,         // video clock
	input             clk_sys,
	input             clk_ram,
	input             clk_cap,

	// from ch96_pll_ctrl (clk_50m domain)
	input             ntsc_mode,
	input      [15:0] switches,
	input      [15:0] lock_losses,
	input             dps_err,
	output reg        dps_req_tgl = 0,
	output reg        dps_req_up = 0,
	input             dps_done_tgl,

	// video, clk_114 domain, sync and blank active high
	output reg        ce_pix = 0,
	output      [7:0] r, g, b,
	output reg        hs = 0, vs = 0, hbl = 0, vbl = 0
);

// ------------------------------------------------------------------ meters
reg        gate = 0;
reg [31:0] gate_cnt = 0, seconds = 0;
always @(posedge clk_50m) begin
	gate_cnt <= gate_cnt + 1'd1;
	if (gate_cnt == GATE_CYCLES - 1) begin
		gate_cnt <= 0;
		gate     <= ~gate;
		seconds  <= seconds + 1'd1;
	end
end

wire [27:0] cnt[4];
ch96_freq_meter m_sys (.clk_meas(clk_sys), .clk_ref(clk_50m), .gate(gate), .count(cnt[0]));
ch96_freq_meter m_114 (.clk_meas(clk_114), .clk_ref(clk_50m), .gate(gate), .count(cnt[1]));
ch96_freq_meter m_ram (.clk_meas(clk_ram), .clk_ref(clk_50m), .gate(gate), .count(cnt[2]));
ch96_freq_meter m_cap (.clk_meas(clk_cap), .clk_ref(clk_50m), .gate(gate), .count(cnt[3]));

// binary to BCD (double dabble), one counter at a time
function automatic [35:0] add3(input [35:0] x);
	for (int i = 0; i < 9; i++)
		add3[4*i +: 4] = (x[4*i +: 4] >= 4'd5) ? x[4*i +: 4] + 4'd3 : x[4*i +: 4];
endfunction

reg [35:0] bcd_r[4];
reg [27:0] bin = 0;
reg [35:0] bcd = 0;
reg  [4:0] bits = 0;
reg  [1:0] sel = 0;
wire [35:0] adj = add3(bcd);
always @(posedge clk_50m) begin
	if (bits == 0) begin
		bcd_r[sel] <= bcd;
		sel  <= sel + 1'd1;
		bin  <= cnt[2'(sel + 1'd1)];
		bcd  <= 0;
		bits <= 5'd28;
	end else begin
		{bcd, bin} <= {adj, bin} << 1;
		bits <= bits - 1'd1;
	end
end

// ------------------------------------------------------------------ phase sweep
// ram_wave is high in the first half of each clk_ram cycle, built from two
// flip-flops so that no clock net is used as data. clk_cap samples it.
reg       tog_p = 0, tog_n = 0;
always @(posedge clk_ram) tog_p <= ~tog_p;
always @(negedge clk_ram) tog_n <= tog_p;
wire      ram_wave = tog_p ^ tog_n;
reg       det = 0;
always @(posedge clk_cap) det <= ram_wave;
reg [2:0] det_s = 0, done_s = 0;
always @(posedge clk_50m) begin
	det_s  <= {det_s[1:0], det};
	done_s <= {done_s[1:0], dps_done_tgl};
end

localparam [2:0] PAUSE = 0, SETTLE = 1, SAMPLE = 2, REQ = 3, WAIT = 4;
reg  [2:0] st = PAUSE;
reg [31:0] t = 0;
reg  [7:0] idx = 0, ones = 0;
reg        down = 0, seen = 0;
reg [63:0] map = 0, map_r = 0;
reg [15:0] sweeps = 0;

always @(posedge clk_50m) begin
	t <= t + 1'd1;
	case (st)
		PAUSE: if (t >= SWEEP_PAUSE) begin
			t <= 0; idx <= 0; down <= 0; map <= 0;
			st <= SETTLE;
		end
		SETTLE: if (t >= 15) begin
			t <= 0; ones <= 0;
			st <= SAMPLE;
		end
		SAMPLE: begin
			ones <= ones + 8'(det_s[2]);
			if (t >= 63) begin
				map[6'd63 - idx[5:0]] <= (ones >= 8'd32);
				st <= REQ;
			end
		end
		REQ: begin
			seen        <= done_s[2];
			dps_req_up  <= ~down;
			dps_req_tgl <= ~dps_req_tgl;
			st          <= WAIT;
		end
		WAIT: if (done_s[2] != seen) begin
			t <= 0;
			if (idx == 8'(STEPS - 1)) begin
				idx <= 0;
				if (down) begin          // back at the start phase
					map_r  <= map;
					sweeps <= sweeps + 1'd1;
					st     <= PAUSE;
				end else begin
					down <= 1;
					st   <= REQ;
				end
			end else begin
				idx <= idx + 1'd1;
				st  <= down ? REQ : SETTLE;
			end
		end
		default: st <= PAUSE;
	endcase
end

// ------------------------------------------------------------------ picture
// pixel clock clk_114 / 8 = 14.19 MHz (PAL) or 14.32 MHz (NTSC)
reg [2:0] div = 0;
reg [1:0] ntsc_v = 0;
reg [9:0] hc = 0;
reg [8:0] vc = 0;
reg       hs_i = 0, vs_i = 0, hbl_i = 0, vbl_i = 0, border = 0;
wire       ntsc = ntsc_v[1];
wire [9:0] htotal = ntsc ? 10'd910 : 10'd908;
wire [8:0] vtotal = ntsc ? 9'd262 : 9'd312;
wire [8:0] vact   = ntsc ? 9'd240 : 9'd288;

always @(posedge clk_114) begin
	div    <= div + 1'd1;
	ce_pix <= (div == 0);
	ntsc_v <= {ntsc_v[0], ntsc_mode};
end

always @(posedge clk_114) if (ce_pix) begin
	if (hc >= htotal - 1'd1) begin
		hc <= 0;
		vc <= (vc >= vtotal - 1'd1) ? 9'd0 : vc + 1'd1;
	end else begin
		hc <= hc + 1'd1;
	end
	hbl_i  <= (hc >= 10'd720);
	hs_i   <= (hc >= 10'd760) && (hc < 10'd827);
	vbl_i  <= (vc >= vact);
	vs_i   <= (vc >= vact + 9'd4) && (vc < vact + 9'd7);
	border <= (hc == 0) || (hc == 10'd719) || (vc == 0) || (vc == vact - 1'd1);
end

wire [7:0] ro, go, bo;
hex_overlay #(.X0(16), .Y0(8)) hex_overlay
(
	.clk(clk_114),
	.ce_pix(ce_pix),
	.enable(1'b1),
	.hblank(hbl_i),
	.vblank(vbl_i),
	.row0({8'hC9, 8'h60, 8'h02, R, 7'd0, ntsc_mode, 8'd0, sweeps}),
	.row1({28'd0, bcd_r[0]}),
	.row2({28'd0, bcd_r[1]}),
	.row3({28'd0, bcd_r[2]}),
	.row4({28'd0, bcd_r[3]}),
	.row5(map_r),
	.row6({switches, lock_losses, 15'd0, dps_err, 16'd0}),
	.row7({32'd0, seconds}),
	.r_in(border ? 8'hFF : 8'h00),
	.g_in(border ? 8'hFF : 8'h10),
	.b_in(border ? 8'hFF : 8'h60),
	.r_out(ro),
	.g_out(go),
	.b_out(bo)
);

// one pixel of pipeline; Minimig_ch96.sdc gives the text logic several cycles
reg [23:0] rgb_q = 0;
always @(posedge clk_114) if (ce_pix) begin
	rgb_q <= {ro, go, bo};
	hs    <= hs_i;
	vs    <= vs_i;
	hbl   <= hbl_i;
	vbl   <= vbl_i;
end
assign {r, g, b} = rgb_q;

endmodule

// Cycles of clk_meas in one gate period, delivered in the clk_ref domain.
module ch96_freq_meter
(
	input             clk_meas,
	input             clk_ref,
	input             gate,            // clk_ref domain, toggles every period
	output reg [27:0] count = 0        // clk_ref domain
);

reg  [2:0] g = 0;
reg [27:0] n = 0, hold = 0;
reg        rdy = 0;
always @(posedge clk_meas) begin
	g <= {g[1:0], gate};
	n <= n + 1'd1;
	if (g[2] ^ g[1]) begin
		hold <= n + 1'd1;
		n    <= 0;
		rdy  <= ~rdy;
	end
end

reg [2:0] rs = 0;
always @(posedge clk_ref) begin
	rs <= {rs[1:0], rdy};
	if (rs[2] ^ rs[1]) count <= hold;
end

endmodule
