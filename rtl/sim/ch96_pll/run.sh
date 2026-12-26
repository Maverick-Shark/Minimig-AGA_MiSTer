#!/bin/bash
# Step 2 V2: simulate ch96_pll_ctrl and ch96_diag with Verilator.
set -euo pipefail
cd "$(dirname "$0")/../../.."
OUT=$(mktemp -d)
verilator --version
verilator --binary --timing -j 0 -Wno-fatal --timescale 1ps/1ps -I. --Mdir "$OUT" \
  --top-module tb_ch96_pll rtl/sim/ch96_pll/tb_ch96_pll.sv rtl/ch96_pll_ctrl.sv \
  rtl/ch96_diag.sv template/sys/psram/diag/hex_overlay.sv
"$OUT"/Vtb_ch96_pll
