# sim_copies.sh <out dir>  (run in rtl/): copies of core files with constructs that simulate
# differently from the hardware, rewritten with the same meaning. The core files stay untouched.
O=$1
# hpos written by two always blocks (Verilator rejects it)
sed -e 's/output reg  \[8:0\] hpos,/output [8:0] hpos,/' -e 's/hpos\[8:1\] <=/hpos_h <=/' \
    -e 's/^always @(cck) hpos\[0\] = cck;/reg [8:1] hpos_h=0; assign hpos={hpos_h,cck};/' agnus_beamcounter.v > "$O/beam.v"
# initialised regs inside a clocked block: Verilator runs the initialisation at every clock
sed -E 's/reg \[5:0\] ide_cfg = 0;/reg [5:0] ide_cfg;/; s/reg \[4:0\] cpu_cfg = 0;/reg [4:0] cpu_cfg;/' userio.v > "$O/userio_s.v"
# blocking assignments between clocked blocks: the result depends on the simulator's order (COPJMPx got lost)
sed -E 's/^(\s*)(copjmp1|copjmp2|strobe1|strobe2|strobe) = (.*);/\1\2 <= \3;/' agnus_copper.v > "$O/copper_s.v"
sed -E 's/^(\s*)out=mem/\1out<=mem/' paula_floppy_fifo.v > "$O/fifo_s.v"
[ "$(diff agnus_copper.v "$O/copper_s.v" | grep -c '^>')" = 9 ] && [ "$(diff paula_floppy_fifo.v "$O/fifo_s.v" | grep -c '^>')" = 1 ] || { echo "sim_copies.sh: a source file changed, check it"; exit 1; }
# disk DMA without a floppy: requests and data from tb_chipram.v
sed -e 's/^assign dmal = .*/assign dmal = tb_chipram.fdl;/' -e 's/^assign dmas = .*/assign dmas = tb_chipram.fds;/' \
    -e 's/^assign data_out = dskbytr | dskdatr;/assign data_out = dskbytr | (busrd ? tb_chipram.lf : 16'"'"'d0);/' paula_floppy.v > "$O/floppy_s.v"
[ "$(diff paula_floppy.v "$O/floppy_s.v" | grep -c '^>')" = 3 ] || { echo "sim_copies.sh: paula_floppy.v changed"; exit 1; }
