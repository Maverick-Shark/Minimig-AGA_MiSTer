    // Share exactly the PSRAM stimulus with the original build. Preload
    // both memories equally. The standalone Icarus bench checks cold clear.
    wire [15:0] rescue_q, cached_q;
    wire rescue_v, cached_v, mirror_bypass;
    wire [1:0] rescue_idx, cached_idx;
    wire [28:0] r2addr, r2a;
    wire [7:0] r2bc, r2be, r2b, r2m;
    wire [63:0] r2wd, r2rd, r2d, r2q;
    wire r2re,r2we,r2wait,r2valid,r2r,r2w,r2busy,r2v;
    reg ps_only;
    initial ps_only = $test$plusargs("psram_only");
    assign bq = ps_only ? rescue_q : cached_q;
    assign bqv = ps_only ? rescue_v : cached_v;
    assign bqi = ps_only ? rescue_idx : cached_idx;

    ram2_chip #(.CLEAR_WORDS(0)) mirror (
        .clk(clk), .calibrated(cd && !cf), .ready(),
        .rd(brd), .we(bwe), .addr(bad_), .len(bln), .be(bbe), .din(bdi),
        .pair_ready(bry), .clear_write(), .clear_addr(),
        .pair_q(rescue_q), .pair_valid(rescue_v), .pair_idx(rescue_idx),
        .q(cached_q), .valid(cached_v), .idx(cached_idx),
        .address(r2addr), .burstcount(r2bc), .read(r2re), .write(r2we),
        .writedata(r2wd), .byteenable(r2be), .waitrequest(r2wait),
        .readdata(r2rd), .readdatavalid(r2valid), .bypass(mirror_bypass)
    );
    reg ram2_clk100=0;
    always #5 ram2_clk100=~ram2_clk100;
    ram2_port port2 (
        .clk(ram2_clk100), .chip_clk(clk), .audio_clk(clk50), .svc_read(1'b0), .svc_address('0), .svc_burst('0),
        .chip_address(r2addr), .chip_burst(r2bc), .chip_be(r2be), .chip_read(r2re), .chip_write(r2we),
        .chip_wdata(r2wd), .chip_wait(r2wait), .chip_data(r2rd), .chip_valid(r2valid),
        .address(r2a), .burstcount(r2b), .byteenable(r2m), .read(r2r), .write(r2w),
        .writedata(r2d), .waitrequest(r2busy), .readdata(r2q), .readdatavalid(r2v)
    );
    // The model takes LAT + 2 rising edges from acceptance to sampling.
`ifndef RAM2_LAT
`define RAM2_LAT 18
`endif
    ddr3_model #(.LAT(`RAM2_LAT)) ram2_mem (
        .clk(ram2_clk100), .busy(r2busy), .burstcnt(r2b), .addr(r2a), .dout(r2q), .dout_ready(r2v),
        .rd(r2r), .din(r2d), .be(r2m), .we(r2w)
    );
    // Estimate a best case for forwarding the first DDR reply directly
    // instead of using the PSRAM rescue. Do not change any data paths.
    // Count only the first beat and give it zero extra cycles for rotation.
    integer probes=0, served=0, bursts=0, tick=0, due=0, read_due=0;
    integer in_time=0, late=0, cpu_late=0;
    reg for_cpu=0, read_cpu=0, first=0, prev_read=0;
    always @(posedge clk) begin
        tick <= tick+1;
        if(mirror.lookup) begin
            due <= tick + (bridge.cpu_bus ? 35 : 60) - bridge.cnt;
            for_cpu <= bridge.cpu_bus;
        end
        if(mirror.probe) probes <= probes+1;
        if(mirror.hit) served <= served+1;
        prev_read <= r2re;
        if(r2re && !prev_read) begin
            read_due <= due;
            read_cpu <= for_cpu;
        end
        if(r2re && !r2wait) begin
            bursts <= bursts+1;
            first <= 1;
        end
        if(r2valid && first) begin
            first <= 0;
            if(tick < read_due) in_time <= in_time+1;
            else begin
                late <= late+1;
                if(read_cpu) cpu_late <= cpu_late+1;
            end
        end
        if(mirror_bypass) $fatal(1,"RAM2 mirror bypassed unexpectedly");
    end
    final begin
        $display("RAM2 comparison PSRAM-only=%0d reads=%0d hits=%0d DDR bursts=%0d",ps_only,probes,served,bursts);
        $display("RAM2 first beat before deadline=%0d late=%0d (CPU %0d) without burst=%0d",
                 in_time,late,cpu_late,probes-served-bursts);
    end
