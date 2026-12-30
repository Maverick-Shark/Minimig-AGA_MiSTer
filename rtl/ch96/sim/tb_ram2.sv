`timescale 1ns/1ps
// The pair has deterministic latency. The simulated HPS inserts arbitrary
// backpressure and gaps even within palette bursts. Check every byte.
module tb_ram2;
    reg clk=0, port_clk=0, audio=0, calibrated=0, pair_ready=0;
    always #3.5 clk=~clk;
    always #5 port_clk=~port_clk;
    always #20.35 audio=~audio;

    reg rd=0,we=0;
    reg [22:0] addr;
    reg [31:0] din;
    reg [1:0] be,len;
    wire ready, clear_write, bypass;
    wire [22:0] clear_addr;
    reg [15:0] pair_q;
    reg [1:0] pair_idx;
    reg pair_valid=0;
    wire [15:0] q;
    wire [1:0] idx;
    wire valid;
    wire [28:0] ca,pa,sa;
    wire [7:0] cb,cm,pb,pm,sb,seq_num;
    wire [63:0] cd,cq,pd,sq,alsa,pal;
    wire cr,cw,cwait,cv,pr,pw,sr,swait,sv,alsa_ready,pal_ready;
    reg [63:0] pq;
    reg pv=0, stall=0, force_stall=0;
    reg alsa_req=0,pal_req=0;
    localparam [28:0] BASE=29'h03400000, ALSA=29'h03330010, PAL=29'h03201000;
    ram2_chip #(.CLEAR_WORDS(32)) dut (
        .clk(clk),.calibrated(calibrated),.ready(ready),.rd(rd),.we(we),
        .addr(addr),.len(len),.be(be),.din(din),.pair_ready(pair_ready),
        .clear_addr(clear_addr),.clear_write(clear_write),.pair_valid(pair_valid),
        .pair_idx(pair_idx),.pair_q(pair_q),.valid(valid),.q(q),.idx(idx),
        .address(ca),.burstcount(cb),.byteenable(cm),.read(cr),.write(cw),
        .writedata(cd),.waitrequest(cwait),.readdata(cq),.readdatavalid(cv),.bypass(bypass)
    );
    ddr_svc svc (
        .clk(audio),.ram_waitrequest(swait),.ram_burstcnt(sb),.ram_addr(sa),
        .ram_readdata(sq),.ram_read_ready(sv),.ram_read(sr),.ram_bcnt(seq_num),
        .ch0_addr(ALSA),.ch0_burst(8'd1),.ch0_data(alsa),.ch0_req(alsa_req),.ch0_ready(alsa_ready),
        .ch1_addr(PAL),.ch1_burst(8'd128),.ch1_data(pal),.ch1_req(pal_req),.ch1_ready(pal_ready)
    );
    ram2_port port2 (
        .clk(port_clk),.chip_clk(clk),.audio_clk(audio),.svc_read(sr),.svc_address(sa),.svc_burst(sb),
        .svc_wait(swait),.svc_data(sq),.svc_valid(sv),
        .chip_address(ca),.chip_burst(cb),.chip_read(cr),.chip_write(cw),.chip_be(cm),
        .chip_wdata(cd),.chip_data(cq),.chip_valid(cv),.chip_wait(cwait),
        .address(pa),.burstcount(pb),.read(pr),.write(pw),.writedata(pd),.byteenable(pm),
        .waitrequest(stall),.readdata(pq),.readdatavalid(pv)
    );

    reg [63:0] mem[0:262143];
    reg [15:0] refmem[0:1048575];
    integer remaining=0,delay=0,latency=18,writes=0,reads=0,seen_pal=0,seen_alsa=0;
    integer j,clear_count=0,probes=0,hits=0;
    reg [28:0] ret;
    reg held=0;
    reg [110:0] previous;
    always @(posedge port_clk) begin
        if(held && {pr,pw,pa,pb,pm,pd}!==previous) $fatal(1,"Avalon changed under stall");
        held <= (pr || pw) && stall;
        previous <= {pr,pw,pa,pb,pm,pd};
        stall <= force_stall || $urandom_range(0,4)==0;
        pv <= 0;
        if(pr && pw) $fatal(1,"read plus write");
        if((pr || pw) && !stall) begin
            if(remaining) $fatal(1,"overlap");
            if(pa==ALSA || pa==PAL) begin
                if(pw || pb!=(pa==ALSA ? 1:128)) $fatal(1,"service command");
            end else if(pa<BASE || pa+pb>BASE+262144 || !pb || pb>2) $fatal(1,"range %h",pa);
            if(pr) begin
                ret=pa; remaining=pb; delay=latency; reads=reads+1;
            end else begin
                if(pb!=1) $fatal(1,"write burst");
                writes=writes+1;
                for(j=0;j<8;j=j+1) if(pm[j]) mem[pa-BASE][8*j+:8] <= pd[8*j+:8];
            end
        end else if(remaining) begin
            if(delay) delay=delay-1;
            else if($urandom_range(0,4)!=0) begin
                pv <= 1;
                pq <= ret>=BASE ? mem[ret-BASE] : {35'b0,ret};
                remaining=remaining-1; ret=ret+1;
            end
        end
    end
    always @(posedge clk) begin
        if(clear_write) begin
            if(clear_addr!==clear_count*2) $fatal(1,"clear sequence");
            clear_count=clear_count+1;
        end
    end
    always @(negedge audio) begin
        if(pal_ready) begin
            if(pal!==PAL+seen_pal || seq_num!==seen_pal) $fatal(1,"palette beat %0d",seen_pal);
            seen_pal=seen_pal+1;
        end
        if(alsa_ready) begin
            if(alsa!==ALSA || seq_num!==0) $fatal(1,"audio");
            seen_alsa=seen_alsa+1;
        end
    end
    task ticks(input integer n);
        repeat(n) @(negedge clk);
    endtask
    task store_word(input [19:0] a,input [1:0] mask,input [31:0] d,input integer two);
        begin
            addr=a; din=d; be=mask; len=two; we=1;
            ticks(1); we=0;
            if(two || mask[1]) refmem[a][15:8]=d[31:24];
            if(two || mask[0]) refmem[a][7:0]=d[23:16];
            if(two) refmem[a+1]=d[15:0];
            ticks(15);
        end
    endtask
    task fetch(input [22:0] a,input [1:0] size,input integer expected_hit);
        integer t,n,start,used,source;
        begin
            start=(a & ((1<<20)-1)) & ~((1<<size)-1);
            addr=a;len=size;rd=1;used=0;
            ticks(1);rd=0;
            source=dut.hit;
            if(expected_hit>=0 && source!==expected_hit) $fatal(1,"hit %0d expected %0d at %h",source,expected_hit,a);
            probes=probes+1; hits=hits+source;
            for(t=1;t<=31;t=t+1) begin
                n=(t-21)/2;
                pair_valid=(t>=21 && t[0] && n<(1<<size));
                if(pair_valid) begin
                    pair_idx=n;
                    pair_q=source ? 16'hdead : refmem[start+n];
                end
                #1;
                if(valid) begin
                    if(t!=(source?(size==1?16:12):21)+used*2 || idx!==used || q!==refmem[start+used])
                        $fatal(1,"data/order at %h t%0d got %h expected %h",a,t,q,refmem[start+used]);
                    used=used+1;
                end
                ticks(1);
            end
            if(used!=(1<<size)) $fatal(1,"word count");
        end
    endtask
    integer i;
    integer iterations=256;
    initial begin
        if($test$plusargs("stress")) iterations=16384;
        for(i=0;i<32;i=i+1) refmem[i]=0;
        for(i=0;i<8;i=i+1) mem[i]='1;
        ticks(5); calibrated=1;
        repeat(16) begin pair_ready=1; ticks(1); pair_ready=0; ticks(14); end
        ticks(40);
        if(!ready || clear_count!=16 || bypass || writes!=16) $fatal(1,"cold clear");
        for(i=0;i<8;i=i+1) if(mem[i]!==0) $fatal(1,"uncleared");
        // A paired transfer always writes both bytes, regardless of be.
        store_word(0,0,32'h01234567,1);
        store_word(2,3,32'h89abcdef,1);
        store_word(7,3,32'hfedc0000,0);
        ticks(16);
        fetch(3,2,0); ticks(25);
        fetch(3,2,1); fetch(7,0,1); fetch(2,1,1);
        store_word(2,2,32'hbe000000,0);
        store_word(1,1,32'h00340000,0);
        ticks(32); fetch(0,2,0); ticks(32); fetch(0,2,1);
        fetch(23'h200000,0,0); // Slow RAM never aliases Chip RAM
        store_word(20'hffffe,3,32'h13572468,1);
        ticks(10); fetch(20'hfffff,0,0); ticks(60); fetch(20'hfffff,0,1);
        latency=65;
        fetch(16,0,0); store_word(16,3,32'h600d0000,0);
        ticks(150); fetch(16,0,0); ticks(130); fetch(16,0,1);
        latency=18;
        // A 128-beat service burst, an audio request behind it, and CPU writes.
        @(negedge audio); pal_req=1; repeat(6) @(negedge audio); alsa_req=1;
        @(negedge clk);
        for(i=0;i<40;i=i+1) store_word(i%32,3,$urandom,0);
        ticks(700);
        if(seen_pal!=128 || seen_alsa!=1 || bypass) $fatal(1,"service %0d/%0d",seen_pal,seen_alsa);
        for(i=0;i<iterations;i=i+1) begin
            if(iterations>256) latency=$urandom_range(2,106);
            if($urandom_range(0,2)==0) store_word($urandom_range(0,31),$urandom_range(1,3),$urandom,0);
            else fetch($urandom_range(0,31),$urandom_range(0,2),-1);
        end
        ticks(600);
        for(i=0;i<32;i=i+1)
            if(mem[i/4][16*(i%4)+:16]!==refmem[i]) $fatal(1,"stale mirror at %0d",i);
        if(bypass) $fatal(1,"unexpected bypass");
        force_stall=1;
        for(i=0;i<40;i=i+1) store_word(2,3,$urandom,0);
        if(!bypass) $fatal(1,"overflow did not disable cache");
        force_stall=0; ticks(600); fetch(2,0,0);
        // The bypass must be sticky while calibrated. Recover only after
        // another cold clear and verify no stale cache entry survives.
        if(!bypass) $fatal(1,"premature bypass recovery");
        calibrated=0; ticks(10);
        if(ready || bypass || !dut.empty || dut.live!==0) $fatal(1,"recalibration");
        clear_count=0; latency=18; calibrated=1;
        repeat(16) begin pair_ready=1; ticks(1); pair_ready=0; ticks(14); end
        ticks(40);
        if(!ready || clear_count!=16 || bypass) $fatal(1,"reinitialization");
        for(i=0;i<32;i=i+1) refmem[i]=0;
        for(i=0;i<8;i=i+1) if(mem[i]!==0) $fatal(1,"uncleared after bypass");
        fetch(2,0,0); ticks(50); fetch(2,0,1);
        $display("PASS RAM2 %0d reads, %0d hits, %0d HPS writes, palette=%0d ALSA=%0d, overflow fallback",probes,hits,writes,seen_pal,seen_alsa);
        $finish;
    end
    initial #20000000 $fatal(1,"test timeout");
endmodule
