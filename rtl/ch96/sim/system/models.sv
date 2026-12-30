`ifndef REALPS
// clocks_ch96: the driver toggles clk_114 and clk_28
module clocks_ch96(input wire clk_50, input wire ntsc, output wire clk_ram, clk_cap, clk_114, clk_28, output wire locked,
	input wire cal_busy, input wire dps_req_tgl, dps_req_up, output wire dps_done_tgl, dps_err);
reg c114 /*verilator public_flat_rw*/ = 1'b0;
reg csys /*verilator public_flat_rw*/ = 1'b0;
assign clk_114 = c114; assign clk_28 = csys; assign clk_ram = 1'b0; assign clk_cap = 1'b0; assign locked = 1'b1;
assign dps_done_tgl = dps_req_tgl; assign dps_err = 1'b0;
endmodule

// Chip RAM with the timing of the PSRAM bridge: Agnus' word in the first half of its slot, the CPU's before edge 35.
// It also checks that Agnus does in its slot what it announced (pk_*).
module chipram_top_ch96 (
	input wire clk_ram, clk_cap, locked, output wire ready, cal_busy, input wire cck,
	input wire pk_dma, pk_dma_we, pk_dma_dsk, input wire [22:1] pk_dma_addr, input wire [1:0] pk_dma_len, input wire [15:0] pk_dma_data,
	input wire pk_cpu, pk_cpu_rd, input wire [1:0] pk_cpu_be, input wire pk_cpu_long, input wire slot_dma_we,
	input wire [22:1] ram_address, input wire [15:0] ram_data, ram_data2, output reg [15:0] rdata, rdata2, output reg [47:0] rdata48,
	output wire dps_req_tgl, dps_req_up, input wire dps_done_tgl, dps_err,
	output wire ce1_n, ce2_n, output wire [3:0] sio1_out, sio1_oe, sio2_out, sio2_oe, input wire [3:0] sio1_in, sio2_in);
assign ready = 1'b1; assign cal_busy = 1'b0; assign dps_req_tgl = 0; assign dps_req_up = 0;
assign ce1_n = 1; assign ce2_n = 1; assign {sio1_out,sio1_oe,sio2_out,sio2_oe} = 0;
wire clk = emu.clk_sys;
reg [15:0] mem [0:(1<<22)-1] /*verilator public_flat_rw*/;
reg        cck_q=0;
reg  [2:0] n=0;
wire [2:0] nn = (cck & ~cck_q) ? 3'd1 : n + 3'd1;               // number of this clk_28 edge in the colour clock (0 = cck rises)
reg        d_rd=0, c_rd=0, c_l=0, d_dw=0;
reg [22:1] da=0, a=0;
reg        p_v=0, p_we=0, p_dsk=0;
reg [22:1] p_a=0;
reg [15:0] p_d=0;
integer    n_bad /*verilator public_flat_rd*/=0;
wire       bus_dma = emu.minimig.dbr;
function [15:0] m(input [22:1] x, input [1:0] k); m = mem[{x[22:3], x[2:1]+k}]; endfunction
always @(posedge clk) begin
	cck_q <= cck; n <= nn;
	if (nn == 3'd5) begin p_v <= pk_dma; p_we <= pk_dma_we; p_dsk <= pk_dma_dsk; p_a <= pk_dma_addr; p_d <= pk_dma_data; end
	if (nn == 3'd3 && emu.cpu_rst) begin
		if (p_v && bus_dma && !p_dsk && (p_a != ram_address || p_we != slot_dma_we || (p_we && p_d != ram_data))
		    || p_v && !bus_dma && p_we && !p_dsk || !p_v && slot_dma_we) begin
			n_bad <= n_bad + 1;
			if (n_bad < 8) $display("  announced: dma %b we %b a=%h d=%h, in the slot: dma %b we %b a=%h d=%h", p_v, p_we, {p_a,1'b0}, p_d, bus_dma, slot_dma_we, {ram_address,1'b0}, ram_data);
		end
	end
	if (nn == 3'd5) begin                                       // clk_ram edge 25: Agnus' next access
		d_rd <= pk_dma & ~pk_dma_we; da <= pk_dma_addr; d_dw <= pk_dma & pk_dma_we & pk_dma_dsk;
		if (pk_dma & pk_dma_we & ~pk_dma_dsk) begin mem[pk_dma_addr] <= pk_dma_data; if (!pk_dma_addr[22]) tb_top.ref_[{1'b0,pk_dma_addr}] <= pk_dma_data; end
		if (c_rd) begin rdata <= mem[a]; if (c_l) rdata2 <= m(a, 2'd1); c_rd <= 0; end
	end
	if (nn == 3'd1) begin                                       // clk_ram edge 5
		if (d_rd) begin rdata <= mem[da]; rdata48 <= {m(da,2'd1), m(da,2'd2), m(da,2'd3)}; d_rd <= 0; end
		if (slot_dma_we & d_dw) begin mem[ram_address] <= ram_data; if (!ram_address[22]) tb_top.ref_[{1'b0,ram_address}] <= ram_data; end
		if (pk_cpu & pk_cpu_rd) begin c_rd <= 1; c_l <= pk_cpu_long; a <= ram_address; end
		if (pk_cpu & ~pk_cpu_rd) begin
			if (pk_cpu_be[1] | pk_cpu_long) mem[ram_address][15:8] <= ram_data[15:8];
			if (pk_cpu_be[0] | pk_cpu_long) mem[ram_address][7:0]  <= ram_data[7:0];
			if (pk_cpu_long) mem[{ram_address[22:2],1'b1}] <= ram_data2;
		end
	end
end
endmodule

`else
// clocks for the real PSRAM controller: the driver toggles all of them and answers the phase steps
module clocks_ch96(input wire clk_50, input wire ntsc, output wire clk_ram, clk_cap, clk_114, clk_28, output wire locked,
	input wire cal_busy, input wire dps_req_tgl, dps_req_up, output wire dps_done_tgl, dps_err);
reg c114 /*verilator public_flat_rw*/ = 1'b0;
reg csys /*verilator public_flat_rw*/ = 1'b0;
reg cram /*verilator public_flat_rw*/ = 1'b0;
reg ccap /*verilator public_flat_rw*/ = 1'b0;
reg dtgl /*verilator public_flat_rw*/ = 1'b0;
reg lck  /*verilator public_flat_rw*/ = 1'b0;
wire rtgl /*verilator public_flat_rd*/ = dps_req_tgl;
wire rup  /*verilator public_flat_rd*/ = dps_req_up;
assign clk_114 = c114; assign clk_28 = csys; assign clk_ram = cram; assign clk_cap = ccap; assign locked = lck;
assign dps_done_tgl = dtgl; assign dps_err = 1'b0;
endmodule
`endif

// DDR3 port: reads accepted while others are outstanding, random latency and waitrequest
module ddr3_sys(input clk, output busy, input [7:0] burstcnt, input [28:0] addr, output reg [63:0] dout, output reg dout_ready,
	input rd, input [63:0] din, input [7:0] be, input we);
reg [63:0] mem [0:(1<<25)-1];              // byte 10000000-1FFFFFFF
localparam N = 64;
reg [63:0] fq [0:N-1];
reg [31:0] ft [0:N-1];
reg  [6:0] wp=0, rp=0;
reg [31:0] now=0, tlast=0, r=32'h12345678;
reg        b=0;
reg  [7:0] wl=0;
reg [28:0] wa=0;
wire [6:0] used = wp-rp;
assign busy = b | used > N-20;
integer lat=22, latr=15;
initial begin void'($value$plusargs("lat=%d",lat)); void'($value$plusargs("latr=%d",latr)); dout_ready=0; end
always @(posedge clk) begin
	logic [31:0] t;
	now <= now+1; dout_ready <= 0;
	r <= {r[30:0], r[31]^r[21]^r[1]^r[0]};
	b <= (r[4:0]==0);
	if (!busy) begin
		if ((rd|(we && wl==0)) && addr[28:25]!=4'b0001) $display("DDR address %h outside the FPGA's half (rd %b)", {addr,3'b0}, rd);
		if (rd) begin
			t = now+lat+(r[15:0]%(latr+1));
			if (t<=tlast) t=tlast+1;
			for (int i=0;i<burstcnt;i++) begin fq[(wp+7'(i))%N]=mem[addr[24:0]+25'(i)]; ft[(wp+7'(i))%N]=t; t=t+1; end
			tlast<=t-1; wp<=wp+burstcnt[6:0];
		end
		if (we) begin
			for (int i=0;i<8;i++) if (be[i]) mem[(wl!=0)?wa[24:0]:addr[24:0]][8*i+:8] <= din[8*i+:8];
			if (wl!=0) begin wl<=wl-1; wa<=wa+1; end
			else if (burstcnt>1) begin wl<=burstcnt-1; wa<=addr+1; end
		end
	end
	if (used!=0 && now>=ft[rp[5:0]]) begin dout<=fq[rp[5:0]]; dout_ready<=1; rp<=rp+1; end
end
export "DPI-C" function ddr_poke64;
export "DPI-C" function ddr_peek64;
function void ddr_poke64(input int unsigned waddr, input longint unsigned data); mem[waddr[24:0]] = data; endfunction
function longint unsigned ddr_peek64(input int unsigned waddr); return mem[waddr[24:0]]; endfunction
endmodule
