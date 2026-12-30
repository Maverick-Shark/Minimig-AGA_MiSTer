// RAM2-backed 2 MiB Chip RAM with a deterministic PSRAM rescue path.
// Common clk_ram domain. One request pulse per accepted psram_pair transfer.
// An Amiga DMA slot cannot wait for the HPS. Race the normal pair transfer
// against the cache, never switch sources in the middle of a burst.
module ram2_chip #(
    parameter integer CLEAR_WORDS = 1048576 // 16-bit words, zero only for preloaded simulations
)(
    input wire clk, calibrated,
    output wire ready,
    input wire rd, we,
    input wire [22:0] addr,
    input wire [1:0] len, be,
    input wire [31:0] din,
    input wire pair_ready,
    output wire clear_write,
    output wire [22:0] clear_addr,
    input wire [15:0] pair_q,
    input wire pair_valid,
    input wire [1:0] pair_idx,
    output wire [15:0] q,
    output wire valid,
    output wire [1:0] idx,

    output reg [28:0] address,
    output reg [7:0] burstcount,
    output reg read = 0, write = 0,
    output reg [63:0] writedata,
    output reg [7:0] byteenable,
    input wire waitrequest,
    input wire [63:0] readdata,
    input wire readdatavalid,
    output reg bypass = 0
);
    // Cold boot: make every byte identical, including the untouched bytes of
    // partial writes. No change to Slow RAM or to the calibration scratch area.
    reg [19:0] clear_pos = 0;
    reg cleared = 0;
    assign clear_addr = {3'b0,clear_pos};
    assign clear_write = calibrated && !cleared && pair_ready && CLEAR_WORDS != 0;
    assign ready = calibrated && cleared;
    always @(posedge clk) begin
        if (!calibrated) begin
            clear_pos <= 0;
            cleared <= 0;
        end else if (CLEAR_WORDS == 0) cleared <= 1;
        else if (clear_write) begin
            clear_pos <= clear_pos + 20'd2;
            if ({12'd0,clear_pos} == CLEAR_WORDS-2) cleared <= 1;
        end
    end

    wire chip = ~|addr[22:20];
    wire lookup = ready && rd && chip && !bypass;
    wire store = clear_write || (ready && we && chip && (len == 1 || |be));
    wire [19:0] wa = clear_write ? clear_pos : addr[19:0];
    wire dual = clear_write || len == 1;
    wire [7:0] lanes = dual ? (wa[1] ? 8'hf0 : 8'h0f) : ({6'b0,be} << {wa[1:0],1'b0});
    wire [31:0] wd = clear_write ? 32'b0 :
                     dual ? {din[15:0],din[31:16]} : {2{din[31:16]}};

    // Write through. A cache miss cannot issue until all earlier stores are
    // accepted. On prolonged backpressure drop the mirror, never a PSRAM write.
    reg [57:0] fifo [0:31];
    reg [5:0] head = 0, tail = 0;
    wire empty = head == tail;
    wire full = (head[4:0] == tail[4:0]) && (head[5] != tail[5]);
    wire [57:0] front = fifo[head[4:0]];
    wire pop = write && !waitrequest;
    reg [1:0] left = 0;
    always @(posedge clk) begin
        if (store && !bypass && !full) begin
            fifo[tail[4:0]] <= {wa[19:2],lanes,wd};
            tail <= tail + 1'd1;
        end
        if (pop) head <= head + 1'd1;
        // Explicit synchronous reset is essential with Quartus power-up
        // don't-care optimization. A set-only flag can become constant 1.
        // Re-enable only before a complete cold clear with no work pending.
        if (!calibrated) bypass <= !empty || read || write || left != 0;
        else if (store && full) bypass <= 1;
    end

    // Direct-mapped 2 KiB. Read the selected entry synchronously. Disallow
    // mixed-port collisions and invalidate on ANY store to the index. The
    // index is deliberately conservative, even for an unrelated tag.
    (* ramstyle = "M10K, no_rw_check" *) reg [73:0] lines [0:255];
    reg [255:0] live = 0;
    reg [73:0] line;
    reg [19:0] saved_addr;
    reg [1:0] saved_len;
    reg probe = 0, resident;
    reg [17:0] fill_addr;
    reg poisoned = 0;
    wire fill = readdatavalid && left != 0;
    wire collision = fill && fill_addr[7:0] == addr[9:2];
    wire hit = probe && resident && line[73:64] == saved_addr[19:10] && !bypass;
    always @(posedge clk) begin
        line <= lines[addr[9:2]];
        probe <= lookup;
        if (rd) begin
            saved_addr <= addr[19:0];
            saved_len <= len;
            resident <= live[addr[9:2]] && !collision;
        end
        if (fill && !poisoned && !store && !bypass) begin
            lines[fill_addr[7:0]] <= {fill_addr[17:8],readdata};
            live[fill_addr[7:0]] <= 1;
        end
        if (store) live[wa[9:2]] <= 0;
        if (!ready || bypass) live <= 0;
    end

    // DDR words are 8-byte aligned. Fetch the following line only within
    // one naturally aligned pair. Never prefetch beyond 0x1a1fffff.
    localparam [28:0] BASE = 29'h03400000;
    always @(posedge clk) begin
        if (read && !waitrequest) begin
            read <= 0;
            left <= burstcount[1:0];
        end
        if (pop) write <= 0;
        if (fill) begin
            left <= left - 1'd1;
            fill_addr <= fill_addr + 1'd1;
        end
        // A store during a held command or either return beat must win.
        if (store && (read || left != 0)) poisoned <= 1;
        if (!read && !write && left == 0) begin
            if (!empty) begin
                write <= 1;
                address <= BASE + {11'b0,front[57:40]};
                burstcount <= 1;
                byteenable <= front[39:32];
                writedata <= {2{front[31:0]}};
            end else if (probe && !hit && !store && !bypass && ready) begin
                read <= 1;
                address <= BASE + {11'b0,saved_addr[19:2]};
                burstcount <= saved_addr[2] ? 8'd1 : 8'd2;
                byteenable <= 8'hff;
                fill_addr <= saved_addr[19:2];
                poisoned <= 0;
            end
        end
    end

    // 16/64-bit hits start at +12. For a CPU long read taken at edge 3
    // the previous second word is still in use through edge 20. Return
    // the new words at +16 and +18 (edges 19 and 21).
    // The pair is still read in parallel so a miss costs zero extra clocks.
    reg use_cache = 0;
    reg [63:0] held;
    reg [4:0] age = 0;
    always @(posedge clk) begin
        if (rd || !ready) begin
            age <= 1;
            use_cache <= 0;
        end else begin
            if (age != 31) age <= age + 1'd1;
            if (hit) begin
                use_cache <= 1;
                held <= line[63:0];
            end
        end
    end
    // Prepare the selected lane one cycle early to keep the rotate and
    // decode logic off the bridge's data path.
    wire [4:0] elapsed = age - (saved_len == 1 ? 5'd15 : 5'd11);
    wire [1:0] word_idx = elapsed[2:1];
    wire [1:0] base_word = saved_len == 2 ? 2'b00 :
                           saved_len == 1 ? {saved_addr[1],1'b0} : saved_addr[1:0];
    wire [1:0] lane = base_word + word_idx;
    wire emit_word = !elapsed[0] && (elapsed == 0 ||
                     (elapsed == 2 && saved_len != 0) ||
                     (elapsed < 8 && saved_len == 2));
    reg [15:0] cached_word;
    reg [1:0] cached_idx;
    reg cached_valid = 0;
    always @(posedge clk) begin
        cached_word <= held[{lane,4'b0} +: 16];
        cached_idx <= word_idx;
        cached_valid <= emit_word;
    end
    assign valid = use_cache ? cached_valid : pair_valid;
    assign q = use_cache ? cached_word : pair_q;
    assign idx = use_cache ? cached_idx : pair_idx;
endmodule
