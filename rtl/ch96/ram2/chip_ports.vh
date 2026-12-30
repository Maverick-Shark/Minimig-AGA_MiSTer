// Additional Avalon master for the experimental Chameleon96 revision.
    output wire [28:0] chip_address,
    output wire [7:0] chip_burst, chip_be,
    output wire chip_read, chip_write,
    output wire [63:0] chip_wdata,
    input wire chip_wait, chip_valid,
    input wire [63:0] chip_data,
