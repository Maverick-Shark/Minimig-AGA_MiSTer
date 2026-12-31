// ddr_pipe -- a register stage on the command side of an Avalon-MM DDR3 port (clk_114).
//
// A command leaves from a register, and the wait signal to the master comes from a register, so
// nothing behind this stage reaches the masters in the same clock.  The second register takes the
// beat that arrives in the clock in which the slave stops the first one, so write bursts still move
// one beat per clock.  Read data does not pass through here.
//
// A beat that the master saw accepted may still be waiting here.  wr_pending says that a write is:
// the blitter's barrier waits for it, so it still starts after the blitter's last write has reached
// the memory controller, as without this stage.

module ddr_pipe
(
	input  wire        clk,
	input  wire        rst,

	// from the master
	input  wire [28:0] s_address,
	input  wire  [7:0] s_burstcount,
	input  wire        s_read,
	input  wire        s_write,
	input  wire [63:0] s_writedata,
	input  wire  [7:0] s_byteenable,
	output wire        s_waitrequest,

	// to the slave
	output wire [28:0] m_address,
	output wire  [7:0] m_burstcount,
	output wire        m_read,
	output wire        m_write,
	output wire [63:0] m_writedata,
	output wire  [7:0] m_byteenable,
	input  wire        m_waitrequest,

	output wire        wr_pending
);

	reg         out_rd = 1'b0, out_wr = 1'b0;    // the command in the output register
	reg         skid_rd = 1'b0, skid_wr = 1'b0;  // the one behind it
	reg [108:0] out, skid;                       // {address, burstcount, writedata, byteenable}

	wire [108:0] beat = {s_address, s_burstcount, s_writedata, s_byteenable};
	wire         free = ~(out_rd | out_wr) | ~m_waitrequest;  // the output register can load

	assign s_waitrequest = skid_rd | skid_wr;
	assign {m_address, m_burstcount, m_writedata, m_byteenable} = out;
	assign m_read     = out_rd;
	assign m_write    = out_wr;
	assign wr_pending = out_wr | skid_wr;

	always @(posedge clk or posedge rst) begin
		if (rst) {out_rd, out_wr, skid_rd, skid_wr} <= 4'd0;
		else if (free) begin
			{out_rd, out_wr}   <= s_waitrequest ? {skid_rd, skid_wr} : {s_read, s_write};
			{skid_rd, skid_wr} <= 2'd0;
		end
		else if (~s_waitrequest) {skid_rd, skid_wr} <= {s_read, s_write};
	end

	always @(posedge clk) begin
		if (free) out <= s_waitrequest ? skid : beat;
		if (~s_waitrequest) skid <= beat;
	end

endmodule
