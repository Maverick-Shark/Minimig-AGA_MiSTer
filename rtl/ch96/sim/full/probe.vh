	// For every CPU access to chip/slow RAM (cck=0 half): from which clk_28 edge of the previous
	// half (1..4) are grant, address, direction, lanes and data already those of the access?
	wire l_as=dut.CPU1.l_as, ta=dut.CPU1._ta_n, dbr=dut.dbr, dbs=dut.dbs;
	wire en=dut.CPU1.enable;
	wire [45:0] now={dut.cpu_address_out,dut.CPU1.lr_w,dut.CPU1.lr_w?2'b00:{pku,pkl},(dut.CPU1.lr_w?16'd0:dut.cpu_data_out),4'd0};
	reg [45:0] sn[1:4]; reg g1=0; integer falsep=0,late=0,lanebad=0; reg gr[1:4]; integer h=0,k,nr=0,nw=0,n=0,hist[0:1][0:5],gh[0:5],spec=0,dma=0,uds_late=0;
	integer nsl=0,nch=0,nro=0; reg [23:1] lastpc=0; reg d_ta=1;
	initial for(k=0;k<6;k=k+1) begin hist[0][k]=0;hist[1][k]=0;gh[k]=0; end
	// writes: first edge (1..4 previous half, 5.. = 1.. of the slot) from which lanes / data / address hold their final value
	reg [1:0] wl[1:8]; reg [15:0] wd[1:8]; reg [22:0] wad[1:8]; integer wh[0:2][0:9]; integer q; reg wrq=0;
	initial for(k=0;k<3;k=k+1) for(q=0;q<10;q=q+1) wh[k][q]=0;
	always @(negedge clk28) if(!rst_ext && crst) begin q=(cck?0:4)+pn; wl[q]={dut.CPU1.l_uds,dut.CPU1.l_lds}; wd[q]=dut.cpu_data_out; wad[q]=dut.cpu_address_out;
		if(!cck && pn==3) wrq = en && dbs && ~we;
		if(!cck && pn==4 && wrq) begin
			for(q=8;q>1 && wl[q-1]===wl[8];q=q-1); wh[0][q]=wh[0][q]+1; for(q=8;q>1 && wd[q-1]===wd[8];q=q-1); wh[1][q]=wh[1][q]+1; for(q=8;q>1 && wad[q-1]===wad[8];q=q-1); wh[2][q]=wh[2][q]+1; end end
	reg cq=0; reg [2:0] ph=0; reg [22:1] acc; reg any;
	always @(negedge clk28) begin cq<=cck; ph <= (cck!=cq)?1:ph+1; end          // 1..4 within a half
	wire [2:0] pn=(cck!=cq)?1:ph+1;
	always @(negedge clk28) if(!rst_ext && crst) begin
		if(cck) begin if(pn<=4) begin sn[pn]<=now; gr[pn]<= ~l_as & ta & ~(dbr&dbs) & ~dut.sel_cia; if(pn==1) d_ta<=ta; end end
		if(cck && pn==3 && dbr) dma=dma+1; if(cck && pn==1) g1<= ~l_as & ta & ~(dbr&dbs) & ~dut.sel_cia & dbs;
		if(!cck && pn==3) begin if(g1 && !en) falsep=falsep+1; if(!g1 && en && dbs) late=late+1; if(en && dbs && ~we && {pku,pkl}!={bhe,ble}) lanebad=lanebad+1; end
		if(!cck && pn==3) begin n=n+1;
			if(en && dbs && (~oe|~we)) begin
				for(k=1;k<=4 && sn[k]!==now;k=k+1);           // first edge with the final values
				hist[we?0:1][k]=hist[we?0:1][k]+1; if(we) nr=nr+1; else nw=nw+1;
				for(k=1;k<=4 && !gr[k];k=k+1); gh[k]=gh[k]+1; if(ra[22]&~&ra[21:19]) nsl=nsl+1; else nch=nch+1;
			end else if(en && ~oe) nro=nro+1;
		end
		if(n>=cc) begin
			$display("ccks %0d dma %0d | cpu reads %0d writes %0d (chip %0d slow %0d) rom %0d",n,dma,nr,nw,nch,nsl,nro);
			$display(" cpucfg %b  granted but no access %0d, access not granted at edge 1 %0d, early lanes wrong %0d",cpucfg,falsep,late,lanebad);
			$display(" reads  final from edge 1..4,later: %0d %0d %0d %0d %0d",hist[0][1],hist[0][2],hist[0][3],hist[0][4],hist[0][5]);
			$display(" writes final from edge 1..4,later: %0d %0d %0d %0d %0d",hist[1][1],hist[1][2],hist[1][3],hist[1][4],hist[1][5]);
			$display(" grant  known from edge 1..4,later: %0d %0d %0d %0d %0d",gh[1],gh[2],gh[3],gh[4],gh[5]); for(k=0;k<3;k=k+1) $display(" write %s final from edge: prev half %0d %0d %0d %0d | slot %0d %0d %0d %0d",k==0?"lanes":k==1?"data ":"addr ",wh[k][1],wh[k][2],wh[k][3],wh[k][4],wh[k][5],wh[k][6],wh[k][7],wh[k][8]); $finish; end
	end
	initial #400_000_000 begin $display("TIMEOUT n=%0d as=%b addr=%h rst=%b",n,cas,ca,crst); $finish; end
