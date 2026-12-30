`timescale 1ns/1ps

// std_switch -- PAL/NTSC switch on the running PLL, as Minimig.sv does it: write
// only the fractional K through pll_cfg and START. No PLL reset, no recalibration.
//
// It waits until the calibration and the phase stepper are idle, because they share
// pll_cfg; `active` gives this block the port. In auto mode it toggles every PERIOD
// clocks while the memory test runs.

module std_switch #(
	parameter [31:0]  K_PAL  = 32'd1503513432,   // 567.5032 MHz / 50 = 11.350064
	parameter [31:0]  K_NTSC = 32'd1952251508,   // 572.7272 MHz / 50 = 11.454544
	parameter integer PERIOD = 250000000,        // 5 s at 50 MHz
	parameter integer GAP    = 5000              // hold the port 100 us after START
) (
	input  wire        clk,
	input  wire        rst,
	input  wire  [1:0] mode,             // 0 auto, 1 PAL, 2 NTSC
	input  wire        run,              // memory test running (clk domain)
	input  wire        port_free,        // no calibration or phase step in progress
	input  wire        locked,           // PLL locked (asynchronous)
	input  wire        probe,            // phase_probe running: it picks the standard
	input  wire        probe_other,      // 1 = the other standard than when the probe started
	output reg         probe_ack = 1'b0, // that standard is set

	output reg         active = 1'b0,
	output reg         ntsc   = 1'b0,
	output reg  [15:0] switches = 16'd0,
	output reg   [7:0] lock_lost = 8'd0,

	output reg         mgmt_write = 1'b0,
	output reg   [5:0] mgmt_address = 6'd0,
	output reg  [31:0] mgmt_writedata = 32'd0,
	input  wire        mgmt_waitrequest
);

	localparam [2:0] IDLE = 3'd0, MODE = 3'd1, KFRAC = 3'd2, START = 3'd3, SETTLE = 3'd4;
	reg  [2:0] st = IDLE;
	reg [27:0] timer = 0;
	reg [12:0] gap = 0;
	reg        want = 1'b0;
	reg        base = 1'b0;                      // standard when the probe started
	wire       target = probe ? (base ^ probe_other) : want;

	always @(posedge clk) begin
		case (mode)
			2'd1:    begin want <= 1'b0; timer <= 0; end
			2'd2:    begin want <= 1'b1; timer <= 0; end
			default:
				if (!run) timer <= 0;
				else if (timer == PERIOD - 1) begin timer <= 0; want <= ~want; end
				else timer <= timer + 1'd1;
		endcase

		if (!probe) base <= ntsc;
		probe_ack <= probe & (st == IDLE) & (ntsc != base);

		if (rst) begin
			st <= IDLE; active <= 1'b0; mgmt_write <= 1'b0; switches <= 0;
		end else case (st)
			IDLE: if (target != ntsc && port_free) begin
				active <= 1'b1;
				mgmt_write <= 1'b1; mgmt_address <= 6'd0; mgmt_writedata <= 32'd0;  // waitrequest mode
				st <= MODE;
			end
			MODE: if (!mgmt_waitrequest) begin
				mgmt_address <= 6'd7; mgmt_writedata <= ntsc ? K_PAL : K_NTSC;
				st <= KFRAC;
			end
			KFRAC: if (!mgmt_waitrequest) begin
				mgmt_address <= 6'd2; mgmt_writedata <= 32'd0;
				st <= START;
			end
			START: if (!mgmt_waitrequest) begin
				mgmt_write <= 1'b0;
				ntsc <= ~ntsc;
				gap  <= 0;
				st   <= SETTLE;
			end
			default: if (!mgmt_waitrequest) begin
				gap <= gap + 1'd1;
				if (gap == GAP) begin
					active <= 1'b0;
					if (~&switches) switches <= switches + 1'd1;
					st <= IDLE;
				end
			end
		endcase
	end

	// falling edges of `locked` since the first lock
	reg [2:0] lk = 0;
	always @(posedge clk) begin
		lk <= {lk[1:0], locked};
		if (rst) lock_lost <= 0;
		else if (lk[2] & ~lk[1] & ~probe & ~&lock_lost) lock_lost <= lock_lost + 1'd1;
	end

endmodule
