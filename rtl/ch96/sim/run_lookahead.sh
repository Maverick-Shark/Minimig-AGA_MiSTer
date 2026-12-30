#!/bin/bash
# Look-ahead checker of agnus.v (Verilator). Usage: run_lookahead.sh [ccks per run]
set -e
cd "$(dirname "$0")/../.."; O=${OUT:-$(mktemp -d)}; N=${1:-1500000}
bash ch96/sim/sim_copies.sh "$O"
verilator +define+MISTER_CHAMELEON96=1 $DEFS --binary --timing -O2 -j 4 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN --top-module tb -Mdir "$O/obj" -o vtb \
    ch96/sim/tb_agnus_lookahead.v "$O/beam.v" "$O/copper_s.v" amiga_clk.v $(ls agnus*.v | grep -v 'beamcounter\|agnus_copper\|floppy_fifo') > "$O/build.log" 2>&1 || { grep -m9 '%Error' "$O/build.log"; exit 1; }
n=0; for a in "" "" "" "+ocs" "+beam" "+beam +ocs"; do n=$((n+1)); "$O/obj/vtb" +verilator+seed+$n +ccks=$N $a > "$O/r$n" & done; wait
grep -hv '^- ' "$O"/r?
# A mismatch is a failed test even when the simulator exits with $finish.
[ "$(grep -h 'mismatches 0 RESULT: PASS' "$O"/r? | wc -l)" -eq 6 ]
