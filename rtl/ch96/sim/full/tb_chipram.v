`timescale 1ns/1ps
// Full Minimig with chip/slow RAM on chipram_ch96 + psram_pair + two APS6404L models, checked
// word by word against a reference memory with the timing of the stock sdram_ctrl (check.vh).
// +stock: the chipset runs on the reference memory instead (for comparing whole runs)
module tb_chipram;
	// clk_114 and clk_28 from one clock, edges aligned
	// 28.375 MHz x 5 and x 4, all edges from one process so that aligned edges are one event
	reg clk114=0, clk28=0, clk=0; integer tk=0;
	always #0.881 begin tk=(tk==39)?0:tk+1; if(tk%4==0) clk=(tk%8==0); if(tk%5==0) clk114=(tk%10==0); if(tk==0) clk28=1; else if(tk==20) clk28=0; end
	reg rst_n=0, rst_ext=1;
	wire clk7_en,clk7n_en,c1,c3,cck; wire [9:0] eclk;
	amiga_clk ac(.clk_28(clk28),.clk7_en(clk7_en),.clk7n_en(clk7n_en),.c1(c1),.c3(c3),.cck(cck),.eclk(eclk),.reset_n(rst_n));
	wire [23:1] ca; wire [15:0] cdo, cdi, cdi2; wire pku,pkl,cas,cuds,clds,crw,dtack,clong,c32,rlong,crst,nrsto,ntsc,bootrom; wire [2:0] ipl,cachecfg; wire [4:0] cpucfg; wire [6:0] memcfg; wire [31:0] nmi;
	reg ph1=0,ph2=0; reg [3:0] div=0; reg c1d=0;
	always @(posedge clk114) begin div<=div+1; c1d<=c1; if(~c1d&c1) div<=3;
		if(~crst) begin ph1<=0; ph2<=0; end else if(div[1]&~div[0]) begin ph1<=0; ph2<=0; case(div[3:2]) 0:ph2<=1; 2:ph1<=1; endcase end end
	wire [23:1] ra; wire [15:0] rd16; reg [15:0] rdi=0, rd2=0; reg [47:0] c48=0; wire bhe,ble,we,oe;
	wire kd,kdw,kdd,kc,kcr,kcl,sdw; wire [22:1] kda; wire [1:0] kdl,kcb; wire [15:0] kdt;
	wire [15:0] br, br2, rdi_m, rd2_m; wire [47:0] b48, c48_m; wire ovr; reg stock=0, psel=0;
	assign rdi_m = ~psel ? (rom ? rq : rdi) : stock ? rdi : br, rd2_m = (stock | ~psel) ? rd2 : br2, c48_m = stock ? c48 : b48;
	cpu_wrapper cpu(.reset(crst),.reset_out(nrsto),.clk(clk28),.ph1(ph1),.ph2(ph2),.chip_addr(ca),.chip_dout(cdo),.chip_din(cdi),.chip_as(cas),.chip_uds(cuds),.chip_lds(clds),.chip_pk_uds(pku),.chip_pk_lds(pkl),.chip_rw(crw),
		.chip_dtack(dtack),.chip_ipl(ipl),.chip32_en(c32),.chip_long(clong),.chip_din2(cdi2),.chip_dout2(rd2_m),.fastchip_dout(16'd0),.fastchip_selack(1'b0),.fastchip_ready(1'b0),
		.cpucfg(cpucfg),.ntsc(ntsc),.cachecfg(cachecfg),.fastramcfg(memcfg[6:4]),.bootrom(bootrom),.cdtv_mode(1'b0),.cdtv_din(16'd0),.cdtv_selack(1'b0),.ar_on(1'b0),
		.ramdout(rpd),.ramdout2(rpd),.ramready(rprdy),.ramsel(rpsel),.ramaddr(rpa),.ramdin(rpw),.ramuds(rpu),.ramlds(rpl),.cpustate(cst),
`ifdef ADF_TEST
        .ramdout_hi(rd_hi),.ramready_l(ready_l),.ramshared(shared),.ramlong1(long1),
        .fastchip_lw(lw),.ramdin_lo(wr_lo),.cacr(cacr),.dcache_sw_en(den),.z2ram_ena(z2),
`else
        .ramdout_hi(16'd0),.ramready_l(1'b0),
`endif
        .nmi_addr(nmi));
	reg [15:0] mem[0:4194303];
	// Fast port handshake as in Minimig.sv. Use fixed latency outside ADF_TEST.
	wire rpsel,rpu,rpl; wire [28:1] rpa; wire [15:0] rpw; wire [1:0] cst; reg rpcs=0,cyc=0;
`ifndef ADF_TEST
    wire io_disk=0;
    reg [15:0] rpd=0; reg [3:0] rpc=0; wire rprdy=rpc>=6;
	always @(posedge clk114) begin cyc<=~crst?1'b0:!div[1:0]; rpcs<=~(rprdy&cyc&cpucfg[1])&rpsel; rpc<=!rpcs?4'd0:rprdy?rpc:rpc+1;
		if(rpcs && rpc==5) begin rpd<=mem[rpa[22:1]]; if(cst==3) begin if(!rpu) mem[rpa[22:1]][15:8]<=rpw[15:8]; if(!rpl) mem[rpa[22:1]][7:0]<=rpw[7:0]; end end end
`endif
	// ---- Kickstart on DDR3L. ADF_TEST shares this port with the CPU.
	reg rom=0; wire ras,rsel,rrd,rwo,rnr; wire [1:0] rbe; wire [22:1] raa; wire [15:0] rwd,rq;
	wire [28:0] ma; wire [7:0] mbc,mbe; wire mr,mw; wire [63:0] mwd;
`ifdef ADF_TEST
    wire mwt,mv; wire [63:0] md;
`else
    reg mwt=0,mv=0; reg [63:0] md=0;
`endif
	rom_ch96 romc(.clk_28(clk28),.rst(rst_ext),.as(ras),.sel(rsel),.rd(rrd),.wr_ok(rwo),.be(rbe),.addr(raa),.wdata(rwd),.nrdy(rnr),.q(rq),.clk_114(clk114),
		.m_address(ma),.m_burstcount(mbc),.m_read(mr),.m_write(mw),.m_writedata(mwd),.m_byteenable(mbe),.m_waitrequest(mwt),.m_readdata(md),.m_readdatavalid(mv));
`ifdef ADF_TEST
`include "adf.vh"
`else
    reg [15:0] ddr[0:4194303]; integer lat=0, bl=0, bb, nmiss=0; reg [22:3] la3;      // 8 MB window, one word per entry
	always @(posedge clk114) begin mwt<=($urandom%4)==0; mv<=0;
		if(mr&&!mwt) begin if(bl!=0) $display("DDR model: read while busy"); la3<=ma[19:0]; bl<=mbc; nmiss<=nmiss+1; lat<=15+$urandom%32+(($urandom%32)==0?100:0); if(ma[28:20]!=9'b0001_1_00_01) $display("DDR model: address %h",ma); end
		else if(bl!=0) begin if(lat!=0) lat<=lat-1; else begin mv<=1; md<={ddr[{la3,2'd3}],ddr[{la3,2'd2}],ddr[{la3,2'd1}],ddr[{la3,2'd0}]}; la3<=la3+1; bl<=bl-1; end end
		if(mw&&!mwt) for(bb=0;bb<4;bb=bb+1) begin if(mbe[2*bb+1]) ddr[{ma[19:0],bb[1:0]}][15:8]<=mwd[16*bb+8 +: 8]; if(mbe[2*bb]) ddr[{ma[19:0],bb[1:0]}][7:0]<=mwd[16*bb +: 8]; end
	end
`endif
    // ---- the bridge under test
	wire brd,bwe,bry,bqv; wire [1:0] bln,bbe,bqi; wire [22:0] bad_; wire [31:0] bdi; wire [15:0] bq; wire cb,cd,cf; reg pinit=1;
	chipram_ch96 bridge(.clk(clk),.rst(cb),.cck(cck),.pk_dma(kd),.pk_dma_we(kdw),.pk_dma_dsk(kdd),.pk_dma_addr(kda),.pk_dma_len(kdl),.pk_dma_data(kdt),
		.pk_cpu(kc),.pk_cpu_rd(kcr),.pk_cpu_be(kcb),.pk_cpu_long(kcl),.slot_dma_we(sdw),.ram_address(ra[22:1]),.ram_data(rd16),.ram_data2(cdi2),
		.rdata(br),.rdata48(b48),.rdata2(br2),.m_rd(brd),.m_we(bwe),.m_len(bln),.m_addr(bad_),.m_be(bbe),.m_din(bdi),.m_ready(bry),.m_q(bq),.m_qvalid(bqv),.m_qidx(bqi),.overrun(ovr));
	reg clk50=0; always #10 clk50=~clk50; real phi=1.101; reg cap=0; always @(clk) cap <= #(phi) clk;
	wire pen,upd; reg pdone=1; always @(posedge pen) begin @(posedge clk50); pdone=0; phi=phi+(upd?0.22026:-0.22026); #25 pdone=1; end
	wire r1,w1,r2,w2,y1,y2,rt,ru,dt; wire [22:0] pca; wire [1:0] pcw; wire [15:0] pci,o1,o2; wire [2:0] cc_,cst_; wire n1,n2; wire [3:0] so1,se1,si1,so2,se2,si2;
`ifdef TEST_RAM2
`include "ram2.vh"
`endif
	psram_pair #(.PWRUP_CYCLES(2000),.RST_CYCLES(400),.MID_CYCLES(20)) pair(.clk(clk),.clk_cap(cap),.init(pinit),.cap_sel(cc_),.rd(brd),.we(bwe),.len(bln),.addr(bad_),.be(bbe),.din(bdi),.ready(bry),
`ifdef TEST_RAM2
        .q(rescue_q),.qvalid(rescue_v),.qidx(rescue_idx),
`else
        .q(bq),.qvalid(bqv),.qidx(bqi),
`endif
		.cal_busy(cb),.cal_addr(pca),.cal_wtbt(pcw),.cal_din(pci),.cal_rd1(r1),.cal_we1(w1),.cal_rd2(r2),.cal_we2(w2),.cal_ready1(y1),.cal_ready2(y2),.cal_dout1(o1),.cal_dout2(o2),
		.ce1_n(n1),.sio1_out(so1),.sio1_oe(se1),.sio1_in(si1),.ce2_n(n2),.sio2_out(so2),.sio2_oe(se2),.sio2_in(si2));
	psram_cal3 #(.BASE_ADDR(23'h3f0000),.N_WORDS(4),.PASSES(1),.S(16)) cal(.clk(clk),.rst_n(~pinit),.recal(1'b0),.ready1(y1),.dout1(o1),.rd1(r1),.we1(w1),.ready2(y2),.dout2(o2),.rd2(r2),.we2(w2),
		.addr(pca),.wtbt(pcw),.din(pci),.cap_c(cc_),.dps_req_tgl(rt),.dps_req_up(ru),.dps_done_tgl(dt),.dps_err(1'b0),.clk_det(1'b0),.busy(cb),.done(cd),.fail(cf),.c_star(cst_));
	psram_dps dps(.scanclk(clk50),.rst_n(~pinit),.req_tgl(rt),.req_up(ru),.done_tgl(dt),.phase_en(pen),.updn(upd),.phase_done(pdone));
	pads p1(.sclk(clk),.ce_n(n1),.o(so1),.oe(se1),.i(si1)); pads p2(.sclk(clk),.ce_n(n2),.o(so2),.oe(se2),.i(si2));
	reg iof=0, ios=0; reg [15:0] iod=0; wire hs,vs; wire [7:0] r,g,b; wire [14:0] al,ar;
	minimig dut(.cpu_address(ca),.cpu_data(cdo),.cpudata_in(cdi),._cpu_ipl(ipl),._cpu_as(cas),._cpu_uds(cuds),._cpu_lds(clds),.cpu_r_w(crw),.cpu_long(clong),._cpu_pk_uds(pku),._cpu_pk_lds(pkl),.pk_dma(kd),.pk_dma_we(kdw),.pk_dma_dsk(kdd),.pk_dma_addr(kda),.pk_dma_len(kdl),.pk_dma_data(kdt),.pk_cpu(kc),.pk_cpu_rd(kcr),.pk_cpu_be(kcb),.pk_cpu_long(kcl),.slot_dma_we(sdw),.rom_as(ras),.rom_sel(rsel),.rom_rd(rrd),.rom_wr_ok(rwo),.rom_be(rbe),.rom_addr(raa),.rom_wdata(rwd),.rom_nrdy(rom&rnr),.chip32_en(c32),.ram_long(rlong),
		._cpu_dtack(dtack),._cpu_reset(crst),._cpu_reset_in(nrsto),.nmi_addr(nmi),.cart_ar(1'b0),.ar_fetch(1'b0),
		.ram_data(rd16),.ramdata_in(rdi_m),.ram_address(ra),._ram_bhe(bhe),._ram_ble(ble),._ram_we(we),._ram_oe(oe),.chip48(c48_m),
		.rst_ext(rst_ext),.clk(clk28),.clk7_en(clk7_en),.clk7n_en(clk7n_en),.c1(c1),.c3(c3),.cck(cck),.eclk(eclk),.rxd(1'b1),.cts(1'b0),.dsr(1'b0),.cd(1'b0),.ri(1'b1),
		._joy1(16'hffff),._joy2(16'hffff),._joy3(16'hffff),._joy4(16'hffff),.joya1(16'd0),.joya2(16'd0),.mouse_btn(3'd0),.kms_level(1'b0),.kbd_mouse_type(2'd0),.kbd_mouse_data(8'd0),.rtc(65'd0),
		.IO_UIO(iof),.IO_FPGA(io_disk),.IO_STROBE(ios),.IO_DIN(iod),.IO_WAIT(iow),._hsync(hs),._vsync(vs),.red(r),.green(g),.blue(b),.ntsc(ntsc),.ldata(al),.rdata(ar),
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
		if(st==0) begin if(~oe) psel <= ~|ra[22:21] | (ra[22] & ~ra[21]) & ~(ra[20]&ra[19]); rdp<=~oe; lrd<=~oe&rlong; la<=wa; if(~we) begin if(~bhe) mem[wa][15:8]<=rd16[15:8]; if(~ble) mem[wa][7:0]<=rd16[7:0]; if(rlong) mem[{wa[22:2],1'b1}]<=cdi2; end end
		if(rdp) case(st) 9:rdi<=mem[la]; 11:begin c48[47:32]<=mem[wr4(la,1)]; if(lrd) rd2<=mem[wr4(la,1)]; end 13:c48[31:16]<=mem[wr4(la,2)]; 15:c48[15:0]<=mem[wr4(la,3)]; endcase
	end
	task host(input [3:0] c,input [7:0] v); begin @(negedge clk28); iof=1; iod={8'h00,4'hF,c}; ios=1; @(negedge clk28); ios=0; repeat(3) @(negedge clk28); iod={8'h00,v}; ios=1; @(negedge clk28); ios=0; repeat(3) @(negedge clk28); iof=0; repeat(3) @(negedge clk28); end endtask
	integer ii; reg [8*100:1] f; wire iow;
`ifndef ADF_TEST
    // Main's upload of the Kickstart: UIO_MM2_WR with a 32-bit address, then bytes, waiting on IO_WAIT
	task sb(input [7:0] v); begin iod={8'h00,v}; ios=1; @(negedge clk28); ios=0; @(negedge clk28); while(iow) @(negedge clk28); @(negedge clk28); end endtask
	task upload; begin @(negedge clk28); iof=1; sb(8'hF0); sb(8'h00); sb(8'h00); sb(8'hF8); sb(8'h00); for(ii=32'h3C0000;ii<32'h3C0000+4096;ii=ii+1) begin sb(mem[ii][15:8]); sb(mem[ii][7:0]); end iof=0; repeat(3) @(negedge clk28);
		bb_=0; repeat(400) @(posedge clk28); for(ii=32'h3C0000;ii<32'h3C0000+4096;ii=ii+1) if(ddr[ii]!==mem[ii]) bb_=bb_+1; $display("upload: 4096 words, %0d wrong in DDR3, word after it %h",bb_,ddr[32'h3C1000]); end endtask
	integer bb_;
`endif
    integer cc=2000, cpu_t=0, aga=0;
	initial begin
		if(!$value$plusargs("prog=%s",f)) $finish; $readmemh(f,mem); if(!$value$plusargs("ccks=%d",cc)) cc=100000; if(!$value$plusargs("cpu=%d",cpu_t)) cpu_t=0; if(!$value$plusargs("aga=%d",aga)) aga=0;
	`ifdef ADF_TEST
        rom=1;
        for (ii=0;ii<2048;ii=ii+4) dram.mem[64'h18f80000/8+ii/4] =
            {mem['h3c0003+ii],mem['h3c0002+ii],mem['h3c0001+ii],mem['h3c0000+ii]};
`else
        stock=$test$plusargs("stock"); rom=$test$plusargs("rom"); for(ii=0;ii<4194304;ii=ii+1) ddr[ii]=(ii>=32'h3C0000 && $test$plusargs("upload"))?16'hDEAD:mem[ii];
`endif
        #300 pinit=0; wait(cd);
		if (cf) $fatal(1,"PSRAM pair calibration failed");
		for(ii=0;ii<4194304;ii=ii+1) begin p1.mem.mem[ii]=mem[ii][15:8]; p2.mem.mem[ii]=mem[ii][7:0]; end
`ifdef TEST_RAM2
        for(ii=0;ii<1048576;ii=ii+4)
            ram2_mem.mem[64'h03400000+ii/4] = {mem[ii+3],mem[ii+2],mem[ii+1],mem[ii]};
`endif
		rst_n=1; repeat(40) @(posedge clk28);
		host(1,1); host(3,aga?8'h18:8'h08); host(4,cpu_t);
`ifdef ADF_TEST
        host(5,mb==8 ? 8'h33 : 8'h23); host(7,1);
        repeat(40) @(posedge clk28); rst_ext=0;
`else
        host(5,8'h0F); repeat(40) @(posedge clk28); rst_ext=0; if($test$plusargs("upload")) begin host(1,4); repeat(200) @(posedge clk28); upload; end
`endif
        host(1,0); repeat(40) @(posedge clk28); #1 dut.CONTROL1.rst_cnt=3'd4;   // the reset normally lasts 4 frames
	end
`include "check.vh"
	// disk DMA without a floppy: Paula's requests and data (sim_copies.sh) from a pseudo-random sequence that moves at any 7 MHz edge
	reg [15:0] lf=16'hACE1; always @(posedge clk28) if(clk7_en && !rst_ext) lf<={lf[14:0],lf[15]^lf[13]^lf[12]^lf[10]};
	reg nodsk=0; initial nodsk=$test$plusargs("nodsk");   // +nodsk: real software, no invented disk DMA
	wire fdl=|lf[2:0] & ~nodsk, fds=&lf[8:7];
	initial if($test$plusargs("dbg")) forever #64000 if(n>0) $display("n=%0d vpos=%0d dmacon=%h cop=%h state %b ir %h %h bplcon0 %h fmode %h vdiw %b ddf %h %h soft %b run %b",n,dut.AGNUS1.vpos,dut.AGNUS1.dmacon,dut.AGNUS1.address_cop,dut.AGNUS1.cp1.copper_state,dut.AGNUS1.cp1.ir1,dut.AGNUS1.cp1.ir2,dut.AGNUS1.bpd1.bplcon0,dut.AGNUS1.bpd1.fmode,dut.AGNUS1.bpd1.vdiwena,dut.AGNUS1.bpd1.ddfstrt,dut.AGNUS1.bpd1.ddfstop,dut.AGNUS1.bpd1.softena,dut.AGNUS1.bpd1.ddfrun);
endmodule

`ifndef PAD
`define PAD 5.0
`endif
module pads(input wire sclk,ce_n, input wire [3:0] o,oe, output reg [3:0] i=0);
	reg sd=0,cd=1; reg [3:0] od=0,oed=0; wire [3:0] sio, dv;
	// Keep individual transport delays shorter than one clock period.
	// With Verilator 5.032 the model can drop transitions from a delayed nonblocking
	// assignment when two writes to the net are in flight together.
	real step;
	initial begin
		if (!$value$plusargs("pad=%f", step)) step = `PAD;
		step = step / 3.0;
	end
	reg s1=0, s2=0, c1=1, c2=1;
	reg [3:0] o1=0, o2=0, e1=0, e2=0, i1=0, i2=0;
	always @(sclk) s1 <= #(step) sclk;
	always @(s1)   s2 <= #(step) s1;
	always @(s2)   sd <= #(step) s2;
	always @(ce_n) c1 <= #(step) ce_n;
	always @(c1)   c2 <= #(step) c1;
	always @(c2)   cd <= #(step+0.3) c2;
	always @(o)    o1 <= #(step) o;
	always @(o1)   o2 <= #(step) o1;
	always @(o2)   od <= #(step+0.3) o2;
	always @(oe)   e1 <= #(step) oe;
	always @(e1)   e2 <= #(step) e1;
	always @(e2)   oed <= #(step+0.3) e2;
	assign sio = (oed!=0) ? od : 4'bzzzz;
	always @(sio) i1 <= #(step) sio;
	always @(i1)  i2 <= #(step) i1;
	always @(i2)  i  <= #(step) i2;
	aps6404l_model #(.DEPTH(1<<22),.TACLK_NS(3.5),.TOH_NS(0.0),.WAIT_EB(5)) mem(.sclk(sd),.ce_n(cd),.sio(sio));
	realtime tr=0,cph=1e9; always @(posedge cd) tr=$realtime; always @(negedge cd) if(tr>0 && $realtime-tr<cph) cph=$realtime-tr;
endmodule
