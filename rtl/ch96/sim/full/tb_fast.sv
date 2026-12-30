`timescale 1ns/1ps
// Real TG68K, AutoConfig and DDR/cache path. The chip bus provides the
// reset vectors, the original test ROM and a completion port only.
module tb_fast;
    reg clk = 0, sys = 0, reset_n = 0;
    reg [3:0] div = 0;
    always #4.4 begin
        clk = ~clk;
        if (clk) begin
            div = div + 1'b1;
            if (div[0]) sys = ~sys;
        end
    end
    reg ph1 = 0, ph2 = 0, cyc = 0, cyc_d = 0, cs = 0;
    reg [4:0] model;
    reg [2:0] size;
    reg [15:0] rom [0:2047];
    wire [23:1] ca;
    wire [15:0] cd;
    wire as_n, rw, ready, ready_l, select_ram, shared, z2, long1, lw, u, l;
    wire [28:1] ra;
    wire [15:0] rd, rd_hi, wr, wr_lo;
    wire [1:0] state;
    wire [3:0] cacr;
    wire den;

    always @(posedge clk) begin
        cyc <= reset_n && !div[1:0];
        if (div[1:0] == 2) begin
            ph1 <= div[3:2] == 2;
            ph2 <= div[3:2] == 0;
        end
        cs <= select_ram && !(ready && cyc);
        cyc_d <= cyc;
    end

    // The IDE select and acknowledge follow fastchip.v. Drive the host
    // side through the management bus, without preloading the IDE buffer.
    wire fast_sel, fast_uds, fast_rnw, ide_wait;
    wire [5:0] request;
    wire [15:0] ide_out;
    wire ide_area = fast_sel && ca[23:16] == 8'hda;
    reg [1:0] ide_gap = 0;
    wire ide_sel = ide_area && !ide_gap;
    wire ide_ready = ack && ide_sel && !(ide_wait && fast_rnw);
    reg ack = 0, host_wr = 0, served = 0;
    reg [4:0] host_addr = 0;
    reg [15:0] host_data = 0;
    always @(posedge sys) begin ack <= ide_sel; ide_gap <= {ide_gap[0], ide_ready && !lw}; end
    gayle disk(
        .clk(sys), .reset(!reset_n), .addr(ca), .data_in(cd), .data_out(ide_out),
        .rd(fast_rnw && !fast_uds), .wr(!fast_rnw && !fast_uds && !ide_gap),
        .sel_ide(ide_sel), .sel_gayle(1'b0), .nrdy(ide_wait), .longword(lw),
        .ide_req(request), .ide_address(host_addr), .ide_write(host_wr),
        .ide_writedata(host_data), .ide_read(1'b0)
    );
    // Main reads from an HDF, then advertises DRQ before sending data
    // when Gayle advertises use_fast. Stall the producer between words.
    integer gap = 0, first = 0, disk_waits = 0;
    wire stream = $test$plusargs("stream");
    wire multi = $test$plusargs("multi");
    wire [15:0] sectors = multi ? 32 : 1;
    wire [15:0] blocks = multi ? 2 : 1;
    wire [15:0] words = sectors * blocks * 256;
    always @(posedge sys) if (ide_sel && fast_rnw && ide_wait)
        disk_waits <= disk_waits + 1;

    // RDSK, a different pattern for each sector and MOVE.W #$600d,$30000
    // followed by BRA.S *. The 68k must execute this code from Fast RAM.
    function automatic [15:0] disk_word(input integer index);
        case (index)
            0:       disk_word = 16'h5244;
            1:       disk_word = 16'h534b;
            words-5: disk_word = 16'h33fc;
            words-4: disk_word = 16'h600d;
            words-3: disk_word = 16'h0003;
            words-2: disk_word = 16'h0000;
            words-1: disk_word = 16'h60fe;
            default: disk_word = 16'h8100 + index[15:0];
        endcase
    endfunction

    task host(input [4:0] address, input [15:0] value);
        begin
            @(negedge sys);
            host_wr=1; host_addr=address; host_data=value;
            @(negedge sys);
            host_wr=0;
        end
    endtask
    initial begin
        if (!$value$plusargs("gap=%d",gap)) gap=0;
        if (!$value$plusargs("first=%d",first)) first=0;
        wait(reset_n);
        host(6,16'h0009); // master present
        host(5,16'h40e0); // ready
        wait(request[2:0] == 4);
        if (disk.ide0.cmd != (multi ? 8'hc4 : 8'h20) ||
            disk.ide0.sector_count[7:0] != blocks * sectors ||
            disk.ide0.sector[7:0] != 0 || disk.ide0.cylinder[15:0] != 0)
            $fatal(1,"unexpected IDE request");
        for (integer b=0; b<blocks; b=b+1) begin
            reg [15:0] status, word_data;
            if (b) wait(request[2:0] == 5);
            // RDY, DSC, DRQ, IRQ, master in LBA mode. END only on last block.
            status = (stream ? 16'h7ce0 : 16'h5ce0) | (b+1 == blocks ? 16'h0200 : 0);
            host(0,sectors);
            host(1,((b+1)*sectors << 8) | ((blocks-b-1)*sectors));
            host(2,0);
            host(3,0);
            host(4,0);
            if (stream) host(5,status);
            repeat (first) @(negedge sys);
            for (integer w=0; w<sectors*256; w=w+1) begin
                word_data = disk_word(b*sectors*256+w);
                host(15,{word_data[7:0],word_data[15:8]});
                if (w+1 < sectors*256) repeat (gap) @(negedge sys);
            end
            if (!stream) host(5,status);
        end
        served = 1;
    end

    cpu_wrapper cpu(
        .reset(reset_n), .clk(sys), .ph1(ph1), .ph2(ph2), .cpucfg(model),
        .ntsc(1'b0), .cachecfg(3'b011), .fastramcfg(size), .bootrom(1'b0),
        .chip_addr(ca), .chip_as(as_n), .chip_rw(rw), .chip_din(cd),
        .chip_dout(rom[ca[11:1]]), .chip_dtack(as_n), .chip_ipl(3'b111),
        .chip32_en(1'b0), .chip_dout2(16'd0),
        .fastchip_dout(ide_out), .fastchip_selack(ide_area),
        .fastchip_ready(ide_ready),
        .fastchip_sel(fast_sel), .fastchip_uds(fast_uds), .fastchip_rnw(fast_rnw),
        .fastchip_lw(lw), .cdtv_mode(1'b0), .ar_on(1'b0),
        .cdtv_din(16'd0), .cdtv_selack(1'b0), .z2ram_ena(z2),
        .ramdout(16'd0), .ramdout2(rd), .ramready(ready), .ramshared(shared),
        .ramsel(select_ram), .ramaddr(ra), .ramdin(wr), .ramuds(u), .ramlds(l),
        .cpustate(state), .ramlong1(long1), .ramdin_lo(wr_lo),
        .ramdout_hi(rd_hi), .ramready_l(ready_l), .cacr(cacr), .dcache_sw_en(den)
    );

    // Separate host delivery delays from waitrequest on the DDR bus.
    reg [15:0] rnd = 16'hc1ef;
    reg [7:0] stall = 0;
    wire stress = $test$plusargs("stress");
    wire delayed = stress && stall != 0;
    always @(posedge clk) begin
        rnd <= {rnd[14:0],rnd[15]^rnd[13]^rnd[12]^rnd[10]};
        if (stall != 0) stall <= stall - 1;
        else if (rnd[3:0] == 0) stall <= rnd[11:4];
    end
    wire busy, valid, re, we;
    wire [28:0] address;
    wire [63:0] din, dout;
    wire [7:0] be, count;
    ddram_ctrl ram(
        .sysclk(clk), .reset_n(reset_n), .cache_rst(reset_n), .cache_inhibit(1'b0),
        .cpu_cache_ctrl(cacr), .dcache_sw_en(den), .cpu_settling(cyc_d),
        .DDRAM_BUSY(busy || delayed), .DDRAM_ADDR(address), .DDRAM_BURSTCNT(count),
        .DDRAM_DOUT(dout), .DDRAM_DOUT_READY(valid), .DDRAM_RD(re),
        .DDRAM_DIN(din), .DDRAM_BE(be), .DDRAM_WE(we),
        .cpuAddr(ra), .cpuCS(cs && |ra[28:26]), .cpustate(state),
        .cpuL(l), .cpuU(u), .cpuWR(wr), .cpuRD(rd), .ramshared(shared),
        .cpuLong(lw && !ra[1]), .ramready(ready), .cpuLong1(long1),
        .cpuWR_lo(wr_lo), .cpuRD_hi(rd_hi), .ramready_l(ready_l),
        .dmaAddr('0), .dmaCS(1'b0), .dmaWE(1'b0), .dmaL(1'b0), .dmaU(1'b0),
        .dmaWR('0), .mem2_address('0), .mem2_burstcount('0), .mem2_read(1'b0),
        .mem2_write(1'b0), .mem2_writedata('0), .mem2_byteenable('0), .blt_barrier_req(1'b0)
    );
    ddr3_model #(.LAT(19)) ddr(.clk(clk), .busy(busy), .burstcnt(count), .addr(address),
        .dout(dout), .dout_ready(valid), .rd(re && !delayed), .din(din), .be(be), .we(we && !delayed));

    integer i, mb, writes = 0, reads = 0;
    string file_name;
    initial begin
        if (!$value$plusargs("rom=%s",file_name) || !$value$plusargs("cpu=%d",model)
            || !$value$plusargs("mb=%d",mb)) $fatal(1,"expected +rom +cpu +mb");
        size = mb == 8 ? 3 : mb == 4 ? 2 : 1;
        $readmemh(file_name,rom);
        for (i=0; i<2048; i=i+4)
            ddr.mem[64'h18f80000/8 + i/4] = {rom[i+3],rom[i+2],rom[i+1],rom[i]};
        repeat(32) @(negedge sys);
        reset_n = 1;
        repeat(60000 + blocks*first + words*(70+gap)) @(negedge sys);
        $fatal(1,"timeout CPU=%d MB=%d addr=%h wr=%d rd=%d z2=%b",model,mb,cpu.cpu_addr_m,writes,reads,z2);
    end
    always @(posedge clk) if (!busy && !delayed && (re || we)) begin
        if (address[28:20] == 9'h030) begin
            if (we) begin
                if (address[19:0] >= (mb << 17)) $fatal(1,"Z2 overflow: %h",address);
                writes <= writes + 1;
            end
            if (re) reads <= reads + 1;
        end else if (we || address[28:20] != 9'h031)
            $fatal(1,"unexpected physical address %h",{address,3'b000});
    end
    always @(posedge sys) begin
        if ($test$plusargs("trace") && reset_n && cpu.clkena_p_throttled && state!=1)
            $display("%t %b cpu=%h in=%h out=%h z2=%b",$time,state,cpu.cpu_addr_m,cpu.cpu_din,wr,z2);
        if ($test$plusargs("streamtrace") && reset_n && ide_sel && fast_rnw && cpu.clkena_p_throttled)
            $display("data addr=%h cpu=%h cnt=%d mgmt=%d io32=%b",ca,cpu.cpu_din,disk.ide0.io_cnt,disk.ide0.mgmt_cnt,disk.io_32);
        if (!as_n && !rw && {ca,1'b0} == 24'h030000) begin
            if (!served || disk.ide0.io_cnt != sectors*256 || !z2 ||
                writes == 0 || reads == 0 || cd != 16'h600d) $fatal(1,"bad completion");
            if (stream && first >= 250 && !disk_waits) $fatal(1,"missing IDE stall");
            if (!stream && disk_waits) $fatal(1,"unexpected IDE stall");
            for (integer j=0; j<words; j=j+1) begin
                if (ddr.mem[64'h18000000/8+(mb<<17)-words/4+j/4][16*(j%4)+:16] !== disk_word(j))
                    $fatal(1,"DDR data mismatch at word %0d",j);
            end
            $display("PASS CPU=%0d Z2=%0d MiB IDE=%0dB DDR reads=%0d writes=%0d waits=%0d",
                     model,mb,words*2,reads,writes,disk_waits);
            $finish;
        end
    end
endmodule
