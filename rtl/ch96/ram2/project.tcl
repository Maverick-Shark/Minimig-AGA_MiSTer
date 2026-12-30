# Apply the port-2 overlay only to this revision. Do not edit the submodule.
source rtl/ch96/ram2/overlay.tcl
set_global_assignment -name VERILOG_MACRO "MINIMIG_RAM2=1"
set_global_assignment -name SYSTEMVERILOG_FILE rtl/ch96/ram2/ram2_port.sv
set_global_assignment -name SYSTEMVERILOG_FILE rtl/ch96/ram2/ram2_chip.sv
set hps [chip_read_file template/sys/hps_ch96.tcl]
set hps [chip_replace $hps {[file dirname [info script]]} template/sys]
set hps [chip_replace $hps {[file join $hps_ch96_dir sys.qip]} sys_chip.qip]
# Additional setup margin during placement only. Do not change the
# analysed clock periods, hold checks or post-fit release thresholds.
set sdc [chip_read_file Minimig_ch96.sdc]
set sdc [chip_replace $sdc {-from $clk_114 -to $clk_114 1.60} {-from $clk_114 -to $clk_114 2.00}]
set sdc [chip_replace $sdc {-from $clk_28  -to $clk_114 1.85} {-from $clk_28  -to $clk_114 2.40}]
set sdc [chip_replace $sdc {-from $clk_28 -to $clk_28 1.0} {-from $clk_28 -to $clk_28 1.5}]
# The early CPU address crosses from the 28 MHz chipset to the PSRAM
# bridge. Its registered mux also feeds the mirror FIFO and valid bits.
set sdc [chip_replace $sdc {-from $clk_ram -to $clk_ram 0.55} {-from $clk_ram -to $clk_ram 0.95
    set_clock_uncertainty -add -setup -from $clk_28 -to $clk_ram 1.50}]
chip_write_file Minimig_chip.sdc $sdc
set qsf [chip_replace [chip_read_file Minimig_ch96.qsf] {SDC_FILE Minimig_ch96.sdc} {SDC_FILE Minimig_chip.sdc}]
# Use a separate placement seed for the extra RAM2 logic.
set qsf [chip_replace $qsf {-name SEED 7} {-name SEED 1}]
eval [chip_replace $qsf {source template/sys/hps_ch96.tcl} $hps]
