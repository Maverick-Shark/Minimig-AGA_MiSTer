// Port 2 runs on HPS user clock 0 (100 MHz). The original ddr_svc stays on clk_audio.
// One bundled request crosses via a toggle. A complete reply is buffered
// before playback, so an audio-domain cycle never drops an Avalon beat.
module ram2_port (
    input wire clk, audio_clk, chip_clk,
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
    output reg [63:0] chip_data,
    output reg chip_valid = 0,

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

    // clk_ram and the HPS 100 MHz clock are independent. Hold each
    // command stable until the round trip is complete. There is only
    // one outstanding request. Both returned beats stay stable until a
    // subsequent request crosses back. Neither clock samples a pulse.
    reg [28:0] chip_addr_hold;
    reg [7:0] chip_be_hold;
    reg [63:0] chip_data_hold;
    reg two, wr_hold;
    reg req_chip = 0, ack_chip = 0;
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
    reg [2:0] chip_req_sync = 0, chip_ack_sync = 0;
    reg [63:0] first_beat, second_beat;
    reg reading = 0, second = 0;
    wire active = req_chip != chip_ack_sync[2];
    assign chip_wait = active || reading || second;
    always @(posedge chip_clk) begin
        chip_ack_sync <= {chip_ack_sync[1:0],ack_chip};
        chip_valid <= 0;
        if (!chip_wait && (chip_read || chip_write)) begin
            chip_addr_hold <= chip_address;
            chip_data_hold <= chip_wdata;
            chip_be_hold <= chip_be;
            two <= chip_burst == 2;
            wr_hold <= chip_write;
            reading <= chip_read;
            req_chip <= ~req_chip;
        end
        if (reading && !active) begin
            chip_data <= first_beat;
            chip_valid <= 1;
            reading <= 0;
            second <= two;
        end else if (second) begin
            chip_data <= second_beat;
            chip_valid <= 1;
            second <= 0;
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
    wire chip_pending = chip_req_sync[2] != ack_chip;
    always @(posedge clk) begin
        req_sync <= {req_sync[1:0],request};
        chip_req_sync <= {chip_req_sync[1:0],req_chip};
        case (state)
            IDLE: if (pending || chip_pending) begin
                service <= pending;
                a <= pending ? svc_addr_hold : chip_addr_hold;
                burst <= pending ? length : (two ? 8'd2 : 8'd1);
                mask <= pending ? 8'hff : chip_be_hold;
                data <= chip_data_hold;
                wr <= !pending && wr_hold;
                state <= COMMAND;
            end
            COMMAND: if (!waitrequest) begin
                count <= 0;
                if (wr) ack_chip <= chip_req_sync[2];
                state <= wr ? IDLE : RETURN_DATA;
            end
            RETURN_DATA: if (readdatavalid) begin
                if (service) reply[count[6:0]] <= readdata;
                else if (count == 0) first_beat <= readdata;
                else second_beat <= readdata;
                count <= count + 1'd1;
                if (count + 1'd1 == burst) begin
                    if (service) done <= req_sync[2];
                    else ack_chip <= chip_req_sync[2];
                    state <= IDLE;
                end
            end
            default: state <= IDLE;
        endcase
    end
endmodule
