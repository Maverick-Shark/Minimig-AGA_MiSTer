#!/bin/bash
# Full Minimig (chipset, bus bridge, fx68k and TG68K) running random programs (Verilator + GHDL).
# Measures from which clk_28 edge of the half slot before it each CPU access to chip/slow RAM is known.
#   run_full.sh [colour clocks]      OUT=<dir> keeps the build
set -e
H=$(cd "$(dirname "$0")" && pwd); cd "$H/../../.."; O=${OUT:-$(mktemp -d)}; N=${1:-20000}; mkdir -p "$O/gh"
source "$H/tg68.sh"
bash ch96/sim/sim_copies.sh "$O"
F="$(ls agnus*.v cia*.v denise*.v paula*.v MiSTer*.v | grep -v 'beamcounter\|agnus_copper\|floppy_fifo') gary.v gayle.v ide.v cart.v amiga_clk.v minimig_syscontrol.v minimig_sram_bridge.v minimig_m68k_bridge.v minimig_bankmapper.v minimig.v memory_router.v cpu_wrapper.v cpu_cycles.v cdtv_bridge.v cdtv_nvram.v $(ls fx68k/*.sv)"
verilator --binary --timing -O3 -j ${JOBS:-2} --output-split 20000 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-BLKANDNBLK $DEFS +define+MISTER_CHAMELEON96=1 \
  -I. -Itg68k -I"$H" --top-module tb_full -Mdir "$O/obj" -o vfull "$H/tb_full.v" $F "$O/beam.v" "$O/copper_s.v" "$O/fifo_s.v" "$O/userio_s.v" "$H/stubs.v" "$O/tg68.v" > "$O/build.log" 2>&1 || { grep -m9 '%Error' "$O/build.log"; exit 1; }
cp fx68k/*.mem "$O/"; cd "$O"
for s in 1 2 3 4; do python3 -I "$H/gen_prog.py" $s $((s>2)) p$s.hex & done; wait
for c in 0 1 2 3; do for s in 1 3; do (obj/vfull $PLUS +prog=p$((s+(c&1))).hex +ccks=$N +cpu=$c +aga=$((s>2)) | grep -v '^- ' > r$c$s; sed -i "1i == cpu $c program $((s+(c&1)))" r$c$s) & done; done; wait
cat r??
[ "$(grep -h 'granted but no access 0, access not granted at edge 1 0, early lanes wrong 0' r?? | wc -l)" -eq 8 ]
