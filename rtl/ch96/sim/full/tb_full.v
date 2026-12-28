`timescale 1ns/1ps
module tb_full;
	// clk_114 and clk_28 from one clock, edges aligned
	reg clk114=0, clk28=0; reg [1:0] dv=0;
	always #4.405 begin clk114=~clk114; if(clk114) begin dv=dv+1; if(dv[0]==0) clk28=~clk28; end end
	reg rst_n=0, rst_ext=1;
	wire clk7_en,clk7n_en,c1,c3,cck; wire [9:0] eclk;
	amiga_clk ac(.clk_28(clk28),.clk7_en(clk7_en),.clk7n_en(clk7n_en),.c1(c1),.c3(c3),.cck(cck),.eclk(eclk),.reset_n(rst_n));
	wire [23:1] ca; wire [15:0] cdo, cdi, cdi2; wire pku,pkl,cas,cuds,clds,crw,dtack,clong,c32,rlong,crst,nrsto,ntsc,bootrom; wire [2:0] ipl,cachecfg; wire [4:0] cpucfg; wire [6:0] memcfg; wire [31:0] nmi;
	reg ph1=0,ph2=0; reg [3:0] div=0; reg c1d=0;
	always @(posedge clk114) begin div<=div+1; c1d<=c1; if(~c1d&c1) div<=3;
		if(~crst) begin ph1<=0; ph2<=0; end else if(div[1]&~div[0]) begin ph1<=0; ph2<=0; case(div[3:2]) 0:ph2<=1; 2:ph1<=1; endcase end end
	wire [23:1] ra; wire [15:0] rd16; reg [15:0] rdi=0, rd2=0; reg [47:0] c48=0; wire bhe,ble,we,oe;
	cpu_wrapper cpu(.reset(crst),.reset_out(nrsto),.clk(clk28),.ph1(ph1),.ph2(ph2),.chip_addr(ca),.chip_dout(cdo),.chip_din(cdi),.chip_as(cas),.chip_uds(cuds),.chip_lds(clds),.chip_pk_uds(pku),.chip_pk_lds(pkl),.chip_rw(crw),
		.chip_dtack(dtack),.chip_ipl(ipl),.chip32_en(c32),.chip_long(clong),.chip_din2(cdi2),.chip_dout2(rd2),.fastchip_dout(16'd0),.fastchip_selack(1'b0),.fastchip_ready(1'b0),
		.cpucfg(cpucfg),.ntsc(ntsc),.cachecfg(cachecfg),.fastramcfg(memcfg[6:4]),.bootrom(bootrom),.cdtv_mode(1'b0),.cdtv_din(16'd0),.cdtv_selack(1'b0),.ar_on(1'b0),
		.ramdout(rpd),.ramdout2(rpd),.ramready(rprdy),.ramsel(rpsel),.ramaddr(rpa),.ramdin(rpw),.ramuds(rpu),.ramlds(rpl),.cpustate(cst),.ramdout_hi(16'd0),.ramready_l(1'b0),.nmi_addr(nmi));
	reg [15:0] mem[0:4194303];
	// fast port (turbo Kickstart / chip fetches, zorro RAM): a fixed latency memory, handshake as in Minimig.sv
	wire rpsel,rpu,rpl; wire [28:1] rpa; wire [15:0] rpw; wire [1:0] cst; reg [15:0] rpd=0; reg rpcs=0,cyc=0; reg [3:0] rpc=0; wire rprdy=rpc>=6;
	always @(posedge clk114) begin cyc<=~crst?1'b0:!div[1:0]; rpcs<=~(rprdy&cyc&cpucfg[1])&rpsel; rpc<=!rpcs?4'd0:rprdy?rpc:rpc+1;
		if(rpcs && rpc==5) begin rpd<=mem[rpa[22:1]]; if(cst==3) begin if(!rpu) mem[rpa[22:1]][15:8]<=rpw[15:8]; if(!rpl) mem[rpa[22:1]][7:0]<=rpw[7:0]; end end end
	reg iof=0, ios=0; reg [15:0] iod=0; wire hs,vs; wire [7:0] r,g,b; wire [14:0] al,ar;
	minimig dut(.cpu_address(ca),.cpu_data(cdo),.cpudata_in(cdi),._cpu_ipl(ipl),._cpu_as(cas),._cpu_uds(cuds),._cpu_lds(clds),.cpu_r_w(crw),.cpu_long(clong),.chip32_en(c32),.ram_long(rlong),
		._cpu_dtack(dtack),._cpu_reset(crst),._cpu_reset_in(nrsto),.nmi_addr(nmi),.cart_ar(1'b0),.ar_fetch(1'b0),
		.ram_data(rd16),.ramdata_in(rdi),.ram_address(ra),._ram_bhe(bhe),._ram_ble(ble),._ram_we(we),._ram_oe(oe),.chip48(c48),
		.rst_ext(rst_ext),.clk(clk28),.clk7_en(clk7_en),.clk7n_en(clk7n_en),.c1(c1),.c3(c3),.cck(cck),.eclk(eclk),.rxd(1'b1),.cts(1'b0),.dsr(1'b0),.cd(1'b0),.ri(1'b1),
		._joy1(16'hffff),._joy2(16'hffff),._joy3(16'hffff),._joy4(16'hffff),.joya1(16'd0),.joya2(16'd0),.mouse_btn(3'd0),.kms_level(1'b0),.kbd_mouse_type(2'd0),.kbd_mouse_data(8'd0),.rtc(65'd0),
		.IO_UIO(iof),.IO_FPGA(1'b0),.IO_STROBE(ios),.IO_DIN(iod),._hsync(hs),._vsync(vs),.red(r),.green(g),.blue(b),.ntsc(ntsc),.ldata(al),.rdata(ar),
		.toccata_ena(1'b0),.toccata_base(8'd0),.cdtv_base(8'd0),.a2065_ena(1'b0),.a2065_base(8'd0),.cdtv_cs(1'b0),.cdtv_cs_sec(1'b0),.cdtv_cs_stch(1'b0),.cdtv_cs_nvr(1'b0),.cdtv_cs_card(1'b0),.cdtv_wr(1'b0),.cdtv_rd(1'b0),
		.cdtv_uio_din(16'd0),.cdtv_subq_push(1'b0),.cdtv_subq_byte(8'd0),.cdtv_sten_pulse(1'b0),.cdtv_scor_pulse(1'b0),.cdtv_sbcp_pulse(1'b0),.cdtv_dma_ack(1'b0),
		.cpucfg(cpucfg),.cachecfg(cachecfg),.memcfg(memcfg),.bootrom(bootrom),.ide_ext_irq(1'b0),.akiko_irq(1'b0),.ide_address(5'd0),.ide_write(1'b0),.ide_writedata(16'd0),.ide_read(1'b0),
		.USER_IN(7'h7f),.a2065_clk_ddr(clk114),.a2065_mem_readdata(64'd0),.a2065_mem_readdatavalid(1'b0),.a2065_mem_waitrequest(1'b0));
	// chip bus memory with the timing of the stock sdram_ctrl: request taken 2 clk_114 after the
	// 7 MHz edge, word 0 out at 11, the rest of the wrapped 4-word burst at 13, 15, 17
 reg [3:0] st=0; reg o7=0; reg [22:1] la; reg rdp=0, lrd=0;
	wire [22:1] wa=ra[22:1];
	function [22:1] wr4(input [22:1] a,input [1:0] n); begin wr4=a; wr4[2:1]=a[2:1]+n; end endfunction
	always @(posedge clk114) begin
		o7<=c1; st<=(~o7&c1)?4'd0:st+1;
		if(st==0) begin rdp<=~oe; lrd<=~oe&rlong; la<=wa; if(~we) begin if(~bhe) mem[wa][15:8]<=rd16[15:8]; if(~ble) mem[wa][7:0]<=rd16[7:0]; if(rlong) mem[{wa[22:2],1'b1}]<=cdi2; end end
		if(rdp) case(st) 9:rdi<=mem[la]; 11:begin c48[47:32]<=mem[wr4(la,1)]; if(lrd) rd2<=mem[wr4(la,1)]; end 13:c48[31:16]<=mem[wr4(la,2)]; 15:c48[15:0]<=mem[wr4(la,3)]; endcase
	end
	task host(input [3:0] c,input [7:0] v); begin @(negedge clk28); iof=1; iod={8'h00,4'hF,c}; ios=1; @(negedge clk28); ios=0; repeat(3) @(negedge clk28); iod={8'h00,v}; ios=1; @(negedge clk28); ios=0; repeat(3) @(negedge clk28); iof=0; repeat(3) @(negedge clk28); end endtask
	reg [8*100:1] f; integer cc=2000, cpu_t=0, aga=0;
	initial begin
		if(!$value$plusargs("prog=%s",f)) $finish; $readmemh(f,mem); if(!$value$plusargs("ccks=%d",cc)) cc=100000; if(!$value$plusargs("cpu=%d",cpu_t)) cpu_t=0; if(!$value$plusargs("aga=%d",aga)) aga=0;
		#300 rst_n=1; repeat(40) @(posedge clk28);
		host(1,1); host(3,aga?8'h18:8'h08); host(4,cpu_t); host(5,8'h0F); repeat(40) @(posedge clk28); rst_ext=0; host(1,0);
		// As in tb_chipram, optionally skip the four initial idle frames.
		if ($test$plusargs("short_reset")) begin
			repeat(40) @(posedge clk28);
			#1 dut.CONTROL1.rst_cnt=3'd4;
		end
	end
`include "probe.vh"
endmodule
