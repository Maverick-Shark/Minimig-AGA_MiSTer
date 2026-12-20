// Chameleon96 replacement nets for sys_top (MISTER_CHAMELEON96).
// Included right after the port list of sys/sys_top.v. Every DE10-Nano-only
// port becomes an internal net with the constant the template's ch96_top.sv
// connects, so the unmodified framework body keeps compiling. The wiring below
// is the one of template/sys/ch96_top.sv (pads, loan I/O, PSRAM, LEDs).

// ---- clocks: no FPGA oscillator, 50 MHz comes from HPS h2f_user1_clk ----
wire clk_50m;
wire FPGA_CLK1_50 = clk_50m;
wire FPGA_CLK2_50 = clk_50m;
wire FPGA_CLK3_50 = clk_50m;

// ---- HDMI / LCD bus (RGB888 inside, RGB565 on the pads) ----
wire        HDMI_MCLK, HDMI_SCLK, HDMI_LRCLK, HDMI_I2S;
wire        HDMI_TX_CLK, HDMI_TX_DE, HDMI_TX_HS, HDMI_TX_VS;
wire [23:0] HDMI_TX_D;
wire        HDMI_TX_INT = 1'b1;

assign LCD_R         = HDMI_TX_D[23:19];
assign LCD_G         = HDMI_TX_D[15:10];
assign LCD_B         = HDMI_TX_D[7:3];
assign LCD_DE        = HDMI_TX_DE;
assign LCD_HSYNC     = HDMI_TX_HS;
assign LCD_VSYNC     = HDMI_TX_VS;
assign LCD_PIXEL_CLK = HDMI_TX_CLK;

assign I2S_MCLK = HDMI_MCLK;
assign I2S_TXC  = HDMI_SCLK;
assign I2S_TXFS = HDMI_LRCLK;
assign I2S_TXD  = HDMI_I2S;

// ---- DE10-Nano SDRAM board: not present (Chameleon96 uses PSRAM) ----
wire [12:0] SDRAM_A;
wire [15:0] SDRAM_DQ;
wire        SDRAM_DQML, SDRAM_DQMH, SDRAM_nWE, SDRAM_nCAS, SDRAM_nRAS, SDRAM_nCS;
wire  [1:0] SDRAM_BA;
wire        SDRAM_CLK, SDRAM_CKE;

// ---- VGA / analog audio / SDIO / LEDs / buttons: not present ----
wire  [5:0] VGA_R, VGA_G, VGA_B;
wire        VGA_HS, VGA_VS;
wire        VGA_EN = 1'b1;
wire        AUDIO_L, AUDIO_R, AUDIO_SPDIF;
wire  [3:0] SDIO_DAT;
wire        SDIO_CMD, SDIO_CLK;
wire        LED_USER, LED_HDD, LED_POWER;
wire        BTN_USER  = 1'b1;
wire        BTN_OSD   = 1'b1;
wire        BTN_RESET = 1'b1;

// ---- secondary SD SPI / MCP23009 / ADC / keys / switches / USER_IO ----
wire        SD_SPI_CS, SD_SPI_CLK, SD_SPI_MOSI;
wire        SD_SPI_MISO = 1'b0;
wire        SDCD_SPDIF;   // driven (tri-state) by sys_top only; card-detect constant is in sys_top.v
wire        IO_SCL, IO_SDA;
wire        ADC_SCK, ADC_SDI, ADC_CONVST;
wire        ADC_SDO = 1'b0;
wire  [1:0] KEY = 2'b11;
wire  [3:0] SW  = 4'b0000;
wire  [7:0] LED;
wire  [6:0] USER_IO;

// ---- PSRAM on the HPS loan I/O bus ----
wire        PSRAM_SCLK;
wire        PSRAM_CE_N;
wire  [3:0] PSRAM_SIO_OUT;
wire  [3:0] PSRAM_SIO_OE;
wire  [3:0] PSRAM_SIO_IN;

wire        PSRAM2_SCLK;
wire        PSRAM2_CE_N;
wire  [3:0] PSRAM2_SIO_OUT;
wire  [3:0] PSRAM2_SIO_OE;
wire  [3:0] PSRAM2_SIO_IN;

wire        FAN_PWM;

wire [66:0] loan_io_in;
wire [66:0] loan_io_out;
wire [66:0] loan_io_oe;

cyclonev_hps_interface_loan_io loan_io_inst
(
	.loanio_in(loan_io_in),
	.loanio_out(loan_io_out),
	.loanio_oe(loan_io_oe)
);

// User LEDs D5-D8 (HPS GPIO14/22/25/32), active high
assign loan_io_out[14] = LED[0];
assign loan_io_out[22] = LED[2];
assign loan_io_out[25] = LED[4];
assign loan_io_out[32] = LED[6];
assign loan_io_oe[14]  = 1'b1;
assign loan_io_oe[22]  = 1'b1;
assign loan_io_oe[25]  = 1'b1;
assign loan_io_oe[32]  = 1'b1;

// PSRAM #1: SIO0=33, SIO1=19, SIO2=17, SIO3=34, CLK=54, CE#=48
assign loan_io_out[33] = PSRAM_SIO_OUT[0];
assign loan_io_out[19] = PSRAM_SIO_OUT[1];
assign loan_io_out[17] = PSRAM_SIO_OUT[2];
assign loan_io_out[34] = PSRAM_SIO_OUT[3];
assign loan_io_oe[33]  = PSRAM_SIO_OE[0];
assign loan_io_oe[19]  = PSRAM_SIO_OE[1];
assign loan_io_oe[17]  = PSRAM_SIO_OE[2];
assign loan_io_oe[34]  = PSRAM_SIO_OE[3];
assign PSRAM_SIO_IN[0] = loan_io_in[33];
assign PSRAM_SIO_IN[1] = loan_io_in[19];
assign PSRAM_SIO_IN[2] = loan_io_in[17];
assign PSRAM_SIO_IN[3] = loan_io_in[34];
assign loan_io_out[54] = PSRAM_SCLK;
assign loan_io_oe[54]  = 1'b1;
assign loan_io_out[48] = PSRAM_CE_N;
assign loan_io_oe[48]  = 1'b1;

// PSRAM #2: SIO0=29, SIO1=27, SIO2=53, SIO3=30, CLK=28, CE#=23
assign loan_io_out[29] = PSRAM2_SIO_OUT[0];
assign loan_io_out[27] = PSRAM2_SIO_OUT[1];
assign loan_io_out[53] = PSRAM2_SIO_OUT[2];
assign loan_io_out[30] = PSRAM2_SIO_OUT[3];
assign loan_io_oe[29]  = PSRAM2_SIO_OE[0];
assign loan_io_oe[27]  = PSRAM2_SIO_OE[1];
assign loan_io_oe[53]  = PSRAM2_SIO_OE[2];
assign loan_io_oe[30]  = PSRAM2_SIO_OE[3];
assign PSRAM2_SIO_IN[0] = loan_io_in[29];
assign PSRAM2_SIO_IN[1] = loan_io_in[27];
assign PSRAM2_SIO_IN[2] = loan_io_in[53];
assign PSRAM2_SIO_IN[3] = loan_io_in[30];
assign loan_io_out[28] = PSRAM2_SCLK;
assign loan_io_oe[28]  = 1'b1;
assign loan_io_out[23] = PSRAM2_CE_N;
assign loan_io_oe[23]  = 1'b1;

// RF LEDs: yellow = video-active (LED[1]), blue = always-on (LED[3])
assign LED_YELLOW = LED[1];
assign LED_BLUE   = LED[3];

// Fan PWM on loan I/O 49
assign loan_io_oe[49]  = 1'b1;
assign loan_io_out[49] = FAN_PWM;
