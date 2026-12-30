# Apply the port-2 overlay only to this revision. Do not edit the submodule.
source rtl/ch96/ram2/overlay.tcl
set_global_assignment -name VERILOG_MACRO "MINIMIG_RAM2=1"
set_global_assignment -name SYSTEMVERILOG_FILE rtl/ch96/ram2/ram2_port.sv
set_global_assignment -name SYSTEMVERILOG_FILE rtl/ch96/ram2/ram2_chip.sv
set hps [chip_read_file template/sys/hps_ch96.tcl]
set hps [chip_replace $hps {[file dirname [info script]]} template/sys]
set hps [chip_replace $hps {[file join $hps_ch96_dir sys.qip]} sys_chip.qip]
eval [chip_replace [chip_read_file Minimig_ch96.qsf] {source template/sys/hps_ch96.tcl} $hps]
