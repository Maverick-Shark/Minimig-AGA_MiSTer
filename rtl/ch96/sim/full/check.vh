	// Compare what the chipset gets from the bridge with the reference memory at the edges where
	// the stock logic uses it: CPU word (!c1 & c3 in its half), CPU second word (stage 3),
	// Agnus' word (end of its half), chip48 (middle of the next half, only the words FMODE uses).
	integer nrom=0, ndk=0, n=0, bad=0, ncr=0, ncw=0, nlr=0, nlw=0, ndr=0, nd48=0, ndw=0, k, slackc=1000, slackd=1000; reg [63:0] h=64'hcbf29ce484222325, hv=64'hcbf29ce484222325;
	reg [2:0] ph=0; reg cq=0; reg run=0; wire [2:0] pn=(cck!=cq)?1:ph+1; reg w48=0; reg [1:0] f48=0; reg lr=0, lr2=0;
	integer ck=0, tw=0, t48=0, slack48=1000; reg [15:0] bq0=0; reg [47:0] b480=0;        // clk_ram edges since the bridge output last changed
	always @(posedge clk) begin ck<=ck+1; bq0<=br; if(bq0!==br) tw<=ck; b480<=b48; if(b480!==b48) t48<=ck; end
	task cmp(input [63:0] a, input [63:0] b, input [8*12:1] what); if(a!==b) begin bad=bad+1; if(bad<=8) $display("DIFF %0s n=%0d hpos=%0d addr=%h got %h want %h",what,n,dut.AGNUS1.hpos,{ra,1'b0},a,b); end endtask
	wire [1:0] bf=dut.AGNUS1.bpd1.fmode[1:0], sf=dut.AGNUS1.spr1.fmode[3:2];
	always @(posedge clk28) if(!rst_ext) begin       // pre-edge values: what a register would take at this edge
		cq<=cck; ph<=pn;
		h <= {h[62:0],h[63]} ^ {ra,oe,we,bhe,ble,cas,crw,ca[8:1],dut.reg_address}; hv <= {hv[62:0],hv[63]} ^ {r,g,b,hs,vs,al,ar[9:0]};
		if(run) begin
			if(!cck && !c1 && c3 && dut.CPU1.enable && ~oe && !psel) begin nrom=nrom+1; cmp(rdi_m,rdi,"rom read"); end
			if(!cck && !c1 && c3 && dut.CPU1.enable && ~oe && psel) begin ncr=ncr+1; cmp(br,rdi,"cpu read"); if(ck-tw+1<slackc) slackc=ck-tw+1; lr<=rlong; if(rlong) nlr=nlr+1; end
			if(!cck && pn==4) begin if(~we && dut.CPU1.enable) begin ncw=ncw+1; if(rlong) nlw=nlw+1; end end
			// the second word, at every clk_28 edge from the end of its half slot to the next CPU access
			if(!cck && pn==4) begin if(lr) lr2<=1; lr<=0; end else if(!cck && dut.CPU1.enable) lr2<=0;
			if((!cck && pn==4 && lr) || (cck && lr2)) cmp(br2,rd2,"cpu word 2");
			if(cck && clk7_en && dut.dbr && ~oe && dut.reg_address!=8'hFF) begin ndr=ndr+1; cmp(br,rdi,"dma read"); if(ck-tw+1<slackd) slackd=ck-tw+1;
				w48<=(dut.AGNUS1.dma_bpl && !(dut.AGNUS1.dma_dsk|dut.AGNUS1.dma_ref|dut.AGNUS1.dma_aud) || dut.AGNUS1.dma_spr && !dut.AGNUS1.dma_bpl && !(dut.AGNUS1.dma_dsk|dut.AGNUS1.dma_ref|dut.AGNUS1.dma_aud)); f48<=dut.AGNUS1.dma_bpl?bf:sf; end
			if(cck && clk7_en && dut.dbr && ~we) begin ndw=ndw+1; if(dut.AGNUS1.dma_dsk) ndk=ndk+1; end
			if(!cck && c1 && c3) begin if(w48 && f48!=0) begin nd48=nd48+1; if(ck-t48+1<slack48) slack48=ck-t48+1; if(f48==3) cmp(b48,c48,"chip48"); else cmp(b48[47:32],c48[47:32],"chip48 hi"); end w48<=0; end
		end
		if(cck && pn==1 && crst) begin run<=1; n=n+1; if(n>=cc) begin
			// the PSRAM contents against the reference, except the last accesses still in flight
			k=0; for(ii=0;ii<3145728;ii=ii+1) if({p1.mem.mem[ii],p2.mem.mem[ii]}!==mem[ii]) k=k+1;
			$display("cpu %b aga %0d ccks %0d | cpu rd %0d (long %0d) wr %0d (long %0d) | dma rd %0d wide %0d wr %0d (disk %0d) | C=%0d",cpucfg[1:0],aga,n,ncr,nlr,ncw,nlw,ndr,nd48,ndw,ndk,cst_);
			if(rom) $display(" rom reads %0d, DDR3 bursts %0d",nrom,nmiss);
			$display(" words that differ %0d, memory words that differ %0d, overrun %b, CE# high min %0.1f %0.1f, clk_ram from data to use: cpu %0d dma %0d wide %0d",bad,k,ovr,p1.cph,p2.cph,slackc,slackd,slack48);
			$display(" hash bus %h video/audio %h RESULT: %s",h,hv,(bad||nib||k>1||ovr||cf||p1.cph<18||p2.cph<18)?"FAIL":"PASS"); $finish; end end
	end
	initial #4_000_000_000 begin $display("RESULT: TIMEOUT n=%0d",n); $finish; end
	// +prog of real software: where the CPU is and what the chipset is set to, every 20000 colour clocks
	always @(posedge clk28) if($test$plusargs("where") && run && cck && pn==1 && n%20000==0) $display("n=%0d vpos %0d cpu a=%h dmacon %h intena %h cop1lc %h%h bplcon0 %h rd %0d wr %0d rom %0d bad %0d",n,dut.AGNUS1.vpos,{ca,1'b0},dut.AGNUS1.dmacon,dut.PAULA1.pi1.intena,dut.AGNUS1.cp1.cop1lch,{dut.AGNUS1.cp1.cop1lcl,1'b0},dut.AGNUS1.bpd1.bplcon0,ncr,ncw,nrom,bad);
	integer nt=0; always @(posedge clk28) if($test$plusargs("cop") && !rst_ext && clk7_en && nt<60) begin
		if(cck && dut.AGNUS1.dma_cop && dut.dbr) begin nt=nt+1; $display("COP n=%0d vpos %0d hpos %0d st %b a=%h ra=%h d=%h reg=%h cop1lc %h%h strobe %b%b",n,dut.AGNUS1.vpos,dut.AGNUS1.hpos,dut.AGNUS1.cp1.copper_state,dut.AGNUS1.address_cop,ra[22:1],rdi_m,{dut.reg_address,1'b0},dut.AGNUS1.cp1.cop1lch,dut.AGNUS1.cp1.cop1lcl,dut.AGNUS1.cp1.strobe1,dut.AGNUS1.cp1.strobe2); end
		if(!cck && dut.CPU1.enable && ~crw && ca[23:16]==8'hDF && ca[8:1]>=8'h40 && ca[8:1]<=8'h4B) $display("CPU n=%0d %h <= %h",n,{ca[8:1],1'b0},dut.cpu_data_out); end
	// a cache line replaced between DTACK and the use of the word
	integer nrep=0; always @(posedge clk28) if(run && rom && ras && rsel && rrd && !dut.CPU1._ta_n && romc.f_we && romc.f_a[10:3]==raa[10:3] && romc.f_a!=raa[22:3]) begin nrep=nrep+1; if(nrep<=3) $display("promised line %h replaced by %h at n=%0d",{raa[22:3],3'd0},{romc.f_a,3'd0},n); end
	// every instruction word the TG68K takes from chip RAM (rewritten code must be flushed before fetching)
	integer nif=0, nib=0; always @(posedge clk28) if(run && cachecfg[0] && |cpucfg[1:0] && cpu.clkena_p_throttled && cpu.cpustate_p==0 && cpu.cpu_addr_m[31:21]==0) begin nif=nif+1;
		if(cpu.cpu_din!==mem[cpu.cpu_addr_m[22:1]]) begin nib=nib+1; if(nib<=5) $display("RESULT: FAIL fetch %h got %h want %h n=%0d",cpu.cpu_addr_m,cpu.cpu_din,mem[cpu.cpu_addr_m[22:1]],n); end end
	final if(|cpucfg[1:0]) $display(" chip RAM instruction words %0d, wrong %0d, loop program passes %0d, last value %h",nif,nib,mem[22'h18000],mem[22'h18001]);
