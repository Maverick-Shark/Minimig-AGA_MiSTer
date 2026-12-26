//disk dma engine
//DMA cycle allocation is as specified in the HRM
//optionally 4 refresh slots are used for higher transfer speed

module agnus_diskdma
(
	input 	clk,		    		//bus clock
  input clk7_en,
	output	dma,					//true if disk dma engine uses it's cycle
	input	dmal,					//Paula requests dma
	input	dmas,					//Paula special dma
	input	speed,
	input	[8:0] hpos,				//horizontal beam counter (advanced by 4 CCKs)
	output	wr,						//write (disk dma writes to memory)
	input 	[8:1] reg_address_in,	//register address inputs
	output 	[8:1] reg_address_out,	//register address outputs
	input	[15:0] data_in,			//bus data in
	output	reg [20:1] address_out,	//chip address out current disk dma pointer
	input	[8:1] pk_hpos,			//ch96 look-ahead: the next slot, valid while hpos[0]=0
	output	pk_dma,
	output	[20:1] pk_address
);
//register names and adresses
parameter DSKPTH  = 9'h020;
parameter DSKPTL  = 9'h022;
parameter DSKDAT  = 9'h026;
parameter DSKDATR = 9'h008;

//local signals
wire	[20:1] address_outnew;	//new disk dma pointer
reg		pk_slot;
reg		dmaslot;				//indicates if the current slot can be used to transfer data

//--------------------------------------------------------------------------------------

//dma cycle allocation
//nominally disk DMA uses 3 slots: 08, 0A and 0C
//refresh slots: 00, 02, 04 and 06 are used for higher transfer speed
//hint: Agnus hpos counter is advanced by 4 CCK cycles
always @(*)
	case (hpos[8:1])
		8'h04:	 dmaslot = speed;
		8'h06:	 dmaslot = speed;
		8'h08:	 dmaslot = speed;
		8'h0A:	 dmaslot = speed;
		8'h0C:	 dmaslot = 1;
		8'h0E:	 dmaslot = 1;
		8'h10:	 dmaslot = 1;
		default: dmaslot = 0;
	endcase

//dma request
always @(*)
	case (pk_hpos)
		8'h04, 8'h06, 8'h08, 8'h0A: pk_slot = speed;
		8'h0C, 8'h0E, 8'h10:        pk_slot = 1;
		default:                    pk_slot = 0;
	endcase

assign pk_dma = dmal & pk_slot;
assign pk_address[20:16] = (reg_address_in[8:1] == DSKPTH[8:1]) ? data_in[4:0]  : address_out[20:16];
assign pk_address[15:1]  = (reg_address_in[8:1] == DSKPTL[8:1]) ? data_in[15:1] : address_out[15:1];

`ifdef MISTER_CHAMELEON96
// Paula's request can change at the start of the slot itself (its FIFO is filled by the
// host), too late for the look-ahead. Take the slot on the request as it was in the half
// slot before: a later request waits for the next disk slot, and if the request went
// away meanwhile the slot is taken but nothing is transferred.
reg dmal_c, dmas_c;
always @(posedge clk) if (clk7_en) {dmal_c, dmas_c} <= {dmal, dmas};
assign dma = dmal_c & dmaslot & hpos[0];
wire   xfer = dma & dmal & (dmas == dmas_c);
`else
assign dma = dmal & dmaslot & hpos[0];
wire   xfer = dma;
`endif
//write signal
`ifdef MISTER_CHAMELEON96
assign wr = xfer & ~dmas;
`else
assign wr = ~dmas;
`endif

//--------------------------------------------------------------------------------------

//address_out input multiplexer and ALU
assign address_outnew[20:1] = xfer ? address_out[20:1]+1'b1 : {data_in[4:0],data_in[15:1]};

//disk pointer control
always @(posedge clk)
  if (clk7_en) begin
  	if (xfer || (reg_address_in[8:1] == DSKPTH[8:1]))
  		address_out[20:16] <= address_outnew[20:16];//high 5 bits
  end

always @(posedge clk)
  if (clk7_en) begin
  	if (xfer || (reg_address_in[8:1] == DSKPTL[8:1]))
  		address_out[15:1] <= address_outnew[15:1];//low 15 bits
  end

//--------------------------------------------------------------------------------------

//register address output
`ifdef MISTER_CHAMELEON96
assign reg_address_out[8:1] = !xfer ? 8'hFF : wr ? DSKDATR[8:1] : DSKDAT[8:1];
`else
assign reg_address_out[8:1] = wr ? DSKDATR[8:1] : DSKDAT[8:1];
`endif

//--------------------------------------------------------------------------------------


endmodule

