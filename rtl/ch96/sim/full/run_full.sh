#!/bin/bash
# Full Minimig (chipset, bus bridge, fx68k and TG68K) running random programs (Verilator + GHDL).
# Measures from which clk_28 edge of the half slot before it each CPU access to chip/slow RAM is known.
#   run_full.sh [colour clocks]      OUT=<dir> keeps the build
set -e
H=$(cd "$(dirname "$0")" && pwd); cd "$H/../../.."; O=${OUT:-$(mktemp -d)}; N=${1:-20000}; mkdir -p "$O/gh"
if [ ! -f "$O/tg68.v" ]; then       # TG68K: VHDL -> Verilog, with lower-case ports
  G="--std=08 -frelaxed -fsynopsys --workdir=$O/gh"
  ghdl -a $G tg68k/TG68K_Pack.vhd tg68k/TG68K_ALU.vhd tg68k/TG68K_MMU030.vhd tg68k/TG68KdotC_Kernel.vhd 2> "$O/gh.log"
  (cd "$O" && ghdl --synth $G --latches --out=verilog -gsr_read=2 -gvbr_stackframe=2 -gextaddr_mode=2 -gmul_mode=2 -gdiv_mode=2 -gbitfield=2 TG68KdotC_Kernel 2> synth.log) | sed -E 's/\bTG68KdotC_Kernel\b/tg68_core/g' > "$O/tg68.v"
  python3 -I - "$O/tg68.v" <<'P'
import re, sys
s = open(sys.argv[1]).read(); i = s.index('module tg68_core'); h = s[i:s.index(');', i)]
p = re.findall(r'(input|output)\s+(\[[^\]]+\])?\s*(\w+)', h)
s += "module TG68KdotC_Kernel #(parameter sr_read=2,vbr_stackframe=2,extaddr_mode=2,mul_mode=2,div_mode=2,bitfield=2)(\n" + \
     ",\n".join("%s %s %s" % (d, r, n.lower()) for d, r, n in p) + ");\ntg68_core c(" + \
     ",".join(".%s(%s)" % (n, "1'b0" if n == 'berr' else n.lower()) for d, r, n in p) + ");\nendmodule\n"
open(sys.argv[1], "w").write(s)
P
fi
bash ch96/sim/sim_copies.sh "$O"
F="$(ls agnus*.v cia*.v denise*.v paula*.v MiSTer*.v | grep -v 'beamcounter\|agnus_copper\|floppy_fifo') gary.v gayle.v ide.v cart.v amiga_clk.v minimig_syscontrol.v minimig_sram_bridge.v minimig_m68k_bridge.v minimig_bankmapper.v minimig.v memory_router.v cpu_wrapper.v cpu_cycles.v cdtv_bridge.v cdtv_nvram.v $(ls fx68k/*.sv)"
verilator --binary --timing -O3 -j ${JOBS:-2} --output-split 20000 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-BLKANDNBLK $DEFS +define+MISTER_CHAMELEON96=1 \
  -I. -Itg68k -I"$H" --top-module tb_full -Mdir "$O/obj" -o vfull "$H/tb_full.v" $F "$O/beam.v" "$O/copper_s.v" "$O/fifo_s.v" "$O/userio_s.v" "$H/stubs.v" "$O/tg68.v" > "$O/build.log" 2>&1 || { grep -m9 '%Error' "$O/build.log"; exit 1; }
cp fx68k/*.mem "$O/"; cd "$O"
for s in 1 2 3 4; do python3 -I "$H/gen_prog.py" $s $((s>2)) p$s.hex & done; wait
for c in 0 1 2 3; do for s in 1 3; do (obj/vfull +prog=p$((s+(c&1))).hex +ccks=$N +cpu=$c +aga=$((s>2)) | grep -v '^- ' > r$c$s; sed -i "1i == cpu $c program $((s+(c&1)))" r$c$s) & done; done; wait
cat r??
