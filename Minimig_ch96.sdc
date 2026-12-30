# Specify root clocks
# The Chameleon96 has no FPGA-side oscillator: all 50 MHz refclks are
# derived from the HPS h2f_user1_clk (exposed by sys_top as clk_50m).
create_clock -period "50.0 MHz"  [get_pins -compatibility_mode *|h2f_user1_clk] -name h2f_user1_clk
create_clock -period "100.0 MHz" [get_pins -compatibility_mode *|h2f_user0_clk]
create_clock -period "10.0 MHz"  [get_pins -compatibility_mode *|hdmi_i2c|out_clk] -name hdmi_sck

derive_pll_clocks
derive_clock_uncertainty

# Decouple different clock groups (to simplify routing)
set_clock_groups -exclusive \
   -group [get_clocks { *|pll|pll_inst|altera_pll_i|*[*].*|divclk}] \
   -group [get_clocks { *|pll_hdmi|pll_hdmi_inst|altera_pll_i|*|*[*].*|divclk}] \
   -group [get_clocks { *|pll_audio|pll_audio_inst|altera_pll_i|*[*].*|divclk}] \
   -group [get_clocks { hdmi_sck}] \
   -group [get_clocks { *|h2f_user0_clk}] \
   -group [get_clocks { h2f_user1_clk}]

set_false_path -to   [get_ports {LED_}]

set_false_path -to   {sys_top|cfg[*]}
set_false_path -from {sys_top|cfg[*]}
set_false_path -from {sys_top|VSET[*]}
set_false_path -to   {sys_top|wcalc[*] sys_top|hcalc[*]}
set_false_path -to   {sys_top|hdmi_width[*] sys_top|hdmi_height[*]}
set_false_path -to   {sys_top|deb_* sys_top|btn_en sys_top|btn_up}

set_multicycle_path -to {*_osd|osd_vcnt*} -setup 2
set_multicycle_path -to {*_osd|osd_vcnt*} -hold 1

set_false_path -to   {*_osd|v_cnt*}
set_false_path -to   {*_osd|v_osd_start*}
set_false_path -to   {*_osd|v_info_start*}
set_false_path -to   {*_osd|h_osd_start*}
set_false_path -from {*_osd|v_osd_start*}
set_false_path -from {*_osd|v_info_start*}
set_false_path -from {*_osd|h_osd_start*}
set_false_path -from {*_osd|rot*}
set_false_path -from {*_osd|dsp_width*}
set_false_path -to   {*_osd|half}

set_false_path -to   {sys_top|WIDTH[*] sys_top|HFP[*] sys_top|HS[*] sys_top|HBP[*] sys_top|HEIGHT[*] sys_top|VFP[*] sys_top|VS[*] sys_top|VBP[*]}
set_false_path -from {sys_top|WIDTH[*] sys_top|HFP[*] sys_top|HS[*] sys_top|HBP[*] sys_top|HEIGHT[*] sys_top|VFP[*] sys_top|VS[*] sys_top|VBP[*]}
set_false_path -to   {sys_top|FB_BASE[*] sys_top|FB_WIDTH[*] sys_top|FB_HEIGHT[*] sys_top|LFB_HMIN[*] sys_top|LFB_HMAX[*] sys_top|LFB_VMIN[*] sys_top|LFB_VMAX[*]}
set_false_path -from {sys_top|FB_BASE[*] sys_top|FB_WIDTH[*] sys_top|FB_HEIGHT[*] sys_top|LFB_HMIN[*] sys_top|LFB_HMAX[*] sys_top|LFB_VMIN[*] sys_top|LFB_VMAX[*]}
set_false_path -to   {sys_top|vol_att[*] sys_top|scaler_flt[*] sys_top|led_overtake[*] sys_top|led_state[*]}
set_false_path -from {sys_top|vol_att[*] sys_top|scaler_flt[*] sys_top|led_overtake[*] sys_top|led_state[*]}
set_false_path -from {sys_top|aflt_* sys_top|acx* sys_top|acy* sys_top|areset* sys_top|arc*}
set_false_path -from {sys_top|arx* sys_top|ary*}
set_false_path -from {sys_top|vs_line*}
set_false_path -from {sys_top|ColorBurst_Range* sys_top|PhaseInc* sys_top|pal_en sys_top|cvbs sys_top|yc_en}

set_false_path -from {sys_top|ascal|o_ihsize*}
set_false_path -from {sys_top|ascal|o_ivsize*}
set_false_path -from {sys_top|ascal|o_format*}
set_false_path -from {sys_top|ascal|o_hdown}
set_false_path -from {sys_top|ascal|o_vdown}
set_false_path -from {sys_top|ascal|o_hmin* sys_top|ascal|o_hmax* sys_top|ascal|o_vmin* sys_top|ascal|o_vmax* sys_top|ascal|o_vrrmax* sys_top|ascal|o_vrr}
set_false_path -from {sys_top|ascal|o_hdisp* sys_top|ascal|o_vdisp*}
set_false_path -from {sys_top|ascal|o_htotal* sys_top|ascal|o_vtotal*}
set_false_path -from {sys_top|ascal|o_hsstart* sys_top|ascal|o_vsstart* sys_top|ascal|o_hsend* sys_top|ascal|o_vsend*}
set_false_path -from {sys_top|ascal|o_hsize* sys_top|ascal|o_vsize*}

set_false_path -from {sys_top|mcp23009|flg_*}
set_false_path -to   {sys_top|sysmem|fpga_interfaces|clocks_resets|f2h*}

# ---------------------------------------------------------------------------
# Minimig core (Chameleon96): one PLL (rtl/ch96/pll_ch96.v)
#   C0 clk_ram 141.9 MHz (PSRAM), C1 clk_cap (PSRAM capture, phase-stepped),
#   C2 clk_114 113.5 MHz (CPU cache, DDR3, video), C3 clk_sys 28.4 MHz
# ---------------------------------------------------------------------------
set mpll    {sys_top|emu|clocks_ch96|pll|pll_inst|altera_pll_i|cyclonev_pll}
set clk_ram [get_clocks "$mpll|counter[0].output_counter|divclk"]
set clk_cap [get_clocks "$mpll|counter[1].output_counter|divclk"]
set clk_114 [get_clocks "$mpll|counter[2].output_counter|divclk"]
set clk_28  [get_clocks "$mpll|counter[3].output_counter|divclk"]

# ---- PSRAM side
# the pad sampling on clk_cap is untimed, the calibration finds the eye
set_false_path -from $clk_ram -to $clk_cap
set_false_path -from $clk_28  -to $clk_cap
set_false_path -from $clk_114 -to $clk_cap
# keep the loan pad -> pp/pn routes equal (as in PSRAMTest, FINDINGS 38): a clock on the loan inputs makes
# the paths visible, loose delays keep them analysed, set_max_skew is the constraint. 0.8 ns is a
# target the fitter cannot fully meet, so it keeps minimising.
create_clock -name psram_sio -period 10 [get_pins -compatibility_mode {loan_io_inst|loanio_in[*]}]
set_max_delay -from [get_clocks psram_sio] -to [get_registers {*|psram:*|pp[*] *|psram:*|pn[*]}] 100
set_min_delay -from [get_clocks psram_sio] -to [get_registers {*|psram:*|pp[*] *|psram:*|pn[*]}] -100
set_max_skew  -from_clock [get_clocks psram_sio] -to [get_registers {*|psram:*|pp[*] *|psram:*|pn[*]}] 0.8

# CPU reads sample at edge 2 of the half slot. DMA and writes sample
# five clk_ram cycles after the corresponding clk_28 launch.
set cpu_read_in [get_registers {*|chipram_ch96:bridge|early_*}]
set_multicycle_path -setup -end 2 -from $clk_28 -to $cpu_read_in
set_multicycle_path -hold  -end 1 -from $clk_28 -to $cpu_read_in
set bridge_in [get_registers {*|chipram_ch96:bridge|cpu_bus *|chipram_ch96:bridge|p_* *|chipram_ch96:bridge|m_* *|chipram_ch96:bridge|dsk_wr}]
set_multicycle_path -setup -end 5 -from $clk_28 -to $bridge_in
set_multicycle_path -hold  -end 4 -from $clk_28 -to $bridge_in

# Read data loops back to the bridge through the chipset's data bus (rdata -> custom_data_in -> pk_*
# and ram_data). Never used there: the bus carries memory data only while Agnus reads (cck=1),
# and what is sampled then does not depend on it. Checked by inverting rdata around both
# sampling edges in the full simulation.
set_false_path -from [get_registers {*|chipram_ch96:bridge|rdata*}] -to $bridge_in

# Even a rotated burst after a 32-bit CPU read at C=5 leaves two clocks.
set_multicycle_path -setup -start 2 -from [get_registers {*|chipram_ch96:bridge|rdata*}] -to $clk_28
set_multicycle_path -hold  -start 1 -from [get_registers {*|chipram_ch96:bridge|rdata*}] -to $clk_28

# Two paths that need no timing. Keep the fitter conservative and apply these only during final analysis.
if {![string equal "quartus_fit" $::TimeQuestInfo(nameofexecutable)]} {
	# The calibration's busy flag gates qvalid, so it reaches the enables of rdata*. It only changes while the
	# core is held in reset (chipram_ready low), when nobody uses rdata*.
	set_false_path -from [get_registers {*|psram_cal3:cal|busy}] -to [get_registers {*|chipram_ch96:bridge|rdata*}]

	# Kickstart lines (rom_ch96): b0/b1 (clk_114) are written together with `got`, and taken one clk_28 or more
	# after `got` was sampled. They change again only in the next request, many clocks later.
	set_multicycle_path -setup -start 2 -from [get_registers {*|rom_ch96:rom|b0[*] *|rom_ch96:rom|b1[*]}] -to [get_registers {*|rom_ch96:rom|f_d[*]}]
	set_multicycle_path -hold  -start 2 -from [get_registers {*|rom_ch96:rom|b0[*] *|rom_ch96:rom|b1[*]}] -to [get_registers {*|rom_ch96:rom|f_d[*]}]
}

# ---- stock Minimig.sdc, for the clocks and blocks that remain
set_multicycle_path -from {*|emu|cpu_wrapper|cpu_inst*} -to {*|emu|ram2|*} -setup 2
set_multicycle_path -from {*|emu|cpu_wrapper|cpu_inst*} -to {*|emu|ram2|*} -hold 1

set_false_path -from {*|chipdma_arb|dma_ddr_addr_r*} -to {*|ram2|*}
set_false_path -from {*|chipdma_arb|dma_ddr_wr_r*}   -to {*|ram2|*}
set_false_path -from {*|chipdma_arb|dma_ddr_l_r*}    -to {*|ram2|*}
set_false_path -from {*|chipdma_arb|dma_ddr_u_r*}    -to {*|ram2|*}
set_false_path -from {*|chipdma_arb|dma_ddr_cs_r*}   -to {*|ram2|dmaCS_sync*}
set_false_path -from {*|ram2|dmaACK_r*}              -to {*|chipdma_arb|ddr_in_ack_sync*}

set_false_path -from {*|emu|cpu_wrapper|z3ram_*}
set_false_path -from {*|emu|cpu_wrapper|z2ram_*}
set_false_path -from {*|emu|minimig|USERIO1|cpu_config*}
set_false_path -from {*|emu|minimig|USERIO1|ide_config*}
set_false_path -from {*|emu|minimig|USERIO1|bootrom}
set_false_path -from {*|emu|minimig|CPU1|halt}

set_multicycle_path -setup 2 -from $clk_28 -to $clk_114
set_multicycle_path -hold  1 -from $clk_28 -to $clk_114
# Minimig.sv finds the CPU clock edge inside clk_114 from the edge of c1, one clk_114 cycle after it changes
set phase_in [get_registers {*|emu|c1d* *|emu|div[*]}]
set_multicycle_path -setup 1 -from [get_registers {*|emu|amiga_clk|c1}] -to $phase_in
set_multicycle_path -hold  0 -from [get_registers {*|emu|amiga_clk|c1}] -to $phase_in
set_multicycle_path -from {*|emu|cpu_wrapper|cycles|hold} -to {*|emu|ram2|*} -setup 1
set_multicycle_path -from {*|emu|cpu_wrapper|cycles|hold} -to {*|emu|ram2|*} -hold 0
set_multicycle_path -from {*|emu|cpu_wrapper|inflight} -to {*|emu|ram2|*} -setup 1
set_multicycle_path -from {*|emu|cpu_wrapper|inflight} -to {*|emu|ram2|*} -hold 0

set_multicycle_path -to {*Hq2x*} -setup 2
set_multicycle_path -to {*Hq2x*} -hold 1
set_multicycle_path -from $clk_114 -to {*|ascal|*} -setup 2
set_multicycle_path -from $clk_114 -to {*|ascal|*} -hold 1

if {[string equal "quartus_fit" $::TimeQuestInfo(nameofexecutable)]} {
	# Reserve extra routing margin in the DDR domain during fitting only.
	set_clock_uncertainty -add -setup -from $clk_114 -to $clk_114 1.60
	set_clock_uncertainty -add -hold -from $clk_114 -to $clk_114 0.100
	set_clock_uncertainty -add -hold -from $clk_28 -to $clk_114 0.100
	# TG68K register selection feeds the DDR write staging and byte enables.
	set_clock_uncertainty -add -setup -from $clk_28  -to $clk_114 1.85
	set_clock_uncertainty -add -setup -from $clk_ram -to $clk_ram 0.55
	set_clock_uncertainty -add -setup -from $clk_114 -to $clk_28 0.55
	set_clock_uncertainty -add -setup -from $clk_28 -to $clk_28 1.0
}
