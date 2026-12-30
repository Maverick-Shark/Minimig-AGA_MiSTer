`timescale 1ns/1ps
// Compare all possible arbitration inputs and ownership states. An idle
// port may be pre-granted, but an active request must see identical stalls.
module tb_io_ready;
    reg [7:0] v;
    wire [1:0] wait0, wait1, early0, early1;
    wire [1:0] rd, wr, erd, ewr;
    wire [28:0] addr [0:1], eaddr [0:1];
    wire [7:0] burst [0:1], eburst [0:1];
    wire [63:0] data [0:1], edata [0:1];
    wire [7:0] be [0:1], ebe [0:1];
    wire [1:0] valid0, valid1, ev0, ev1;
    genvar i;
    for (i=0;i<2;i=i+1) begin : policy
`define INPUTS .clk(1'b0),.rst(1'b0),.s_waitrequest(v[4]),.s_readdatavalid(1'b1),.s_readdata(64'd0), \
        .m0_address(29'd12),.m0_burstcount(8'd2),.m0_byteenable(8'hff),.m0_writedata(64'h55), \
        .m1_address(29'd32),.m1_burstcount(8'd1),.m1_byteenable(8'h03),.m1_writedata(64'haa), \
        .m0_read(v[0]),.m0_write(v[1]),.m1_read(v[2]),.m1_write(v[3])
        a2065_ddram_arbiter #(.FAIR(i)) base (
            `INPUTS, .m0_waitrequest(wait0[i]),.m1_waitrequest(wait1[i]),
            .s_read(rd[i]),.s_write(wr[i]),.s_address(addr[i]),.s_burstcount(burst[i]),
            .s_writedata(data[i]),.s_byteenable(be[i]),.m0_readdatavalid(valid0[i]),.m1_readdatavalid(valid1[i]));
        a2065_ddram_arbiter #(.FAIR(i),.EARLY_READY(1)) dut (
            `INPUTS, .m0_waitrequest(early0[i]),.m1_waitrequest(early1[i]),
            .s_read(erd[i]),.s_write(ewr[i]),.s_address(eaddr[i]),.s_burstcount(eburst[i]),
            .s_writedata(edata[i]),.s_byteenable(ebe[i]),.m0_readdatavalid(ev0[i]),.m1_readdatavalid(ev1[i]));
`undef INPUTS
        always @(v) begin
            {base.busy,base.owner,base.last_owner}=v[7:5];
            {dut.busy,dut.owner,dut.last_owner}=v[7:5];
            base.rd_owner=v[6];
            dut.rd_owner=v[6];
            #1;
            if ((|v[1:0] && wait0[i]!==early0[i]) || (|v[3:2] && wait1[i]!==early1[i]))
                $fatal(1,"arbiter %0d changed active stall, inputs %b",i,v);
            if ({rd[i],wr[i],addr[i],burst[i],data[i],be[i],valid0[i],valid1[i]} !==
                {erd[i],ewr[i],eaddr[i],eburst[i],edata[i],ebe[i],ev0[i],ev1[i]})
                $fatal(1,"arbiter %0d changed slave command or response, inputs %b",i,v);
        end
    end
    integer k;
    initial begin
        for (k=0;k<256;k=k+1) begin v=k; #2; end
        $display("PASS fixed and fair DDR grants, 512 combinations");
        $finish;
    end
endmodule
