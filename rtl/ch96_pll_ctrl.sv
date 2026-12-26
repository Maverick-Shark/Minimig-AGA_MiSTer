// Chameleon96 PLL control (roadmap Step 2). Runs PAL/NTSC reconfiguration and
// single phase steps of clk_cap through pll_cfg (sys/pll_cfg), one at a time.
// The phase-step port works like template/sys/psram/psram_dps.sv, so psram_cal3
// can drive it from Step 3.
`include "rtl/ch96_pll_plan.vh"

module ch96_pll_ctrl #(
	parameter [31:0] TIMEOUT       = 32'd5_000_000, // 100 ms at 50 MHz
	parameter [31:0] RECONF_STABLE = 32'd50_000,    // locked and idle for 1 ms
	parameter [31:0] DPS_STABLE    = 32'd8
)
(
	input             clk,             // CLK_50M, also the pll_cfg clock
	input             ntsc,            // asynchronous
	input             locked,          // asynchronous

	// phase step request, from any clock domain: set req_up, toggle req_tgl,
	// wait for done_tgl to follow
	input             req_tgl,
	input             req_up,          // 1 = later phase
	output reg        done_tgl = 0,
	output reg        err = 0,         // a request timed out (sticky)

	// pll_cfg management port
	input             cfg_waitrequest,
	output reg        cfg_write = 0,
	output reg  [5:0] cfg_address = 0,
	output reg [31:0] cfg_data = 0,

	// status
	output reg        ntsc_mode = 0,   // mode the PLL is set to
	output reg [15:0] switches = 0,
	output reg [15:0] lock_losses = 0
);

// pll_cfg registers (sys/pll_cfg/altera_pll_reconfig_core.v)
localparam [5:0] REG_MODE = 6'd0, REG_START = 6'd2, REG_M = 6'd4, REG_DPS = 6'd6, REG_K = 6'd7;
localparam [4:0] CAP_COUNTER = 5'd3;      // outclk3 = clk_cap

// M register: [7:0] low count, [15:8] high count, [16] bypass, [17] odd
function automatic [31:0] m_word(input integer m);
	m_word = {14'd0, m[0], 1'b0, 8'((m + 1) / 2), 8'(m / 2)};
endfunction

wire [31:0] m_pal = m_word(`CH96_M_PAL), m_ntsc = m_word(`CH96_M_NTSC);

reg  [2:0] ntsc_s = 0, locked_s = 0, req_s = 0;
reg        ntsc_d = 0, ntsc_deb = 0;
reg        req_seen = 0;

always @(posedge clk) begin
	ntsc_s   <= {ntsc_s[1:0], ntsc};
	locked_s <= {locked_s[1:0], locked};
	req_s    <= {req_s[1:0], req_tgl};
	ntsc_d   <= ntsc_s[2];
	if (ntsc_d == ntsc_s[2]) ntsc_deb <= ntsc_d;
	if (locked_s[2] & ~locked_s[1] & ~&lock_losses) lock_losses <= lock_losses + 1'd1;
end

localparam [2:0] IDLE = 0, LOAD = 1, WRITE = 2, GAP = 3, SETTLE = 4, WAITDONE = 5, DONE = 6;
reg  [2:0] state = IDLE;
reg        is_dps = 0;
reg  [1:0] step = 0;
reg [31:0] timer = 0, stable = 0;

wire       last_write = is_dps ? (step == 2'd2) : (step == 2'd3);

always @(posedge clk) begin
	timer <= timer + 1'd1;
	case (state)
		IDLE: begin
			timer <= 0;
			step  <= 0;
			if (ntsc_deb != ntsc_mode) begin
				ntsc_mode <= ntsc_deb;
				if (~&switches) switches <= switches + 1'd1;
				is_dps <= 0;
				state  <= LOAD;
			end
			else if (req_s[2] != req_seen) begin
				req_seen <= req_s[2];
				is_dps   <= 1;
				state    <= LOAD;
			end
		end

		LOAD: begin
			case ({is_dps, step})
				3'b0_00, 3'b1_00: begin cfg_address <= REG_MODE;  cfg_data <= 0; end // waitrequest mode
				3'b0_01:          begin cfg_address <= REG_M;     cfg_data <= ntsc_mode ? m_ntsc : m_pal; end
				3'b0_10:          begin cfg_address <= REG_K;     cfg_data <= ntsc_mode ? `CH96_K_NTSC : `CH96_K_PAL; end
				3'b1_01:          begin cfg_address <= REG_DPS;   cfg_data <= {10'd0, req_up, CAP_COUNTER, 16'd1}; end
				default:          begin cfg_address <= REG_START; cfg_data <= 0; end
			endcase
			state <= WRITE;
		end

		WRITE: begin
			cfg_write <= 1;
			if (cfg_write && !cfg_waitrequest) begin
				cfg_write <= 0;
				timer     <= 0;
				state     <= last_write ? SETTLE : GAP;
			end
		end

		GAP: if (timer >= 3) begin
			step  <= step + 1'd1;
			state <= LOAD;
		end

		SETTLE: if (timer >= 31) begin
			stable <= 0;
			state  <= WAITDONE;
		end

		WAITDONE: begin
			if (!cfg_waitrequest && locked_s[2]) stable <= stable + 1'd1;
			else stable <= 0;
			if (stable >= (is_dps ? DPS_STABLE : RECONF_STABLE)) state <= DONE;
		end

		DONE: begin
			if (is_dps) done_tgl <= ~done_tgl;
			state <= IDLE;
		end

		default: state <= IDLE;
	endcase

	if (state != IDLE && state != DONE && timer >= TIMEOUT) begin
		err       <= 1;
		cfg_write <= 0;
		state     <= DONE;
	end
end

endmodule
