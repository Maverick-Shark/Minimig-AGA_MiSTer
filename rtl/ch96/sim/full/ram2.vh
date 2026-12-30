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
    ram2_port port2 (
        .clk(clk), .audio_clk(clk50), .svc_read(1'b0), .svc_address('0), .svc_burst('0),
        .chip_address(r2addr), .chip_burst(r2bc), .chip_be(r2be), .chip_read(r2re), .chip_write(r2we),
        .chip_wdata(r2wd), .chip_wait(r2wait), .chip_data(r2rd), .chip_valid(r2valid),
        .address(r2a), .burstcount(r2b), .byteenable(r2m), .read(r2r), .write(r2w),
        .writedata(r2d), .waitrequest(r2busy), .readdata(r2q), .readdatavalid(r2v)
    );
    ddr3_model #(.LAT(27)) ram2_mem (
        .clk(clk), .busy(r2busy), .burstcnt(r2b), .addr(r2a), .dout(r2q), .dout_ready(r2v),
        .rd(r2r), .din(r2d), .be(r2m), .we(r2w)
    );
    integer probes=0, served=0, misses=0;
    always @(posedge clk) begin
        if(mirror.probe) probes <= probes+1;
        if(mirror.hit) served <= served+1;
        if(r2r && !r2busy) misses <= misses+1;
        if(mirror_bypass) $fatal(1,"RAM2 mirror bypassed unexpectedly");
    end
    final $display("RAM2 comparison PSRAM-only=%0d reads=%0d hits=%0d DDR bursts=%0d",ps_only,probes,served,misses);
