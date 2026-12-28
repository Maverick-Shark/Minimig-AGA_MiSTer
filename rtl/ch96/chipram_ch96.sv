`timescale 1ns/1ps

// chipram_ch96 -- chip and slow RAM of Minimig on the lockstep PSRAM pair (psram_pair.sv).
//
// clk_ram = 5 x clk_28, same PLL: a colour clock is 40 clk_ram. `cnt` numbers the clk_ram
// edges from the start of the cck=1 half slot (Agnus' half), 20 = start of the cck=0 half
// (the CPU's). Chip/slow RAM gets one access per colour clock, Agnus or CPU, and both are
// known early:
//   edge 25  Agnus' access of the next cck=1 half (pk_dma*, 5 clk_ram to settle after edge 20)
//   edge 2   CPU read, issued at edge 3. For C=4/5 a long read occupies 28 clocks.
//            The following Agnus transfer may need 27 clocks to get the last
//            word of a rotated burst. 3 + 28 + 27 = 58, two clocks before use.
//   edge 5   CPU write or disk DMA write (Paula's data arrives during the slot).
// Agnus word 0 is consumed at the end of its slot, words 1..3 ten clocks later.
// The CPU consumes its words at 35 and 40. See Minimig_ch96.sdc.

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
	output wire  [1:0] m_len,
	output wire [22:0] m_addr,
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

	// CPU reads get a separate input register. This keeps the earlier
	// sampling point off the Agnus look-ahead and write-data paths.
	reg        early_rd = 1'b0, early_long = 1'b0;
	reg [22:1] early_addr = 22'd0;
	reg        p_wr = 1'b0, p_rd = 1'b0, a_cpu = 1'b0;
	// Keep the address mux off the read strobe's high-fanout path.
	// The slot phase selects the bus independently of the read grant.
	reg        cpu_bus = 1'b0;
	reg [22:0] p_addr = 23'd0;
	reg  [1:0] p_len = 2'd0;
	reg  [1:0] a_off = 2'd0, a_len = 2'd0;
	wire       pending = early_rd | p_rd | p_wr;
	wire       take = pending & m_ready;
	assign m_rd = (early_rd | p_rd) & m_ready;
	assign m_we = p_wr & m_ready;
	assign m_addr = cpu_bus ? {1'b0, early_addr} : p_addr;
	assign m_len = cpu_bus ? {1'b0, early_long} : p_len;

	reg dsk_wr = 1'b0;
	wire s_dma = (cnt == 6'd25) & pk_dma & ~(pk_dma_dsk & pk_dma_we);
	wire s_dsk = (cnt == 6'd5)  & slot_dma_we & dsk_wr;
	wire s_cpu = (cnt == 6'd5)  & pk_cpu & ~pk_cpu_rd;

	always @(posedge clk) begin
		if (cnt == 6'd25) dsk_wr <= pk_dma & pk_dma_dsk & pk_dma_we;
		if (take) begin
			early_rd <= 1'b0;
			p_rd <= 1'b0;
			p_wr <= 1'b0;
			if (m_rd) begin
				a_off <= m_addr[1:0];
				a_len <= m_len;
				a_cpu <= cpu_bus;
			end
		end
		// Agnus and the CPU cannot own the same slot. A CPU read has
		// no write data or byte strobes to wait for.
		if (cnt == 6'd2) begin
			if (~pending | take) cpu_bus <= 1'b1;
			early_addr <= ram_address;
			early_long <= pk_cpu_long;
			early_rd <= pk_cpu & pk_cpu_rd;
			if (pending & ~take & pk_cpu & pk_cpu_rd) overrun <= 1'b1;
		end
		if (s_dma | s_dsk | s_cpu) begin
			cpu_bus <= 1'b0;
			if (pending & ~take) overrun <= 1'b1;
		end
		if (s_dma) begin
			p_rd   <= ~pk_dma_we;
			p_wr   <= pk_dma_we;
			p_len  <= pk_dma_we ? 2'd0 : pk_dma_len;
			p_addr <= {1'b0, pk_dma_addr};
			m_be   <= 2'b11;
			m_din  <= {pk_dma_data, 16'd0};
		end
		if (s_dsk | s_cpu) begin
			p_rd   <= 1'b0;
			p_wr   <= 1'b1;
			p_len  <= (s_cpu & pk_cpu_long) ? 2'd1 : 2'd0;
			p_addr <= {1'b0, ram_address};
			m_be   <= s_cpu ? pk_cpu_be : 2'b11;
			m_din  <= {ram_data, ram_data2};
		end
		if (rst) begin
			p_rd <= 1'b0;
			p_wr <= 1'b0;
			early_rd <= 1'b0;
			overrun <= 1'b0;
			dsk_wr <= 1'b0;
		end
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
