#!/bin/bash
# chipram_ch96 on psram_pair and two chip models in the full Minimig, checked word by word
# (environment: CACR=9 starts the program with the instruction cache on; CASES="cpu:program ...", DEFS=+define+PAD=ns pad delay, TAG and BRIDGE for variants, PLUS="+rom +upload" for Kickstart in
#  DDR3: the CPU then waits at times, so the runs differ from the stock memory by design)
# against the stock memory timing, and each run repeated on the stock memory to compare hashes.
#   run_chipram.sh [colour clocks] [PSRAM folder]    OUT=<dir from run_full.sh> reuses its files
set -e
if [[ -n ${ADF_IMAGE:-} ]]; then ADF_IMAGE=$(realpath "$ADF_IMAGE"); fi
H=$(cd "$(dirname "$0")" && pwd); N=${1:-12000}; PS=${2:-$H/../../../../template/sys/psram}; O=${OUT:?a folder already used by run_full.sh}
cd "$H/../../.."
F="$(ls agnus*.v cia*.v denise*.v paula*.v MiSTer*.v | grep -v 'beamcounter\|agnus_copper\|paula_floppy') gary.v gayle.v ide.v cart.v amiga_clk.v minimig_syscontrol.v minimig_sram_bridge.v minimig_m68k_bridge.v minimig_bankmapper.v minimig.v memory_router.v cpu_wrapper.v cpu_cycles.v cdtv_bridge.v cdtv_nvram.v $(ls fx68k/*.sv)"
C="$O/src$TAG"; mkdir -p "$C"; bash ch96/sim/sim_copies.sh "$C"
FLOPPY=("$C/floppy_s.v")
if [[ $ADF == 1 ]]; then
    DEFS="$DEFS -DADF_TEST"
    FLOPPY=(paula_floppy.v ddram_ctrl.v cpu_cache_new.v A2065/a2065_ddram_arbiter.v sim/system/ddr3_model.sv)
fi
if [[ ${RAM2:-0} == 1 ]]; then
    DEFS="$DEFS -DTEST_RAM2 -DMINIMIG_RAM2 -DCHECK_CACHE_ACK"
    FLOPPY+=(ch96/ram2/ram2_chip.sv ch96/ram2/ram2_port.sv)
    if [[ $ADF != 1 ]]; then FLOPPY+=(sim/system/ddr3_model.sv); fi
fi
verilator --binary --timing -O3 -j ${JOBS:-2} --output-split 20000 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-BLKANDNBLK $DEFS +define+MISTER_CHAMELEON96=1 \
  -I. -Itg68k -I"$H" --top-module tb_chipram -Mdir "$O/objc${TAG}" -o vchip "$H/tb_chipram.v" ${BRIDGE:-ch96/chipram_ch96.sv} ch96/rom_ch96.sv "$PS/psram.sv" "$PS/psram_pair.sv" "$PS/psram_cal3.sv" "$PS/psram_dps.sv" "$PS/sim/aps6404l_model.sv" \
  $F "$C/beam.v" "$C/copper_s.v" "$C/fifo_s.v" "${FLOPPY[@]}" "$C/userio_s.v" "$H/stubs.v" "$O/tg68.v" > "$O/buildc${TAG}.log" 2>&1 || { grep -m9 '%Error' "$O/buildc${TAG}.log"; exit 1; }
cd "$O"
if [[ $ADF == 1 ]]; then
    args=(--lba "${ADF_LBA:-0}")
    if [[ -n ${ADF_IMAGE:-} ]]; then args+=(--adf "$ADF_IMAGE"); fi
    python3 -IB "$H/gen_adf.py" "${args[@]}"
    # OSD CPU control byte with both caches enabled. Bit 5 selects EC030.
    for c in ${CASES:-15:4 15:8 46:4 46:8 14:4 14:8}; do
        cpu=${c%:*}
        mb=${c#*:}
        log="adf-$cpu-$mb"
        echo "== ADF CPU control $cpu Fast RAM $mb MiB"
        objc${TAG}/vchip +prog=adf-$mb.hex +ccks=$N +cpu=$cpu +aga=1 +mb=$mb $PLUS > "$log.raw" 2>&1 || {
            tail -15 "$log.raw"
            exit 1
        }
        grep -v '^- ' "$log.raw" > "$log"
        cat "$log"
        grep -q '^PASS ADF' "$log" && ! grep -Eq 'RESULT: (FAIL|TIMEOUT)' "$log" || exit 1
    done
    exit 0
fi
[ -n "$TAG" ] || for s in 1 2 3 4; do python3 -I "$H/gen_prog.py" $s $((s>2)) p$s.hex $CACR & done; wait
[ -n "$BUILDONLY" ] && exit 0
one() {
    local cpu=$1 prog=$2 aga=$3 mode=$4 log=$5
    objc${TAG}/vchip +prog=p$prog.hex +ccks=$N +cpu=$cpu +aga=$aga $PLUS $mode > "$log.raw" 2>&1
    grep -v '^- ' "$log.raw" > "$log"
    grep -q 'RESULT: PASS' "$log" && ! grep -Eq 'RESULT: (FAIL|TIMEOUT)|upload: .* [1-9][0-9]* wrong|DDR model:' "$log"
}
# Only the fixed-latency ROM model is cycle-identical to the stock memory.
# A real ROM upload incurs variable DDR latency but still checks each word.
for c in ${CASES:-0:1 0:2 0:3 0:4 1:3 2:4 3:1 3:4}; do
    i=${c%:*}
    p=${c#*:}
    log=c$TAG$i$p
    echo "== cpu $i program $p"
    one "$i" "$p" "$((p>2))" "" "$log" || { cat "$log"; exit 1; }
    cat "$log"
    if [[ $PLUS != *+rom* ]]; then
        ref=s$TAG$i$p
        one "$i" "$p" "$((p>2))" +stock "$ref" || { cat "$ref"; exit 1; }
        diff <(grep 'hash bus' "$ref") <(grep 'hash bus' "$log")
        echo " same bus, video and audio as on the stock memory"
    fi
done
