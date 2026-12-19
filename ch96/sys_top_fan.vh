// Chameleon96 fan PWM (verbatim from template/sys/sys_top.v @284e9a9),
// included at the end of sys_top. UIO_SET_FANPWM (0x47) + one word:
// [15:8] = Hz, [7:0] = duty percent.
// HPS fan PWM control: UIO_SET_FANPWM (0x47) is followed by one 16-bit word:
// [15:8] = frequency in Hz, [7:0] = duty percent. hps_io.sv ignores the
// unknown command, so this decoder can live entirely in sys_top.
localparam [15:0] UIO_SET_FANPWM = 16'h0047;

reg [7:0] fan_freq_sys = 8'd50;
reg [7:0] fan_duty_sys = 8'd50;
reg [3:0] uio_word_cnt = 4'd0;
reg       fan_pwm_cmd  = 1'b0;

always @(posedge clk_sys) begin
	if(~io_uio) begin
		uio_word_cnt <= 4'd0;
		fan_pwm_cmd  <= 1'b0;
	end
	else if(io_strobe) begin
		if(uio_word_cnt == 4'd0) begin
			fan_pwm_cmd  <= (io_din == UIO_SET_FANPWM);
			uio_word_cnt <= 4'd1;
		end
		else begin
			if((uio_word_cnt == 4'd1) && fan_pwm_cmd) begin
				fan_freq_sys <= io_din[15:8];
				fan_duty_sys <= io_din[7:0];
			end
			fan_pwm_cmd <= 1'b0;
			if(~&uio_word_cnt) uio_word_cnt <= uio_word_cnt + 1'd1;
		end
	end
end

wire [7:0] fan_freq_req = (fan_freq_sys < 8'd10)  ? 8'd10  :
                          (fan_freq_sys > 8'd100) ? 8'd100 : fan_freq_sys;
wire [7:0] fan_duty_req = (fan_duty_sys < 8'd10)  ? 8'd10  :
                          (fan_duty_sys > 8'd90)  ? 8'd90  : fan_duty_sys;

reg [7:0] fan_freq_sync1 = 8'd50;
reg [7:0] fan_freq_sync2 = 8'd50;
reg [7:0] fan_duty_sync1 = 8'd50;
reg [7:0] fan_duty_sync2 = 8'd50;

always @(posedge FPGA_CLK2_50) begin
	fan_freq_sync1 <= fan_freq_req;
	fan_freq_sync2 <= fan_freq_sync1;
	fan_duty_sync1 <= fan_duty_req;
	fan_duty_sync2 <= fan_duty_sync1;
end

wire [7:0] fan_freq = fan_freq_sync2;
wire [7:0] fan_duty = fan_duty_sync2;

///////////////////////////  FAN PWM  ///////////////////////////////////

// 50 MHz / 50 = 1 MHz tick. Supported periods are whole microseconds for
// 10..100 Hz in 10 Hz steps; 30/60/70/90 Hz are integer-rounded.
// The frequency/duty decode and duty-count multiply are pipelined so the
// configuration path does not become a wide combinational path into pwm_reg.
reg pwm_reg = 1'b0;
reg [5:0] pwm_tick_div = 6'd0;
reg [16:0] pwm_count = 17'd0;

reg [16:0] pwm_period = 17'd20000;
reg [16:0] pwm_tenth  = 17'd2000;
reg [3:0]  pwm_duty_steps = 4'd5;
reg [16:0] pwm_duty_count = 17'd10000;

always @(posedge FPGA_CLK2_50) begin
	case(fan_freq)
		8'd10:  begin pwm_period <= 17'd100000; pwm_tenth <= 17'd10000; end
		8'd20:  begin pwm_period <= 17'd50000;  pwm_tenth <= 17'd5000;  end
		8'd30:  begin pwm_period <= 17'd33333;  pwm_tenth <= 17'd3333;  end
		8'd40:  begin pwm_period <= 17'd25000;  pwm_tenth <= 17'd2500;  end
		8'd50:  begin pwm_period <= 17'd20000;  pwm_tenth <= 17'd2000;  end
		8'd60:  begin pwm_period <= 17'd16667;  pwm_tenth <= 17'd1666;  end
		8'd70:  begin pwm_period <= 17'd14286;  pwm_tenth <= 17'd1428;  end
		8'd80:  begin pwm_period <= 17'd12500;  pwm_tenth <= 17'd1250;  end
		8'd90:  begin pwm_period <= 17'd11111;  pwm_tenth <= 17'd1111;  end
		8'd100: begin pwm_period <= 17'd10000;  pwm_tenth <= 17'd1000;  end
		default: begin pwm_period <= 17'd20000;  pwm_tenth <= 17'd2000;  end
	endcase

	// fan_duty is configured in 10% steps (10..90); avoid a runtime divider.
	case(fan_duty)
		8'd10:  pwm_duty_steps <= 4'd1;
		8'd20:  pwm_duty_steps <= 4'd2;
		8'd30:  pwm_duty_steps <= 4'd3;
		8'd40:  pwm_duty_steps <= 4'd4;
		8'd50:  pwm_duty_steps <= 4'd5;
		8'd60:  pwm_duty_steps <= 4'd6;
		8'd70:  pwm_duty_steps <= 4'd7;
		8'd80:  pwm_duty_steps <= 4'd8;
		8'd90:  pwm_duty_steps <= 4'd9;
		default: pwm_duty_steps <= 4'd5;
	endcase

	pwm_duty_count <= pwm_tenth * pwm_duty_steps;
end

wire pwm_tick = (pwm_tick_div == 6'd49);

always @(posedge FPGA_CLK2_50) begin
	if(pwm_tick) begin
		pwm_tick_div <= 6'd0;
		if(pwm_count >= pwm_period) pwm_count <= 17'd0;
		else pwm_count <= pwm_count + 1'd1;
		pwm_reg <= (pwm_count < pwm_duty_count);
	end
	else begin
		pwm_tick_div <= pwm_tick_div + 1'd1;
	end
end

assign FAN_PWM = pwm_reg;
