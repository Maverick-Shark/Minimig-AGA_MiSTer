#!/bin/bash
# chipram_ch96 on psram_pair and two chip models in the full Minimig, checked word by word
# (environment: CACR=9 starts the program with the instruction cache on; CASES="cpu:program ...", DEFS=+define+PAD=ns pad delay, TAG and BRIDGE for variants, PLUS="+rom +upload" for Kickstart in
#  DDR3: the CPU then waits at times, so the runs differ from the stock memory by design)
# against the stock memory timing, and each run repeated on the stock memory to compare hashes.
#   run_chipram.sh [colour clocks] [PSRAM folder]    OUT=<dir from run_full.sh> reuses its files
set -e
H=$(cd "$(dirname "$0")" && pwd); N=${1:-12000}; PS=${2:-$H/../../../../../Template_MiSTer/sys/psram}; O=${OUT:?a folder already used by run_full.sh}
cd "$H/../../.."
F="$(ls agnus*.v cia*.v denise*.v paula*.v MiSTer*.v | grep -v 'beamcounter\|agnus_copper\|paula_floppy') gary.v gayle.v ide.v cart.v amiga_clk.v minimig_syscontrol.v minimig_sram_bridge.v minimig_m68k_bridge.v minimig_bankmapper.v minimig.v memory_router.v cpu_wrapper.v cpu_cycles.v cdtv_bridge.v cdtv_nvram.v $(ls fx68k/*.sv)"
C="$O/src$TAG"; mkdir -p "$C"; bash ch96/sim/sim_copies.sh "$C"
verilator --binary --timing -O3 -j 12 --output-split 20000 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-BLKANDNBLK $DEFS +define+MISTER_CHAMELEON96=1 \
  -I. -Itg68k -I"$H" --top-module tb_chipram -Mdir "$O/objc${TAG}" -o vchip "$H/tb_chipram.v" ${BRIDGE:-ch96/chipram_ch96.sv} ch96/rom_ch96.sv "$PS/psram.sv" "$PS/psram_pair.sv" "$PS/psram_cal3.sv" "$PS/psram_dps.sv" "$PS/sim/aps6404l_model.sv" \
  $F "$C/beam.v" "$C/copper_s.v" "$C/fifo_s.v" "$C/floppy_s.v" "$C/userio_s.v" "$H/stubs.v" "$O/tg68.v" > "$O/buildc${TAG}.log" 2>&1 || { grep -m9 '%Error' "$O/buildc${TAG}.log"; exit 1; }
cd "$O"
[ -n "$TAG" ] || for s in 1 2 3 4; do python3 -I "$H/gen_prog.py" $s $((s>2)) p$s.hex $CACR & done; wait
[ -n "$BUILDONLY" ] && exit 0
one() { objc${TAG}/vchip +prog=p$2.hex +ccks=$N +cpu=$1 +aga=$3 $PLUS $4 2>&1 | grep -v '^- \|MODEL: tHD'; }
export -f one; export N TAG PLUS
for c in ${CASES:-0:1 0:2 0:3 0:4 1:3 2:4 3:1 3:4}; do i=${c%:*}; p=${c#*:}; (one $i $p $((p>2)) +stock > s$TAG$i$p & one $i $p $((p>2)) > c$TAG$i$p; wait; echo "== cpu $i program $p"; cat c$TAG$i$p
  [ "$(grep -o 'bus.*audio [0-9a-f]*' c$TAG$i$p)" = "$(grep -o 'bus.*audio [0-9a-f]*' s$TAG$i$p)" ] && echo " same bus, video and audio as on the stock memory" || echo " RESULT: FAIL, DIFFERENT RUN on the stock memory: $(grep -o "hash.*RESULT" s$TAG$i$p)") > k$TAG$i$p & done; wait; cat k$TAG??
