`timescale 1ns/1ps
// Checks the pk_* look-ahead of agnus.v against the DMA slot that follows, with random
// copper lists, blits, sprites, bitplanes, audio, disk and CPU register writes.
// Run with rtl/ch96/sim/run_lookahead.sh.   +ccks=n  +ocs  +beam (also VPOSW/VHPOSW/VBSTOP writes)
module tb;
reg clk=0; always #17.62 clk=~clk;
reg rst_n=0, reset=1;
wire clk7_en,clk7n_en,c1,c3,cck; wire [9:0] eclk;
amiga_clk ac(.clk_28(clk),.clk7_en(clk7_en),.clk7n_en(clk7n_en),.c1(c1),.c3(c3),.cck(cck),.eclk(eclk),.reset_n(rst_n));
reg aga=1, hwr=0,lwr=0,rd=0,aen=0; reg [8:1] ra=0; reg [15:0] wd=0;
reg [3:0] admal=0, admas=0; reg dd=0, ds=0, bls=0, fs=0, strp_d=0, beam=0;
wire [20:1] ao, pa; wire [8:1] rao; wire dbr,dbwe; wire [15:0] dout, pdat; wire strp, pdbr, pmem, pwe; wire [1:0] plen;
reg [15:0] mem[0:1048575];
wire cpuw = hwr|lwr;
wire [15:0] din = dbr ? (dbwe ? dout : mem[ao]) : cpuw ? wd : 16'hffff;     // a CPU read of a write-only register writes FFFF
agnus dut(.clk(clk),.clk7_en(clk7_en),.reset(reset),.cck(cck),.aen(aen),.rd(rd),.hwr(hwr),.lwr(lwr),.data_in(din),.data_out(dout),
 .address_in(ra),.address_out(ao),.reg_address_out(rao),.dbr(dbr),.dbwe(dbwe),.strhor_paula(strp),
 .pk_dbr(pdbr),.pk_mem(pmem),.pk_we(pwe),.pk_address(pa),.pk_len(plen),.pk_data(pdat),
 .audio_dmal(admal),.audio_dmas(admas),.disk_dmal(dd),.disk_dmas(ds),.bls(bls),.ntsc(1'b0),.a1k(1'b0),.ecs(1'b1),.aga(aga),.floppy_speed(fs));
integer i,L=300000,x,setup=0,k;
function [8:0] pool(input integer k); case(k)
0:pool=9'h096; 1:pool=9'h0E0; 2:pool=9'h0E2; 3:pool=9'h0EC; 4:pool=9'h0EE; 5:pool=9'h120; 6:pool=9'h122; 7:pool=9'h12C; 8:pool=9'h12E;
9:pool=9'h100; 10:pool=9'h1FC; 11:pool=9'h092; 12:pool=9'h094; 13:pool=9'h108; 14:pool=9'h10A; 15:pool=9'h140; 16:pool=9'h142; 17:pool=9'h148; 18:pool=9'h14A;
19:pool=9'h040; 20:pool=9'h042; 21:pool=9'h048; 22:pool=9'h04A; 23:pool=9'h050; 24:pool=9'h052; 25:pool=9'h054; 26:pool=9'h056; 27:pool=9'h058; 28:pool=9'h08E; 29:pool=9'h090;
30:pool=9'h020; 31:pool=9'h022; 32:pool=9'h0A0; 33:pool=9'h0A2; 34:pool=9'h180; 35:pool=9'h084; 36:pool=9'h086; 37:pool=9'h08A; 38:pool=9'h02E; 39:pool=9'h04C; 40:pool=9'h04E;
41:pool=9'h062; 42:pool=9'h064; 43:pool=9'h070; 44:pool=9'h072; 45:pool=9'h074; 46:pool=9'h0E4; 47:pool=9'h0E6; 48:pool=9'h0FC; 49:pool=9'h0FE; 50:pool=9'h134; 51:pool=9'h136;
52:pool=beam?9'h02A:9'h096; 53:pool=beam?9'h02C:9'h1FC; 54:pool=beam?9'h1CE:9'h058; default:pool=9'h058; endcase endfunction
function [15:0] val(input [8:0] r,input integer x); case(r)
9'h096: val=x[15]?16'h83F0:((x[0]?16'h8000:16'h0000)|(x[1]?16'h0040:0)|(x[2]?16'h0020:0)|(x[11:8]==0?16'h0400:0)|(x[4:2]==0?16'h0100:0)|(x[7:4]==0?16'h0080:0));
9'h100: val={x[0],x[3:1],7'd0,x[4],4'd0}; 9'h1FC: val={x[15],11'd0,x[3:0]};
9'h092: val={8'd0,x[4:0],3'd0}&16'h0018|16'h0018; 9'h094: val=16'h00D0; 9'h08E: val=16'h2c81; 9'h090: val=16'h2cc1;
9'h082,9'h086: val=x[15:0]&16'hfffc; 9'h058: val={4'd0,x[5:0],x[11:6]&6'h0f}; 9'h042: val=x[8:5]==0 ? x[15:0] : {x[15:12],9'd0,x[2:0]&3'b110};
9'h02A: val=x[8:0]&16'h0001; 9'h02C: val={x[15:8],8'h00}|(x[7:0]%8'hE0); 9'h1CE: val=16'h0010|x[4:0]; 
default: val=x[15:0]; endcase endfunction
initial begin
 beam=$test$plusargs("beam"); if(!$value$plusargs("ccks=%d",L)) L=300000; if($test$plusargs("ocs")) aga=0;
 for(i=0;i<1048576;i=i+2) begin : cl integer q; reg [8:0] r; q=$urandom%64;
   if(q<56) begin r=pool(q); if(r==9'h08A) r=9'h180; if(r<9'h040) r=9'h180; mem[i]={7'd0,r}; mem[i+1]=val(r,$urandom); end
   else begin mem[i]=($urandom&16'hfffe)|1; mem[i+1]=16'h80fe|($urandom&1); end end
 #200 rst_n=1; #3000 @(posedge clk) reset=0;
end
reg qd[0:1],qm[0:1],qw[0:1]; reg [20:1] qa[0:1]; reg [1:0] ql[0:1]; reg [15:0] qt[0:1];
integer bad=0,ncck=0,cv[0:8],regw=0,after=0; reg cw=0; reg [8:0] rr; reg [1:0] fm,el; reg free=0, started=0; integer t0=0,y,dskskip=0;
initial for(i=0;i<9;i=i+1) cv[i]=0;
task pk(input integer k); begin qd[k]=pdbr;qm[k]=pmem;qw[k]=pwe;qa[k]=pa;ql[k]=plen;qt[k]=pdat; end endtask
always @(posedge clk) if(clk7_en && !reset) begin #1;
 aen=0;hwr=0;lwr=0;rd=0;
 if(!cck) begin
   cw=0; if(strp_d) begin admal=$urandom;admas=$urandom;fs=$urandom; end
   x=$urandom; y=$urandom;
   if(y[2:0]==0) dd=~dd; if(y[6:3]==0) ds=~ds;   // the FIFO moves at any 7 MHz edge
   if(ncck-t0>=1500) begin setup=0; t0=ncck; end // restart copper, DMA and display
   if(free) begin
     if(setup<12) begin case(setup) 0:begin rr=9'h096;wd=16'h07f0;end 1:begin rr=9'h080;wd=$urandom&1;end 2:begin rr=9'h082;wd=$urandom&16'hfffc;end 3:begin rr=9'h100;wd=16'h7000;end
        4:begin rr=9'h08e;wd=16'h2c81;end 5:begin rr=9'h090;wd=16'h2cc1;end 6:begin rr=9'h092;wd=16'h38;end 7:begin rr=9'h094;wd=16'hd0;end 8:begin rr=9'h1fc;wd=16'hf;end 9:begin rr=9'h040;wd=16'h0fca;end 10: begin rr=9'h088;wd=0;end default:begin rr=9'h096;wd=16'h83f0;end endcase
        setup=setup+1; aen=1;hwr=1;lwr=1;ra=rr[8:1];cw=1; end
     else if(x[1:0]==0) begin rr=pool((x>>4)%56); wd=val(rr,$urandom); aen=1; if(x[30:27]==0) rd=1; else begin hwr=1;lwr=1; end ra=rr[8:1];cw=1; regw=regw+1; end
   end
   #38 pk(0);                                   // just after the first 28 MHz edge of the half slot
   #60 pk(1);
 end else begin
   y=$urandom; if(y[2:0]==0) dd=~dd; if(y[6:3]==0) ds=~ds;
   if(setup<12) bls=1; else if(y[9:7]==0) bls=~bls; strp_d=strp; ncck=ncck+1;
   #2; if(setup>=12) started=1; if(started) begin
     // a disk slot whose request changed at its start is taken but transfers nothing
     if(dut.dma_dsk && rao==8'hFF) begin dskskip=dskskip+1; qw[0]=dbwe; qw[1]=dbwe; end
     fm = dut.dma_dsk|dut.dma_ref|dut.dma_aud ? 0 : dut.dma_bpl ? dut.bpd1.fmode[1:0] : dut.dma_spr ? dut.spr1.fmode[3:2] : 0;
     el = fm==0 ? 0 : fm==3 ? 2 : ao[1] ? 2 : 1;
     for(i=0;i<2;i=i+1) if(qd[i]!==dbr || (dbr && (qm[i]!==(dut.dma_dsk||!dut.dma_ref) || qw[i]!==dbwe || (qm[i] && qa[i]!==ao) || ql[i]!==el || (dbwe && !dut.dma_dsk && qt[i]!==dout)))) begin
       bad=bad+1; if(bad<=6) $display("MISMATCH pk%0d hpos=%0d reg=%h/%b dbr %b/%b mem %b we %b/%b a %h/%h len %0d/%0d d %h/%h blt=%h",i,dut.hpos,rr,cw,qd[i],dbr,qm[i],qw[i],dbwe,qa[i],ao,ql[i],el,qt[i],dout,dut.bl1.blt_state); end
     if(cw) after=after+1;
     if(dbr) begin if(dut.dma_dsk) cv[0]=cv[0]+1; else if(dut.dma_ref) cv[1]=cv[1]+1; else if(dut.dma_aud) cv[2]=cv[2]+1; else if(dut.dma_bpl) cv[3]=cv[3]+1;
       else if(dut.dma_spr) cv[4]=cv[4]+1; else if(dut.dma_cop) cv[5]=cv[5]+1; else if(dbwe) cv[7]=cv[7]+1; else cv[6]=cv[6]+1; if(el!=0) cv[8]=cv[8]+1; end
   end
   #60 free=!dbr;
   if(ncck>=L) begin
     $display("aga=%0d beam=%0d ccks=%0d regwrites=%0d | dsk %0d ref %0d aud %0d bpl %0d spr %0d cop %0d bltrd %0d bltwr %0d bursts %0d",aga,beam,ncck,regw,cv[0],cv[1],cv[2],cv[3],cv[4],cv[5],cv[6],cv[7],cv[8]);
     $display("disk slots left unused %0d",dskskip);
     $display("mismatches %0d RESULT: %s",bad,bad?"FAIL":"PASS"); $finish; end
 end end
endmodule
