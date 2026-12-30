#!/bin/bash
# The TG68K, its caches and the Fast RAM controller against random programs and self-modifying code.
#   run_stress.sh                 every CPU type with 2, 4 and 8 MB, two random programs each
#   run_stress.sh 3:8:81 2:4:7    only these random programs, cpu:mb:seed
#                                 (cpu 3 = 68020 Max, 7 = 68EC020, 6 = 68EC030, 2 = 68030)
# TREE=<dir>  another checkout, to compare branches (git worktree add ../other origin/ch96-teiram)
# OUT=<dir>   where to build           JOBS=<n>  runs at the same time (default 4)
# CYCLES=<n>  clk_28 clocks per run    MC="0 1"  CPU signals settled at once (0) or random at first (1)
set -eo pipefail
H=$(cd "$(dirname "$0")" && pwd)
T=$(cd "${TREE:-$H/../../../..}" && pwd)
O=${OUT:-$(mktemp -d)}
mkdir -p "$O/gh" "$O/prog"
O=$(cd "$O" && pwd)
export H O CYCLES=${CYCLES:-400000}
cd "$T/rtl"
source "$H/../full/tg68.sh"
D=()
[ -d ch96 ] && D+=(-DMISTER_CHAMELEON96)
grep -q cpu_settling ddram_ctrl.v && D+=(-DSETTLE)
export MAP=1; grep -q z2ram_size memory_router.v && MAP=0
# MiSTer and ch96 keep Kickstart in SDRAM or PSRAM. Only DDR3 is modelled here, so their ROM and Chip RAM go over the chip bus
export CCFG=0; grep -q "sel_kickram ? 4'b1101" memory_router.v && CCFG=3
verilator --cc --exe --build --no-timing -O3 -j "${JOBS:-4}" --x-assign fast --x-initial fast "${D[@]}" \
    -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-BLKANDNBLK -Wno-UNOPTFLAT \
    -I. -Itg68k --top-module tb_cpu --Mdir "$O/obj_stress" -CFLAGS -O2 "$H/tb_cpu.sv" "$H/../dpram_strict.sv" \
    cpu_wrapper.v cpu_cycles.v memory_router.v amiga_clk.v fx68k/*.sv "$O/tg68.v" cpu_cache_new.v \
    A2065/a2065_ddram_arbiter.v ddram_ctrl.v "$H/sim_main.cpp" > "$O/stress.log" 2>&1 || {
    grep -m8 '%Error' "$O/stress.log" || tail -16 "$O/stress.log"
    exit 1
}
cp fx68k/*.mem "$O/"

# the program of a run, made when it is not there yet: prog <cpu> <mb> <seed>
prog() {
    local m=020 f
    [ $(($1 & 3)) = 2 ] && m=030
    f="$O/prog/$3-$m-$2"
    case $3 in
    smc-*) [ -f "$f.fast" ] || python3 -IB "$H/../prog68k.py" "$3" "$f" --cpu $m ;;
    *)     [ -f "$f.fast" ] || python3 -IB "$H/../prog68k.py" random "$f" --cpu $m --mb "$2" --seed "$3" ;;
    esac
    echo "$f"
}

one() {
    IFS=: read -r cpu mb mc f <<< "$1"
    irq=1; [[ $f = */smc-* ]] && irq=0
    cd "$O"
    obj_stress/Vtb_cpu +img="$f" +cpu="$cpu" +mb="$mb" +mc="$mc" +irq=$irq +cyc="$CYCLES" +map="$MAP" +cachecfg="$CCFG" +hwquiet=1 2>&1 | grep -v '^- '
}
export -f one

runs=("$@")
if [ $# = 0 ]; then
    for cpu in 3 7 6 2; do
        for x in 2:21 2:22 4:41 4:42 8:81 8:82 8:smc-chip 8:smc-fast; do runs+=("$cpu:$x"); done
    done
fi
list=()
for mc in ${MC:-0 1}; do
    for x in "${runs[@]}"; do
        IFS=: read -r cpu mb seed <<< "$x"
        list+=("$cpu:$mb:$mc:$(prog "$cpu" "$mb" "$seed")")
    done
done
printf '%s\n' "${list[@]}" | xargs -P "${JOBS:-4}" -I{} bash -c 'one {}' | tee "$O/result.txt" || true
n=$(grep -c '^PASS' "$O/result.txt" || true)
echo "$n of ${#list[@]} runs pass"
[ "$n" = "${#list[@]}" ]
