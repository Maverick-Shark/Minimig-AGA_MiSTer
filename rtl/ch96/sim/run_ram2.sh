#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
out=${OUT:-$(mktemp -d)}
mkdir -p "$out"
iverilog -g2012 -s tb_slots -o "$out/slots" rtl/ch96/sim/tb_slots.sv rtl/ch96/chipram_ch96.sv
vvp "$out/slots"
iverilog -g2012 -s tb_io_ready -o "$out/ready" rtl/ch96/sim/tb_io_ready.sv rtl/A2065/a2065_ddram_arbiter.v
vvp "$out/ready"
# Quartus accepts a procedural assignment to this untyped SV port.
# Give the Icarus copy an explicit variable type.
sed -E 's/output +\[7:0\] ram_bcnt/output reg [7:0] ram_bcnt/' template/sys/ddr_svc.sv > "$out/ddr_svc.sv"
iverilog -g2012 -s tb_ram2 -o "$out/ram2" rtl/ch96/sim/tb_ram2.sv \
    rtl/ch96/ram2/ram2_chip.sv rtl/ch96/ram2/ram2_port.sv "$out/ddr_svc.sv"
vvp "$out/ram2" "$@"
ps=template/sys/psram
# The template bench supplies the pad model. Use the same illustrative
# SIO offset as run_pair.sh. This does not establish hardware hold timing.
sed -E '/@\(o(e)?\)/s/D_FWD \+ 0\.3/D_FWD + 2.5/' "$ps/sim/tb_psram_pair.sv" > "$out/tb-pair.sv"
words=1024
if [[ ${FULL_CLEAR:-0} == 1 ]]; then words=1048576; fi
iverilog -g2012 -s tb_ram2_cold -Ptb_ram2_cold.WORDS="$words" -DMINIMIG_RAM2 -DD_FWD=8.5 -DD_BACK=8.5 \
    -o "$out/cold" "$out/tb-pair.sv" "$ps/sim/aps6404l_model.sv" \
    "$ps/psram.sv" "$ps/psram_pair.sv" "$ps/psram_cal3.sv" "$ps/psram_dps.sv" \
    rtl/ch96/ram2/ram2_chip.sv rtl/ch96/ram2/ram2_port.sv \
    rtl/ch96/chipram_top_ch96.sv rtl/ch96/chipram_ch96.sv \
    rtl/ch96/sim/tb_ram2_cold.sv
vvp "$out/cold"
