// Chameleon96 pad list of sys_top (MISTER_CHAMELEON96). Included from
// sys/sys_top.v in place of the DE10-Nano port list. Names and directions are
// those of template/sys/ch96_top.sv so template/sys/pins_ch96.tcl applies as is.
	//////////// LCD/HDMI RGB565 //////////
	output  [4:0] LCD_R,
	output  [5:0] LCD_G,
	output  [4:0] LCD_B,
	output        LCD_DE,
	output        LCD_HSYNC,
	output        LCD_VSYNC,
	output        LCD_PIXEL_CLK,

	//////////// HDMI I2S audio //////////
	output        I2S_MCLK,
	output        I2S_TXC,
	output        I2S_TXD,
	output        I2S_TXFS,

	//////////// HPS I2C2 (EMAC0) -> TDA19988 //////////
	inout         I2C2_SCL,
	inout         I2C2_SDA,

	//////////// LEDs //////////
	output        LED_YELLOW,  // D9, PIN_Y19 (video-active)
	output        LED_BLUE     // D10, PIN_Y20 (always-on)
