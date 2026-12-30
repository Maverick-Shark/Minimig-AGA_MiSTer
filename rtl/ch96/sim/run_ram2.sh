#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
out=${OUT:-$(mktemp -d)}
mkdir -p "$out"
iverilog -g2012 -s tb_slots -o "$out/slots" rtl/ch96/sim/tb_slots.sv rtl/ch96/chipram_ch96.sv
vvp "$out/slots"
# Quartus accepts a procedural assignment to this untyped SV port.
# Give the Icarus copy an explicit variable type.
sed -E 's/output +\[7:0\] ram_bcnt/output reg [7:0] ram_bcnt/' template/sys/ddr_svc.sv > "$out/ddr_svc.sv"
iverilog -g2012 -s tb_ram2 -o "$out/ram2" rtl/ch96/sim/tb_ram2.sv \
    rtl/ch96/ram2/ram2_chip.sv rtl/ch96/ram2/ram2_port.sv "$out/ddr_svc.sv"
vvp "$out/ram2"
