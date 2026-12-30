#!/bin/bash
# The whole core as built for the Chameleon96, in Verilator: OUT=<dir> build.sh  ->  <dir>/obj_system/Vtb_top
# TREE=<dir>   another checkout          REALPS=1   the real PSRAM controller and calibration (slower)
# SERIAL=1     the serial port takes every character at once (AROS prints its start-up log on it)
# Needs Verilator 5, GHDL, Python 3, a C++ compiler (CXX, clang++ is faster here) and the template submodule.
set -eo pipefail
H=$(cd "$(dirname "$0")" && pwd)
T=$(cd "${TREE:-$H/../../../..}" && pwd)
O=${OUT:?where to build}
mkdir -p "$O/gh" "$O/gen" "$O/copies"
O=$(cd "$O" && pwd)
S=$T/template/sys
[ -f "$S/hps_io.sv" ] || { echo "run: git submodule update --init template"; exit 1; }
cd "$T/rtl"
source "$H/../full/tg68.sh"
echo '`define BUILD_DATE "sim"' > "$O/gen/build_id.v"
sed 's/\bmailbox\b/mailbox_i/' A2065/a2065.v > "$O/gen/a2065.v"          # a SystemVerilog keyword
# Verilator does not resolve the inout HPS bus: the driver's words go straight in
hps() {
    sed -E 's/= *(HPS|EXT)_BUS\[33\];/= tb_top.hps_strobe;/; s/= *(HPS|EXT)_BUS\[34\];/= tb_top.hps_uio;/
            s/= *(HPS|EXT)_BUS\[35\];/= tb_top.hps_fpga;/; s/= *(HPS|EXT)_BUS\[31:16\];/= tb_top.hps_din;/' "$1"
}
hps "$S/hps_io.sv" > "$O/gen/hps_io.sv"
hps "$T/hps_ext.v" | sed -E 's/^assign EXT_BUS\[15:0\] = (.*)$/wire [15:0] sim_dout = \1/' > "$O/gen/hps_ext.v"
cp paula_uart.v "$O/gen/"
if [ "${SERIAL:-0}" = 1 ]; then
    sed -E "s/^assign serdatr  = .*/assign serdatr  = {rx_ovrun, rx_rbf, 1'b1, 1'b1, rx_rxd};/" paula_uart.v > "$O/gen/paula_uart.v"
    ! cmp -s paula_uart.v "$O/gen/paula_uart.v" || { echo "paula_uart.v changed, check SERIAL"; exit 1; }
fi
# the core's own file list, without the PLL and the PSRAM side
SRC=$(python3 -I - "$T" <<'P'
import os, re, sys
R = sys.argv[1]
out = []
def qip(p):
    d = os.path.dirname(p)
    for l in open(p):
        m = re.search(r'-name (\w+) (?:\[file join \$::quartus\(qip_path\) )?"?([^"\]\s]+)', l)
        if l.lstrip().startswith('#') or not m: continue
        kind, f = m.groups()
        q = os.path.normpath(os.path.join(d if 'qip_path' in l else R, f))
        if any(x in f for x in ('psram', 'clocks_ch96', 'chipram', 'pll')): continue
        if os.path.basename(f) in ('a2065.v', 'hps_ext.v', 'paula_uart.v'): continue
        if kind == 'QIP_FILE': qip(q)
        elif kind in ('VERILOG_FILE', 'SYSTEMVERILOG_FILE') and os.path.exists(q) and q not in out: out.append(q)
qip(os.path.join(R, 'files_ch96.qip'))
print(' '.join(out))
P
)
PS=()
if [ "${REALPS:-0}" = 1 ]; then      # shorter: the chips' power-up wait and the passes of the calibration
    sed 's/\.PASSES(4)/.PASSES(1)/' ch96/chipram_top_ch96.sv > "$O/gen/chipram_top_ch96.sv"
    sed 's/PWRUP_CYCLES = 40000/PWRUP_CYCLES = 1000/' "$S/psram/psram_pair.sv" > "$O/gen/psram_pair.sv"
    sed 's/output reg         overrun = /output reg overrun \/*verilator public_flat_rd*\/ = /' ch96/chipram_ch96.sv > "$O/gen/chipram_ch96.sv"
    grep -q public_flat_rd "$O/gen/chipram_ch96.sv" || { echo "chipram_ch96.sv changed, check overrun"; exit 1; }
    PS=(-DREALPS -CFLAGS -DREALPS "$O/gen/chipram_top_ch96.sv" "$O/gen/chipram_ch96.sv" "$O/gen/psram_pair.sv" "$S/psram/psram.sv" "$S/psram/psram_cal3.sv")
fi
rm -f "$O"/copies/*
ALL=$(python3 -I "$H/sim_sources.py" "$O/copies" "$O/gen/a2065.v" "$O/gen/hps_ext.v" "$O/gen/paula_uart.v" $SRC "$O/gen/hps_io.sv" \
    "$S"/{video_mixer.sv,scandoubler.v,hq2x.sv,gamma_corr.sv,video_freak.sv,math.sv,mt32pi.sv,iir_filter.v} 2> "$O/copies.log")
verilator --cc --exe --no-timing -O3 -CFLAGS "-I$H" --x-assign fast --x-initial fast --top-module tb_top --Mdir "$O/obj_system" \
    -Wno-fatal -Wno-PROCASSWIRE -Wno-IMPLICIT -Wno-PINMISSING -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-BLKANDNBLK -Wno-UNOPTFLAT -Wno-TIMESCALEMOD -Wno-COMBDLY -Wno-LATCH \
    -DMISTER_FB=1 -DMISTER_FB_PALETTE=1 -DMISTER_CHAMELEON96=1 "-I$O/gen" "-I$T" "-I$T/rtl" "-I$T/rtl/tg68k" "-I$T/rtl/fx68k" "-I$S" \
    "$O/tg68.v" "$H/../dpram_strict.sv" "$T/rtl/sim/system/sim_lib/altsyncram.v" $ALL "${PS[@]}" \
    "$H/models.sv" "$H/tb_top.sv" "$H/sim_main.cpp" > "$O/verilate.log" 2>&1 || { grep -m20 '%Error' "$O/verilate.log"; exit 1; }
C=()
if [ -z "${CXX:-}" ] && command -v clang++ > /dev/null; then C=(CXX=clang++ LINK=clang++ CFG_GCH_IF_CLANG=.gch CFG_CXXFLAGS_PCH_I=-include-pch); fi
make -C "$O/obj_system" -j "${JOBS:-4}" -f Vtb_top.mk "${C[@]}" OPT_FAST=-O3 OPT_SLOW=-O1 OPT_GLOBAL=-O2 > "$O/make.log" 2>&1 || { grep -m12 'error' "$O/make.log"; exit 1; }
cp "$T"/rtl/fx68k/*.mem "$O/"
echo "built $O/obj_system/Vtb_top"
