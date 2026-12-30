`timescale 1ns/1ps
// Exercise the real pair/reset wiring. Shorten calibration and optionally
// shorten the clear. Put the calibration scratch beyond the guard words.
module tb_ram2_cold #(parameter integer WORDS=1024);
    reg clk=0, clk50=0, locked=0, cap=0;
    always #(`T_NS/2) clk=~clk;
    always #10 clk50=~clk50;
    real phi=0.156 * `T_NS;
    always @(clk) cap <= #(phi) clk;
    wire pen,upd,rt,ru,dt,err,ready,cs1,cs2;
    reg pdone=1;
    always @(posedge pen) begin
        @(posedge clk50);
        pdone=0;
        phi=phi+(upd ? 1 : -1)*`T_NS/32;
        #25 pdone=1;
    end
    wire [3:0] so1,se1,si1,so2,se2,si2;
    wire [28:0] ca;
    wire [7:0] cb,cm;
    wire cw,cr;
    wire [63:0] cd;
    wire chip_wait;
    reg port_clk=0, waitreq=0;
    always #5 port_clk=~port_clk;
    wire [28:0] pa;
    wire [7:0] pb,pm;
    wire pw,pr;
    wire [63:0] pd;
    ram2_port port2 (
        .clk(port_clk),.chip_clk(clk),.audio_clk(clk50),
        .svc_read(1'b0),.svc_address(29'd0),.svc_burst(8'd0),
        .chip_address(ca),.chip_burst(cb),.chip_read(cr),.chip_write(cw),.chip_be(cm),
        .chip_wdata(cd),.chip_wait(chip_wait),
        .address(pa),.burstcount(pb),.read(pr),.write(pw),.writedata(pd),.byteenable(pm),
        .waitrequest(waitreq),.readdata(64'b0),.readdatavalid(1'b0)
    );
    chipram_top_ch96 dut (
        .clk_ram(clk),.clk_cap(cap),.locked(locked),.ready(ready),.cck(1'b0),
        .pk_dma(1'b0),.pk_dma_we(1'b0),.pk_dma_dsk(1'b0),.pk_dma_addr(22'd0),.pk_dma_len(2'd0),.pk_dma_data(16'd0),
        .pk_cpu(1'b0),.pk_cpu_rd(1'b0),.pk_cpu_be(2'b0),.pk_cpu_long(1'b0),.slot_dma_we(1'b0),
        .ram_address(22'd0),.ram_data(16'd0),.ram_data2(16'd0),
        .dps_req_tgl(rt),.dps_req_up(ru),.dps_done_tgl(dt),.dps_err(err),
        .ce1_n(cs1),.ce2_n(cs2),.sio1_out(so1),.sio1_oe(se1),.sio1_in(si1),
        .sio2_out(so2),.sio2_oe(se2),.sio2_in(si2),
        .chip_address(ca),.chip_burst(cb),.chip_be(cm),.chip_write(cw),.chip_read(cr),
        .chip_wdata(cd),.chip_wait(chip_wait),.chip_valid(1'b0),.chip_data(64'b0)
    );
    defparam dut.mirror.CLEAR_WORDS=WORDS;
    defparam dut.cal.BASE_ADDR=WORDS+256, dut.cal.N_WORDS=4, dut.cal.PASSES=1;
    defparam dut.pair.PWRUP_CYCLES=2000, dut.pair.RST_CYCLES=400, dut.pair.MID_CYCLES=20;
    psram_dps dps(.scanclk(clk50),.rst_n(locked),.req_tgl(rt),.req_up(ru),
        .done_tgl(dt),.err(err),.phase_en(pen),.updn(upd),.phase_done(pdone));
    pads #(.BACK(`D_BACK)) p1(.sclk(clk),.ce_n(cs1),.o(so1),.oe(se1),.i(si1));
    pads #(.BACK(`D_BACK)) p2(.sclk(clk),.ce_n(cs2),.o(so2),.oe(se2),.i(si2));
    defparam p1.mem.DEPTH=WORDS+512, p2.mem.DEPTH=WORDS+512;
    integer n=0,i;
    always @(posedge port_clk) begin
        waitreq <= ($urandom_range(0,3)==0);
        if(pr) $fatal(1,"spurious read");
        if(pw && !waitreq) begin
            if(pa!==29'h03400000+n/2 || pb!==1 || pm!==(n%2 ? 8'hf0 : 8'h0f) || pd!==0)
                $fatal(1,"clear beat %0d addr %h be %h",n,pa,pm);
            n=n+1;
        end
    end
    initial begin
        repeat(30) @(negedge clk);
        for(i=0;i<WORDS+2;i=i+1) begin p1.mem.mem[i]=8'haa; p2.mem.mem[i]=8'h55; end
        locked=1;
        wait(ready);
        repeat(40) @(negedge clk);
        if(n!=WORDS/2 || dut.mirror.bypass || !dut.calibrated) $fatal(1,"ready at beat %0d",n);
        for(i=0;i<WORDS+2;i=i+1)
            if({p1.mem.mem[i],p2.mem.mem[i]}!==(i<WORDS ? 16'h0000 : 16'haa55))
                $fatal(1,"cold PSRAM word %0d",i);
        $display("PASS RAM2 cold boot, %0d paired writes, guard words intact, C=%0d",n,dut.cap_c);
        $finish;
    end
    initial #100000000 $fatal(1,"cold boot stalled");
endmodule
