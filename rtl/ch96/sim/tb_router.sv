// The fast CPU and the CD DMA engine share this address decoder.
module tb_router;
    reg [31:0] addr;
    reg [1:0] size;
    reg boot = 0, ar = 0, read_nwrite = 1;
    wire [28:1] word_addr;
    wire z2, z3, kick, shared, rtg;
    wire [28:0] offset = {word_addr, 1'b0};

    memory_router dut(
        .cpu_addr(addr), .cchip(1'b0), .ckick(1'b1), .wr(read_nwrite),
        .bootrom(boot), .cdtv_mode(1'b0), .ar_on(ar),
        .z2ram_ena(1'b1), .z2ram_size(size),
        .z3ram_base0(5'd2), .z3ram_ena0(1'b1),
        .z3ram_base1(4'd0), .z3ram_ena1(1'b0),
        .rtg_ena(1'b0), .rtg_base(9'd0),
        .sel_z2ram(z2), .sel_z3ram0(z3), .sel_kickram(kick),
        .sel_dd(shared), .sel_rtg(rtg), .ramaddr(word_addr)
    );

    task check(input [31:0] a, input [28:0] want);
        begin
            addr = a; #1;
            if (offset !== want) $fatal(1, "%h -> %h, expected %h", a, offset, want);
        end
    endtask
    integer c, i, limit;
    initial begin
        for (c = 0; c < 4; c = c+1) begin
            size = c;
            limit = 'h200000 + (c == 3 ? 4 : c) * 'h200000;
            // Each 64 KiB bank, including both sides of each 2 MiB boundary.
            for (i = 'h1ffffe; i <= 'ha00000; i = i+2) begin
                addr = i; #1;
                if (z2 !== (i >= 'h200000 && i < limit))
                    $fatal(1,"Z2 size %d decoded %h incorrectly", size, addr);
                if (z2 && offset !== 'h10000000 + i - 'h200000)
                    $fatal(1,"Z2 discontinuity at %h", addr);
                if (i[15:0] == 0) i = i + 'hfffc;
            end
        end
        check('h10000000, 'h08000000);
        check('h17fffffe, 'h0ffffffe);
        check('h00a80000, 'h06f80000);
        check('h00b7fffe, 'h06e7fffe);
        check('h00f80000, 'h06f80000);
        boot = 1;
        check('h00f80000, 'h06fc0000);
        ar = 1; addr = 'h00a80000; #1;
        if (kick) $fatal(1,"AR mirror selected Kickstart");
        read_nwrite = 0; addr = 'h00f80000; #1;
        if (kick) $fatal(1,"write selected turbo Kickstart");
        check('h00dd4000, 'h07ff4000);
        check('h027ffffe, 'h077ffffe);
        $display("PASS Z2 sizes, Z3, Kickstart mirrors, shared memory and RTG");
        $finish;
    end
endmodule
