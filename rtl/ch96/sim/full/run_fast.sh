#!/bin/bash
# AutoConfig, writes, reads, byte lanes and code execution from Zorro II.
set -eo pipefail
H=$(cd "$(dirname "$0")" && pwd)
cd "$H/../../.."
O=${OUT:-$(mktemp -d)}
cache_defs=()
if [[ ${RAM2:-0} == 1 ]]; then cache_defs=(-DMINIMIG_RAM2 -DCHECK_CACHE_ACK); fi
mkdir -p "$O/gh"
source "$H/tg68.sh"
o="$O"
source ch96/sim/dpram.sh
verilator --binary --timing -DMISTER_CHAMELEON96 "${cache_defs[@]}" --top-module tb_fast \
    -j "${JOBS:-2}" -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-BLKANDNBLK \
    -I. -Itg68k --Mdir "$O/fast" -o vfast "$H/tb_fast.sv" \
    cpu_wrapper.v cpu_cycles.v memory_router.v gayle.v ide.v fx68k/*.sv "$O/tg68.v" \
    "$O/dpram.sv" sim/system/ddr3_model.sv cpu_cache_new.v \
    A2065/a2065_ddram_arbiter.v ddram_ctrl.v > "$O/fast.log" 2>&1 || {
    grep -m8 '%Error' "$O/fast.log" || tail -16 "$O/fast.log"
    exit 1
}
cp fx68k/*.mem "$O/"
cd "$O"
for mb in 2 4 8; do
    python3 -IB "$H/gen_fast.py" "$mb" > "z2-$mb.hex"
    # Internal cpucfg: 68020 Max, 68EC030, full 68030.
    for model in 3 6 2; do
        fast/vfast +rom=z2-$mb.hex +cpu=$model +mb=$mb
    done
done

# Compare the same PIO transfer with DRQ sent before and after the
# payload. Exercise the real early DRQ path with DDR waitrequest too.
for mb in 4 8; do
    python3 -IB "$H/gen_fast.py" "$mb" --long > "long-$mb.hex"
    for model in 3 6; do
        for rom in z2 long; do
            args=(+rom="$rom-$mb.hex" +cpu="$model" +mb="$mb" +first=250 +gap=44)
            fast/vfast "${args[@]}"
            fast/vfast "${args[@]}" +stream
            fast/vfast "${args[@]}" +stream +stress
        done
    done
    # Fill the entire IDE buffer twice with a long pause after each DRQ.
    python3 -IB "$H/gen_fast.py" "$mb" --multi --long > "multi-$mb.hex"
    for model in 3 6; do
        fast/vfast +rom="multi-$mb.hex" +cpu="$model" +mb="$mb" +multi +stream +stress +first=28000 +gap=9
    done
done
