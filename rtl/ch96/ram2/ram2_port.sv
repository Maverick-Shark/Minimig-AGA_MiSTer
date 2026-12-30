// Port 2 runs on clk_ram. The original ddr_svc stays on clk_audio.
// One bundled request crosses via a toggle. A complete reply is buffered
// before playback, so an audio-domain cycle never drops an Avalon beat.
module ram2_port (
    input wire clk, audio_clk,
    input wire svc_read,
    input wire [28:0] svc_address,
    input wire [7:0] svc_burst,
    output wire svc_wait,
    output reg [63:0] svc_data,
    output reg svc_valid = 0,

    input wire [28:0] chip_address,
    input wire [7:0] chip_burst,
    input wire chip_read, chip_write,
    input wire [63:0] chip_wdata,
    input wire [7:0] chip_be,
    output wire chip_wait,
    output wire [63:0] chip_data,
    output wire chip_valid,

    output wire [28:0] address,
    output wire [7:0] burstcount,
    output wire read, write,
    output wire [63:0] writedata,
    output wire [7:0] byteenable,
    input wire waitrequest,
    input wire [63:0] readdata,
    input wire readdatavalid
);
    // ddr_svc has one read in flight, ALSA = 1, palette = 128.
    reg [63:0] reply [0:127];
    reg [28:0] svc_addr_hold;
    reg [7:0] length;
    reg request = 0, done = 0;
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [2:0] req_sync = 0, done_sync = 0;
    reg playing = 0;
    reg [6:0] play_index = 0;
    reg busy = 0;
    // ddr_svc only checks read_ready when waitrequest is low.
    assign svc_wait = busy && !svc_valid;
    always @(posedge audio_clk) begin
        done_sync <= {done_sync[1:0],done};
        if (!busy && svc_read) begin
            svc_addr_hold <= svc_address;
            length <= svc_burst;
            request <= ~request;
            busy <= 1;
        end
        if (busy && !playing && request == done_sync[2]) begin
            playing <= 1;
            play_index <= 0;
        end
        svc_valid <= playing;
        svc_data <= reply[play_index];
        if (playing) begin
            play_index <= play_index + 1'd1;
            if ({1'b0,play_index} + 8'd1 == length) begin
                playing <= 0;
                busy <= 0;
            end
        end
    end

    // Latch the winner before presenting any command to the HPS. Retain
    // ownership through the final beat, including stalls between beats.
    localparam IDLE=2'd0, COMMAND=2'd1, RETURN_DATA=2'd2;
    reg [1:0] state = IDLE;
    reg service = 0;
    reg [7:0] count;
    reg [28:0] a;
    reg [7:0] burst;
    reg wr;
    reg [63:0] data;
    reg [7:0] mask;
    wire pending = req_sync[2] != done;
    assign address = a;
    assign burstcount = burst;
    assign writedata = data;
    assign byteenable = mask;
    assign read = state == COMMAND && !wr;
    assign write = state == COMMAND && wr;
    assign chip_wait = state != COMMAND || service || waitrequest;
    assign chip_data = readdata;
    assign chip_valid = state == RETURN_DATA && !service && readdatavalid;
    always @(posedge clk) begin
        req_sync <= {req_sync[1:0],request};
        case (state)
            IDLE: if (pending || chip_read || chip_write) begin
                service <= pending;
                a <= pending ? svc_addr_hold : chip_address;
                burst <= pending ? length : chip_burst;
                mask <= pending ? 8'hff : chip_be;
                data <= chip_wdata;
                wr <= !pending && chip_write;
                state <= COMMAND;
            end
            COMMAND: if (!waitrequest) begin
                count <= 0;
                state <= wr ? IDLE : RETURN_DATA;
            end
            RETURN_DATA: if (readdatavalid) begin
                if (service) reply[count[6:0]] <= readdata;
                count <= count + 1'd1;
                if (count + 1'd1 == burst) begin
                    if (service) done <= ~done;
                    state <= IDLE;
                end
            end
            default: state <= IDLE;
        endcase
    end
endmodule
