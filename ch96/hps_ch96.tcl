#============================================================================
# Chameleon96 HPS interface constraints + sys file list (Minimig port)
#
# Same locations the Chameleon96 preloader handoff uses (see
# template/sys/hps_ch96.tcl). The SPI master atom (ALSA) is not placed:
# the build defines MISTER_DISABLE_ALSA=1 (Chameleon96 has no ALSA hookup),
# as the other ch96 ports do.
#============================================================================

set_instance_assignment -name HPS_LOCATION HPSINTERFACEPERIPHERALUART_X52_Y67_N111 -entity sys_top -to uart
set_instance_assignment -name HPS_LOCATION HPSINTERFACEPERIPHERALI2C_X52_Y60_N111 -entity sys_top -to hdmi_i2c

set ch96_dir [file dirname [info script]]

set_global_assignment -name PRE_FLOW_SCRIPT_FILE "quartus_sh:sys/build_id.tcl"
set_global_assignment -name QIP_FILE [file join $ch96_dir sys_ch96.qip]
