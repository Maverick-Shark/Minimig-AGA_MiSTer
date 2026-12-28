`timescale 1ns/1ps
// Worst-case chipset turnaround: a CPU long read followed immediately by
// an Agnus burst starting on word 3. Use the strobe-to-data timings of
// template/sys/psram/sim/tb_psram_pair.sv, including the CE# recovery time.
module tb_slots;
    reg clk=0, cck=0, rst=1, cpu=0, dma=0;
    always #3.5 clk=~clk;
    wire [15:0] q, q2;
    wire [47:0] wide;
    wire re, we, overflow;
    wire [1:0] len;
    wire [22:0] addr;
    integer now=0, free_at=0, first=0, words=0, coarse;
    reg [15:0] base;
    wire [1:0] index = (now-first)/2;
    wire valid = now>=first && now<first+2*words && !((now-first)%2);
    chipram_ch96 dut(
        .clk(clk), .rst(rst), .cck(cck), .pk_dma(dma), .pk_dma_we(1'b0),
        .pk_dma_dsk(1'b0), .pk_dma_addr(22'h103), .pk_dma_len(2'd2),
        .pk_dma_data(16'd0), .pk_cpu(cpu), .pk_cpu_rd(1'b1),
        .pk_cpu_be(2'b11), .pk_cpu_long(1'b1), .slot_dma_we(1'b0),
        .ram_address(22'h200), .ram_data(16'd0), .ram_data2(16'd0),
        .rdata(q), .rdata2(q2), .rdata48(wide), .m_rd(re), .m_we(we),
        .m_len(len), .m_addr(addr), .m_ready(now>=free_at),
        .m_q(base+{14'd0,index}), .m_qvalid(valid), .m_qidx(index), .overrun(overflow)
    );
    integer requests=0;
    always @(posedge clk) begin
        now <= now+1;
        if (we || overflow) $fatal(1,"unexpected write or overrun");
        if (re) begin
            requests <= requests+1;
            if (addr==23'h200 && len==1) base <= 16'hc100;
            else if (addr==23'h103 && len==2) base <= 16'hd000;
            else $fatal(1,"wrong address or length");
            words <= 1<<len;
            first <= now+(coarse<4 ? 20 : 21);
            free_at <= now+(coarse<4 ? 22 : 24)+(2<<len);
        end
    end
    task ticks(input integer n);
        repeat(n) @(negedge clk);
    endtask
    initial begin
        ticks(40); rst=0;
        for(coarse=2;coarse<=5;coarse=coarse+1) begin
            cck=1; cpu=1;
            ticks(20); cck=0; cpu=0; dma=1;
            ticks(14);
            if(q!==16'hc100 || q2!==16'hc101) $fatal(1,"late CPU read C=%d",coarse);
            ticks(6); cck=1; dma=0;
            ticks(19); // edge 58 has completed, two clocks before use
            if (q!==16'hd003 || wide!==48'hd000d001d002)
                $fatal(1,"late DMA C=%d q=%h burst=%h",coarse,q,wide);
            ticks(1); cck=0; ticks(20);
        end
        if(requests!=8) $fatal(1,"missed slot");
        $display("PASS consecutive CPU long and rotated Agnus bursts at C=2..5");
        $finish;
    end
endmodule
