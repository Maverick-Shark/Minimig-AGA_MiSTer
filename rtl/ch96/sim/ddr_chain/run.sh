#!/bin/bash
# The DDR3 arbiters and register stages exactly as Minimig.sv wires them (cut out of it), in front of
# ddram_ctrl and a DDR3 model: tb_ddr_chain.sv, 4 seeds. Two broken copies must fail, so the test is
# known to see those faults.   run.sh [build folder]
set -e
H=$(cd "$(dirname "$0")" && pwd); R=$(cd "$H/../../../.." && pwd); O=${1:-$H/obj}
mkdir -p "$O/real" "$O/nogate" "$O/nohold"
die() { echo "FAIL: $*"; exit 1; }

sed -n '/^wire \[28:0\] a2065_mem_address;/,/^wire \[15:0\] fastchip_dout;/p' "$R/Minimig.sv" | sed '$d' > "$O/real/chain.vh"
grep '^assign blt_barrier_req_q' "$R/Minimig.sv" >> "$O/real/chain.vh" || die "no barrier line in Minimig.sv"
for i in low_pipe io_pipe; do grep -q "^ddr_pipe $i" "$O/real/chain.vh" || die "no $i in the cut wiring"; done
# fault 1: the blitter's barrier does not wait for its writes in the register stage
sed 's/ & ~lowp_wr_pending;/;/' "$O/real/chain.vh" > "$O/nogate/chain.vh"
if cmp -s "$O/real/chain.vh" "$O/nogate/chain.vh"; then die "fault 1 not applied"; fi
# fault 2: the register stage never tells its master to wait
cp "$O/real/chain.vh" "$O/nohold/chain.vh"
sed "s/assign s_waitrequest = .*/assign s_waitrequest = 1'b0;/" "$R/rtl/ch96/ddr_pipe.sv" > "$O/nohold/ddr_pipe.sv"
if cmp -s "$R/rtl/ch96/ddr_pipe.sv" "$O/nohold/ddr_pipe.sv"; then die "fault 2 not applied"; fi

build() {  # variant, ddr_pipe source
	verilator --binary --timing -j 0 -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD \
	  +define+MISTER_CHAMELEON96=1 -I"$O/$1" --top-module tb_ddr_chain -Mdir "$O/$1/v" -o vchain \
	  "$H/tb_ddr_chain.sv" "$2" "$H/dpram.sv" "$R/rtl/sim/system/ddr3_model.sv" \
	  "$R/rtl/cpu_cache_new.v" "$R/rtl/ddram_ctrl.v" "$R/rtl/A2065/a2065_ddram_arbiter.v" \
	  > "$O/$1/build.log" 2>&1 || { grep -m9 -A3 '%Error' "$O/$1/build.log"; die "build of '$1'"; }
}
build real   "$R/rtl/ch96/ddr_pipe.sv"
build nogate "$R/rtl/ch96/ddr_pipe.sv"
build nohold "$O/nohold/ddr_pipe.sv"

# temporary diagnosis: the same wiring without the register stages, and without barriers
mkdir -p "$O/bypass"; cp "$O/real/chain.vh" "$O/bypass/chain.vh"
cat > "$O/bypass/ddr_pipe.sv" <<'EOT'
module ddr_pipe(input wire clk, input wire rst, input wire [28:0] s_address, input wire [7:0] s_burstcount,
	input wire s_read, input wire s_write, input wire [63:0] s_writedata, input wire [7:0] s_byteenable, output wire s_waitrequest,
	output wire [28:0] m_address, output wire [7:0] m_burstcount, output wire m_read, output wire m_write,
	output wire [63:0] m_writedata, output wire [7:0] m_byteenable, input wire m_waitrequest, output wire wr_pending);
	assign {m_address, m_burstcount, m_read, m_write, m_writedata, m_byteenable} = {s_address, s_burstcount, s_read, s_write, s_writedata, s_byteenable};
	assign s_waitrequest = m_waitrequest, wr_pending = 1'b0;
endmodule
EOT
build bypass "$O/bypass/ddr_pipe.sv"
for s in 1 2 3 4 5 6 7 8; do
	for v in real bypass; do echo "-- seed $s, $v: $("$O/$v/v/vchain" +verilator+seed+$s 2>&1 | grep -E 'PASS|Fatal' | cut -c1-400)"; done
	echo "-- seed $s, real, no barriers: $("$O/real/v/vchain" +verilator+seed+$s +nobar 2>&1 | grep -E 'PASS|Fatal' | cut -c1-400)"
done
for f in nogate nohold; do
	if "$O/$f/v/vchain" +verilator+seed+1 > "$O/$f/run.log" 2>&1; then die "the broken copy '$f' passes"; fi
	echo "broken copy '$f' fails as it should: $(grep -v '^- ' "$O/$f/run.log" | head -2 | tr '\n' ' ' | cut -c1-220)"
done
