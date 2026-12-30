// chipram_top_ch96 -- chip/slow RAM of Minimig on the Chameleon96: bridge (chipram_ch96),
// lockstep PSRAM pair, calibration with retries.

module chipram_top_ch96 (
`ifdef MINIMIG_RAM2
    `include "rtl/ch96/ram2/chip_ports.vh"
`endif
	input  wire        clk_ram,
	input  wire        clk_cap,
	input  wire        locked,
	output wire        ready,            // calibrated (clk_ram domain, stays high)
	output wire        cal_busy,

	input  wire        cck,
	input  wire        pk_dma, pk_dma_we, pk_dma_dsk,
	input  wire [22:1] pk_dma_addr,
	input  wire  [1:0] pk_dma_len,
	input  wire [15:0] pk_dma_data,
	input  wire        pk_cpu, pk_cpu_rd,
	input  wire  [1:0] pk_cpu_be,
	input  wire        pk_cpu_long,
	input  wire        slot_dma_we,
	input  wire [22:1] ram_address,
	input  wire [15:0] ram_data, ram_data2,
	output wire [15:0] rdata, rdata2,
	output wire [47:0] rdata48,

	// phase stepper (psram_dps_mgmt)
	output wire        dps_req_tgl,
	output wire        dps_req_up,
	input  wire        dps_done_tgl,
	input  wire        dps_err,

	output wire        ce1_n, ce2_n,
	output wire  [3:0] sio1_out, sio1_oe, sio2_out, sio2_oe,
	input  wire  [3:0] sio1_in, sio2_in
);

	// init while unlocked, and again after a calibration without a common eye
	reg  [2:0] lk = 3'b000;
	always @(posedge clk_ram or negedge locked) if (!locked) lk <= 3'b000; else lk <= {lk[1:0], 1'b1};
	wire       cal_done, cal_fail;
	reg  [3:0] retries = 4'd0;
	reg  [7:0] rtime = 8'd0;
	always @(posedge clk_ram) begin
		if (!lk[2]) begin retries <= 4'd0; rtime <= 8'd0; end
		else if (rtime != 0) rtime <= rtime - 1'd1;
		else if (cal_done & cal_fail & ~&retries) begin retries <= retries + 1'd1; rtime <= 8'd255; end
	end
	reg init = 1'b1;
	always @(posedge clk_ram) init <= ~lk[2] | (rtime != 0);
	wire calibrated = cal_done & ~cal_fail & ~init;

	wire        m_rd, m_we, m_ready, m_qvalid;
	wire  [1:0] m_len, m_be, m_qidx;
	wire [22:0] m_addr;
	wire [31:0] m_din;
	wire [15:0] m_q;

	chipram_ch96 bridge (
		.clk(clk_ram), .rst(~ready), .cck(cck),
		.pk_dma(pk_dma), .pk_dma_we(pk_dma_we), .pk_dma_dsk(pk_dma_dsk), .pk_dma_addr(pk_dma_addr), .pk_dma_len(pk_dma_len), .pk_dma_data(pk_dma_data),
		.pk_cpu(pk_cpu), .pk_cpu_rd(pk_cpu_rd), .pk_cpu_be(pk_cpu_be), .pk_cpu_long(pk_cpu_long),
		.slot_dma_we(slot_dma_we), .ram_address(ram_address), .ram_data(ram_data), .ram_data2(ram_data2),
		.rdata(rdata), .rdata48(rdata48), .rdata2(rdata2),
		.m_rd(m_rd), .m_we(m_we), .m_len(m_len), .m_addr(m_addr), .m_be(m_be), .m_din(m_din), .m_ready(m_ready), .m_q(m_q), .m_qvalid(m_qvalid), .m_qidx(m_qidx),
		.overrun()
	);

	wire [22:0] cal_addr;
	wire  [1:0] cal_wtbt;
	wire [15:0] cal_din, cal_dout1, cal_dout2;
	wire        cal_rd1, cal_we1, cal_rd2, cal_we2, cal_ready1, cal_ready2;
	wire  [2:0] cap_c;

`ifdef MINIMIG_RAM2
    wire clear_write, pair_valid;
    wire [22:0] clear_addr;
    wire [15:0] pair_q;
    wire [1:0] pair_idx;
    ram2_chip mirror (
        .clk(clk_ram), .calibrated(calibrated), .ready(ready),
        .rd(m_rd), .we(m_we), .addr(m_addr), .len(m_len), .be(m_be), .din(m_din),
        .pair_ready(m_ready), .clear_write(clear_write), .clear_addr(clear_addr),
        .pair_q(pair_q), .pair_valid(pair_valid), .pair_idx(pair_idx),
        .q(m_q), .valid(m_qvalid), .idx(m_qidx),
        .address(chip_address), .burstcount(chip_burst), .byteenable(chip_be),
        .read(chip_read), .write(chip_write), .writedata(chip_wdata),
        .waitrequest(chip_wait), .readdata(chip_data), .readdatavalid(chip_valid), .bypass()
    );
`else
    assign ready = calibrated;
`endif
	psram_pair pair (
		.clk(clk_ram), .clk_cap(clk_cap), .init(init), .cap_sel(cap_c),
`ifdef MINIMIG_RAM2
        .rd(m_rd), .we(m_we | clear_write), .len(clear_write ? 2'd1 : m_len),
        .addr(clear_write ? clear_addr : m_addr), .be(m_be), .din(clear_write ? 32'd0 : m_din),
        .ready(m_ready), .q(pair_q), .qvalid(pair_valid), .qidx(pair_idx),
`else
		.rd(m_rd), .we(m_we), .len(m_len), .addr(m_addr), .be(m_be), .din(m_din), .ready(m_ready), .q(m_q), .qvalid(m_qvalid), .qidx(m_qidx),
`endif
		.cal_busy(cal_busy), .cal_addr(cal_addr), .cal_wtbt(cal_wtbt), .cal_din(cal_din),
		.cal_rd1(cal_rd1), .cal_we1(cal_we1), .cal_rd2(cal_rd2), .cal_we2(cal_we2),
		.cal_ready1(cal_ready1), .cal_ready2(cal_ready2), .cal_dout1(cal_dout1), .cal_dout2(cal_dout2),
		.ce1_n(ce1_n), .sio1_out(sio1_out), .sio1_oe(sio1_oe), .sio1_in(sio1_in),
		.ce2_n(ce2_n), .sio2_out(sio2_out), .sio2_oe(sio2_oe), .sio2_in(sio2_in)
	);

	// scratch area: byte $7E0000 of each chip, beyond chip and slow RAM ($000000-$2FFFFF)
	psram_cal3 #(.CHIPS(2), .BASE_ADDR(23'h7E0000), .N_WORDS(16), .PASSES(4), .S(16), .OP_TMO(16384)) cal (
		.clk(clk_ram), .rst_n(~init), .recal(1'b0),
		.ready1(cal_ready1), .dout1(cal_dout1), .rd1(cal_rd1), .we1(cal_we1),
		.ready2(cal_ready2), .dout2(cal_dout2), .rd2(cal_rd2), .we2(cal_we2),
		.addr(cal_addr), .wtbt(cal_wtbt), .din(cal_din), .cap_c(cap_c),
		.dps_req_tgl(dps_req_tgl), .dps_req_up(dps_req_up), .dps_done_tgl(dps_done_tgl), .dps_err(dps_err), .clk_det(1'b0),
		.busy(cal_busy), .done(cal_done), .fail(cal_fail),
		.eye_len(), .len1(), .len2(), .c_star(), .s_star(), .margin(), .det_tog(), .status()
	);

endmodule
