// clocks_ch96 -- PLL, live PAL/NTSC switch and PSRAM capture phase steps, sharing pll_cfg.
// The PLL is reset if it loses lock, so the capture phase is back at its origin when the
// PSRAMs are calibrated again.

module clocks_ch96 (
	input  wire clk_50,
	input  wire ntsc,
	output wire clk_ram, clk_cap, clk_114, clk_28,
	output wire locked,

	input  wire cal_busy,
	input  wire dps_req_tgl, dps_req_up,
	output wire dps_done_tgl, dps_err
);
	wire [63:0] to_pll, from_pll;
	reg         pll_rst = 1'b1;

	pll_ch96 pll (
		.refclk(clk_50), .rst(pll_rst), .outclk_0(clk_ram), .outclk_1(clk_cap), .outclk_2(clk_114), .outclk_3(clk_28),
		.locked(locked), .reconfig_to_pll(to_pll), .reconfig_from_pll(from_pll)
	);

	reg  [2:0] lk = 0;
	reg        was = 1'b0;
	reg [15:0] t = 0;
	always @(posedge clk_50) begin
		lk <= {lk[1:0], locked};
		if (pll_rst) begin was <= 1'b0; t <= t + 1'd1; if (&t[9:0]) begin pll_rst <= 1'b0; t <= 0; end end
		else if (lk[2]) was <= 1'b1;
		else if (was) pll_rst <= 1'b1;
	end

	reg  [1:0] s_ntsc = 0, s_cal = 2'b11;
	always @(posedge clk_50) begin s_ntsc <= {s_ntsc[0], ntsc}; s_cal <= {s_cal[0], cal_busy}; end

	wire        waitreq, sw_act, sw_wr, dps_wr, dps_busy;
	wire  [5:0] sw_a, dps_a;
	wire [31:0] sw_d, dps_d;

	std_switch sw (
		.clk(clk_50), .rst(1'b0), .mode(s_ntsc[1] ? 2'd2 : 2'd1), .run(1'b1), .port_free(lk[2] & ~s_cal[1] & ~dps_busy), .locked(locked),
		.probe(1'b0), .probe_other(1'b0), .probe_ack(), .active(sw_act), .ntsc(), .switches(), .lock_lost(),
		.mgmt_write(sw_wr), .mgmt_address(sw_a), .mgmt_writedata(sw_d), .mgmt_waitrequest(waitreq)
	);

	psram_dps_mgmt #(.CNTSEL(5'd1), .DIR_UP(1), .PERIOD_STEPS(32)) dps (
		.clk(clk_50), .rst_n(locked), .req_tgl(dps_req_tgl), .req_up(dps_req_up), .done_tgl(dps_done_tgl), .err(dps_err),
		.mgmt_write(dps_wr), .mgmt_address(dps_a), .mgmt_writedata(dps_d), .mgmt_waitrequest(waitreq | sw_act), .busy(dps_busy)
	);

	pll_cfg cfg (
		.mgmt_clk(clk_50), .mgmt_reset(1'b0), .mgmt_waitrequest(waitreq), .mgmt_read(1'b0), .mgmt_readdata(),
		.mgmt_write(sw_act ? sw_wr : dps_wr), .mgmt_address(sw_act ? sw_a : dps_a), .mgmt_writedata(sw_act ? sw_d : dps_d),
		.reconfig_to_pll(to_pll), .reconfig_from_pll(from_pll)
	);
endmodule
