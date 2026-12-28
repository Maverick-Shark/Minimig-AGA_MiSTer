`timescale 1ns/1ps

// chipram_ch96 -- chip and slow RAM of Minimig on the lockstep PSRAM pair (psram_pair.sv).
//
// clk_ram = 5 x clk_28, same PLL: a colour clock is 40 clk_ram. `cnt` numbers the clk_ram
// edges from the start of the cck=1 half slot (Agnus' half), 20 = start of the cck=0 half
// (the CPU's). Chip/slow RAM gets one access per colour clock, Agnus or CPU, and both are
// known early:
//   edge 25  Agnus' access of the next cck=1 half (pk_dma*, 5 clk_ram to settle after edge 20)
//   edge 5   the CPU's access of the next cck=0 half (pk_cpu*), or a disk DMA write, whose
//            data exists only in the slot itself
// An access starts one clock later, or when the pair is free. Data is needed at (stock
// sdram_ctrl consumers): Agnus word 0 at edge 40, words 1..3 at edge 50 (Denise latches them
// in the middle of the next half), the CPU at edge 35 and its second word at 40.
//
// Inputs from clk_28 are sampled 5 clk_ram after the clk_28 edge that sets them, and rdata* is
// stable 2 or more clk_ram before its use: multicycle paths in Minimig_ch96.sdc.

module chipram_ch96 (
	input  wire        clk,              // clk_ram
	input  wire        rst,              // PSRAM not ready (calibration)
	input  wire        cck,

	// look-ahead from minimig.v
	input  wire        pk_dma,
	input  wire        pk_dma_we,
	input  wire        pk_dma_dsk,
	input  wire [22:1] pk_dma_addr,
	input  wire  [1:0] pk_dma_len,
	input  wire [15:0] pk_dma_data,
	input  wire        pk_cpu,
	input  wire        pk_cpu_rd,
	input  wire  [1:0] pk_cpu_be,
	input  wire        pk_cpu_long,
	input  wire        slot_dma_we,
	input  wire [22:1] ram_address,
	input  wire [15:0] ram_data,
	input  wire [15:0] ram_data2,        // second word of a CPU long write

	// as the chip port of sdram_ctrl
	output reg  [15:0] rdata = 16'd0,
	output reg  [47:0] rdata48 = 48'd0,
	output reg  [15:0] rdata2 = 16'd0,   // only from CPU long reads: the CPU may take it in the next half slot

	// psram_pair
	output wire        m_rd,
	output wire        m_we,
	output reg   [1:0] m_len = 2'd0,
	output reg  [22:0] m_addr = 23'd0,
	output reg   [1:0] m_be = 2'd0,
	output reg  [31:0] m_din = 32'd0,
	input  wire        m_ready,
	input  wire [15:0] m_q,
	input  wire        m_qvalid,
	input  wire  [1:0] m_qidx,

	output reg         overrun = 1'b0    // sticky: a request came while one was still waiting
);

	reg       cck_q = 1'b0;
	reg [5:0] cnt = 6'd0;                    // number of the coming clock edge
	always @(posedge clk) begin
		cck_q <= cck;
		cnt   <= (cck & ~cck_q) ? 6'd2 : (cnt == 6'd39) ? 6'd0 : cnt + 6'd1;
	end

	reg        pend = 1'b0, p_rd = 1'b0, p_cpu = 1'b0, a_cpu = 1'b0;
	reg  [1:0] a_off = 2'd0, a_len = 2'd0;   // the read in flight: position of its first word
	wire       take = pend & m_ready;
	assign m_rd = take &  p_rd;
	assign m_we = take & ~p_rd;

	wire s_dma = (cnt == 6'd25) & pk_dma & ~(pk_dma_dsk & pk_dma_we);
	wire s_dsk = (cnt == 6'd5)  & slot_dma_we & dsk_wr;
	wire s_cpu = (cnt == 6'd5)  & pk_cpu;

	reg dsk_wr = 1'b0;                       // the coming slot is a disk DMA write
	always @(posedge clk) begin
		if (cnt == 6'd25) dsk_wr <= pk_dma & pk_dma_dsk & pk_dma_we;

		if (take) begin
			pend <= 1'b0;
			if (p_rd) begin a_off <= m_addr[1:0]; a_len <= m_len; a_cpu <= p_cpu; end
		end
		if (s_dma | s_dsk | s_cpu) begin
			pend <= 1'b1;
			if (pend & ~take) overrun <= 1'b1;
		end
		if (s_dma) begin
			p_rd   <= ~pk_dma_we;
			p_cpu  <= 1'b0;
			m_len  <= pk_dma_we ? 2'd0 : pk_dma_len;
			m_addr <= {1'b0, pk_dma_addr};
			m_be   <= 2'b11;
			m_din  <= {pk_dma_data, 16'd0};
		end
		if (s_dsk | s_cpu) begin
			p_rd   <= s_cpu & pk_cpu_rd;
			p_cpu  <= s_cpu;
			m_len  <= (s_cpu & pk_cpu_long) ? 2'd1 : 2'd0;
			m_addr <= {1'b0, ram_address};
			m_be   <= s_cpu ? pk_cpu_be : 2'b11;
			m_din  <= {ram_data, ram_data2};
		end
		if (rst) begin pend <= 1'b0; overrun <= 1'b0; dsk_wr <= 1'b0; end
	end

	// a burst comes in address order from its aligned start; the stock SDRAM burst starts at
	// the addressed word and wraps inside 4 words
	wire [1:0] pos = (a_len == 2'd2) ? m_qidx - a_off : m_qidx;
	always @(posedge clk) if (m_qvalid) begin
		case (pos)
			2'd0: rdata          <= m_q;
			2'd1: rdata48[47:32] <= m_q;
			2'd2: rdata48[31:16] <= m_q;
			2'd3: rdata48[15:0]  <= m_q;
		endcase
	end
	always @(posedge clk) if (m_qvalid & a_cpu & pos == 2'd1) rdata2 <= m_q;

endmodule
