// Included in the generated sys_top at the original ddr_svc instance.
// The existing ram2_* nets stay with ddr_svc. Only reads go to port 2.
wire chip_clk, chip_read, chip_write, chip_wait, chip_valid;
wire [28:0] chip_address, phy_address;
wire [7:0] chip_burst, chip_be, phy_burstcount, phy_byteenable;
wire [63:0] chip_wdata, chip_data, phy_writedata, phy_readdata;
wire phy_read, phy_write, phy_waitrequest, phy_readdatavalid;

ram2_port chip_port (
    .clk(clk_100m), .audio_clk(clk_audio), .chip_clk(chip_clk),
    .svc_read(ram2_read), .svc_address(ram2_address), .svc_burst(ram2_burstcount),
    .svc_wait(ram2_waitrequest), .svc_data(ram2_readdata), .svc_valid(ram2_readdatavalid),
    .chip_address(chip_address), .chip_burst(chip_burst), .chip_read(chip_read),
    .chip_write(chip_write), .chip_wdata(chip_wdata), .chip_be(chip_be),
    .chip_wait(chip_wait), .chip_data(chip_data), .chip_valid(chip_valid),
    .address(phy_address), .burstcount(phy_burstcount), .read(phy_read), .write(phy_write),
    .writedata(phy_writedata), .byteenable(phy_byteenable),
    .waitrequest(phy_waitrequest), .readdata(phy_readdata), .readdatavalid(phy_readdatavalid)
);
