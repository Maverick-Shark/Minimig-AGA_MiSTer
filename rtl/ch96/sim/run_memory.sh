#!/bin/bash
# Check the actual RAM decoder, CPU cache/barriers and blitter on the ch96 map.
set -eu
cd "$(dirname "$0")/../.."
o=${OUT:-$(mktemp -d)}
cache_defs=()
if [[ ${RAM2:-0} == 1 ]]; then cache_defs=(-DMINIMIG_RAM2 -DCHECK_CACHE_ACK); fi
mkdir -p "$o"
iverilog -g2012 -DMISTER_CHAMELEON96 -s tb_router -o "$o/router" \
    ch96/sim/tb_router.sv memory_router.v
vvp "$o/router"
iverilog -g2012 -s tb_rom -o "$o/rom" ch96/sim/tb_rom.sv ch96/rom_ch96.sv
vvp "$o/rom"
iverilog -g2012 -s tb_slots -o "$o/slots" ch96/sim/tb_slots.sv ch96/chipram_ch96.sv
vvp "$o/slots"
for mode in 0 1; do
    iverilog -g2012 -DMISTER_CHAMELEON96 "${cache_defs[@]}" -s tb_cache_snoop -Ptb_cache_snoop.LINE_TAKE=$mode \
        -o "$o/snoop" sim/cache/dpram_sim.v cpu_cache_new.v sim/cache/tb_cache_snoop.sv
    vvp "$o/snoop" > "$o/snoop-$mode.log"
    grep -E 'RACE:|RUN:|snoop with cache disabled' "$o/snoop-$mode.log"
    grep -q '^RUN: PASS' "$o/snoop-$mode.log"
done
build_test() {
    local top=$1
    shift
    verilator --binary --timing -DMISTER_CHAMELEON96 "${cache_defs[@]}" --top-module "$top" \
        -j "${JOBS:-2}" -Wno-fatal -Wno-WIDTH -Wno-TIMESCALEMOD -Wno-PINMISSING \
        --Mdir "$o/$top" "$@" > "$o/$top.log" 2>&1 || { tail -30 "$o/$top.log"; return 1; }
    "$o/$top/V$top"
}
source ch96/sim/dpram.sh
build_test tb_rtg_ddr "$o/dpram.sv" sim/system/ddr3_model.sv \
    cpu_cache_new.v A2065/a2065_ddram_arbiter.v ddram_ctrl.v sim/rtg_ddr/tb_rtg_ddr.sv
build_test tb_rtg_blit "$o/dpram.sv" rtg_blit.v sim/rtg_blit/tb_rtg_blit.sv
build_test tb_rtg_regs rtg.v sim/rtg_blit/tb_rtg_regs.sv
