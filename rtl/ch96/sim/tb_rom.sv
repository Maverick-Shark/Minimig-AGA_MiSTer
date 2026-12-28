`timescale 1ns/1ps
// ROM fetches at the end of the window, posted writes and cache invalidation.
module tb_rom;
    reg sys=0, clk=0, rst=1, active=0, rd=1;
    reg [22:1] addr=0;
    reg [1:0] be=3;
    reg [15:0] data=0;
    wire wait_rom;
    wire [15:0] q;
    wire [28:0] ma;
    wire [7:0] bc, mask;
    wire re, we;
    wire [63:0] wd;
    reg [63:0] mem [0:3];
    reg [63:0] result=0;
    reg valid=0;
    integer left=0, cycle=0, issued=0;
    reg [1:0] index=0;
    wire stall=cycle[1] || left!=0;

    always #4 clk = ~clk;
    always #16 sys = ~sys;
    rom_ch96 dut(
        .clk_28(sys), .clk_114(clk), .rst(rst), .as(active), .sel(active),
        .rd(rd), .wr_ok(active), .be(be), .addr(addr), .wdata(data), .nrdy(wait_rom), .q(q),
        .m_address(ma), .m_burstcount(bc), .m_read(re), .m_write(we), .m_writedata(wd),
        .m_byteenable(mask), .m_waitrequest(stall), .m_readdata(result), .m_readdatavalid(valid)
    );
    always @(posedge clk) begin
        cycle <= cycle+1;
        valid <= 0;
        if ((we || re) && !stall) begin
            if (ma < 29'h3100000 || ma+bc > 29'h3200000)
                $fatal(1,"ROM burst escapes into RTG at %h length %d",ma,bc);
            if (re) begin
                issued <= issued+1;
                left <= bc;
                index <= ma[1:0];
            end else begin
                for (integer lane=0;lane<8;lane=lane+1)
                    if (mask[lane]) mem[ma[1:0]][8*lane+:8] <= wd[8*lane+:8];
            end
        end
        if (left>0 && cycle%7==0) begin
            valid <= 1;
            result <= mem[index];
            left <= left-1;
            index <= index+1'b1;
        end
    end

    task transfer(input [22:0] offset,input [1:0] lanes,input [15:0] value);
        begin
            @(negedge sys);
            active=1; rd=lanes==0; be=lanes; data=value; addr=offset[22:1];
            repeat(3) @(negedge sys);
            while (wait_rom) @(negedge sys);
            if (rd && q!==value) $fatal(1,"ROM %h read %h expected %h",offset,q,value);
            active=0;
            repeat(2) @(negedge sys);
        end
    endtask
    initial begin
        mem[3]=64'hface76543210abcd;
        mem[0]=64'h5555444433332222;
        mem[1]=64'h123456789abcdef0;
        repeat(5) @(negedge sys);
        rst=0;
        transfer('h7ffffe,0,'hface);
        transfer(0,0,'h2222);
        transfer(6,0,'h5555);
        transfer(8,0,'hdef0);
        transfer(6,2,'hbe00);
        transfer(6,0,'hbe55);
        transfer(6,1,'h00ef);
        transfer(6,0,'hbeef);
        transfer(0,0,'h2222);
        $display("PASS ROM range, cache and byte lanes (%0d reads)",issued);
        $finish;
    end
    initial #100000 $fatal(1,"ROM timeout");
endmodule
