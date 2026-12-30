    // Exercise Paula's actual host FIFO and the CPU's cached DDR port.
    // The test ROM programs CIAB, DSKPT, DSKLEN and DMACON, polls DSKBLK,
    // copies a raw Amiga MFM sector to Fast RAM and compares it in software.
    wire shared, long1, lw, ready_l, den, z2, busy, valid, re, we_ddr;
    wire [3:0] cacr;
    wire [15:0] wr_lo, rd_hi, rpd;
    wire [28:0] address;
    wire [63:0] din, dout;
    wire [7:0] be, count;
    wire rprdy;
    always @(posedge clk114) begin
        cyc <= crst && !div[1:0];
        rpcs <= ~(rprdy & cyc & cpucfg[1]) & rpsel;
    end
    ddram_ctrl ram(
        .sysclk(clk114), .reset_n(!rst_ext), .cache_rst(crst), .cache_inhibit(1'b0),
        .cpu_cache_ctrl(cacr), .dcache_sw_en(den),
        .DDRAM_BUSY(busy), .DDRAM_ADDR(address), .DDRAM_BURSTCNT(count),
        .DDRAM_DOUT(dout), .DDRAM_DOUT_READY(valid), .DDRAM_RD(re),
        .DDRAM_DIN(din), .DDRAM_BE(be), .DDRAM_WE(we_ddr),
        .cpuAddr(rpa), .cpuCS(rpcs && |rpa[28:26]), .cpustate(cst),
        .cpuL(rpl), .cpuU(rpu), .cpuWR(rpw), .cpuRD(rpd), .ramshared(shared),
        .cpuLong(lw && !rpa[1]), .ramready(rprdy), .cpuLong1(long1 && |rpa[28:26]),
        .cpuWR_lo(wr_lo), .cpuRD_hi(rd_hi), .ramready_l(ready_l),
        .dmaAddr('0), .dmaCS(1'b0), .dmaWE(1'b0), .dmaL(1'b0), .dmaU(1'b0),
        .dmaWR('0), .mem2_address(ma), .mem2_burstcount(mbc), .mem2_read(mr),
        .mem2_write(mw), .mem2_writedata(mwd), .mem2_byteenable(mbe),
        .mem2_readdata(md), .mem2_readdatavalid(mv), .mem2_waitrequest(mwt),
        .blt_barrier_req(1'b0)
    );
    ddr3_model #(.LAT(19)) dram(.clk(clk114), .busy(busy), .burstcnt(count), .addr(address),
        .dout(dout), .dout_ready(valid), .rd(re), .din(din), .be(be), .we(we_ddr));

    integer mb, nmiss=0;
    reg [15:0] sector [0:543];
    reg [63:0] line;
    reg io_disk=0;
    task send_word(input [15:0] value);
        begin
            iod=value; ios=1; @(negedge clk28); ios=0;
            while (iow) @(negedge clk28);
            @(negedge clk28);
        end
    endtask
    initial begin
        if (!$value$plusargs("mb=%d",mb) || (mb!=4 && mb!=8)) $fatal(1,"expected +mb=4 or +mb=8");
        $readmemh("sector.hex",sector);
        wait(dut.PAULA1.pf1.dmaen && !rst_ext && crst);
        if (!z2 || dut.PAULA1.pf1._sel[0]) $fatal(1,"expected Z2 and DF0 selected");
        @(negedge clk28); io_disk=1;
        repeat(3) send_word(0);
        for (integer j=0; j<544; j=j+1) begin
            // Pause the host until the FIFO drains. Paula must keep the
            // request pending without issuing extra DMA writes or DSKBLK.
            if ($test$plusargs("starve") && (j==128 || j==384)) begin
                wait(dut.PAULA1.pf1.fifo_empty);
                repeat(4000) @(negedge clk28);
                if (ndk != j || !dut.PAULA1.pf1.dmaen || dut.PAULA1.pf1.blckint)
                    $fatal(1,"paused at %0d words, DMA wrote %0d",j,ndk);
                $display("Paula waiting for host at word %0d",j);
            end
            send_word(sector[j]);
        end
        io_disk=0;
        wait(mem[22'h18000] == 16'h600d);
        repeat (100) @(negedge clk28);
        if (ndk!=544 || bad || ovr || cf) $fatal(1,"disk writes %0d, mismatches %0d",ndk,bad);
        for (integer j=0; j<544; j=j+1) begin
            if ({p1.mem.mem['h8000+j],p2.mem.mem['h8000+j]} !== sector[j])
                $fatal(1,"PSRAM word %0d expected %h",j,sector[j]);
`ifdef TEST_RAM2
            line = ram2_mem.mem[64'h03402000 + j/4];
            if (line[16*(j%4)+:16] !== sector[j])
                $fatal(1,"RAM2 Chip RAM word %0d expected %h got %h",j,sector[j],line[16*(j%4)+:16]);
`endif
            line = dram.mem[64'h18000000/8 + (mb << 17) - 136 + j/4];
            if (line[16*(j%4)+:16] !== sector[j])
                $fatal(1,"Fast RAM word %0d expected %h got %h",j,sector[j],line[16*(j%4)+:16]);
        end
        // Bypass the CPU caches. A good CPU compare alone could hide a
        // write to the wrong physical Z2 page. ROM +$800 holds the payload.
        for (integer j=0; j<256; j=j+1) begin
            line = dram.mem[(mb==8 ? 64'h18600000 : 64'h18200000)/8 - 32 + j/4];
            if (line[16*(j%4)+:16] !== mem['h3c0400+j])
                $fatal(1,"decoded payload mismatch in DDR at word %0d",j);
        end
        if (nib) $fatal(1,"stale Chip RAM instruction fetches: %0d",nib);
        $display("PASS ADF CPU=%0d Fast RAM=%0d MiB C=%0d Paula to PSRAM to DDR3L, 544 words, 512 bytes decoded",cpucfg,mb,cst_);
        $finish;
    end
    always @(posedge clk28) if (crst && !rst_ext && n>0 && n%5000==0 && clk7_en && cck)
        $display("n=%0d PC/bus=%h dsklen=%h DMA writes=%0d",n,cpu.cpu_addr_m,dut.PAULA1.pf1.dsklen,ndk);
