# Minimig on the Chameleon96 (work in progress)

Maverick-Shark fork, branch `ch96-teiram`: this is teiram's design with four changes. The top level is
`sys_top` from this repository's `sys/` (Chameleon96 parts behind `MISTER_CHAMELEON96`, pads in `ch96/`),
not `template/sys/ch96_top.sv`. `rtl/rtg_blit.v` (newer than teiram's base) keeps the RTG memory at
$19000000. A register stage (`ddr_pipe.sv`) sits before and after `rtg_arb`, so the three DDR3 arbiters are
not one long combinational path at 113.5 MHz, and the read data of that port is registered once before
them (a command waits one clock in each stage, read data one clock). `rtl/ddram_ctrl.v` no longer reads
downwards from the first line of an 8 MB block: the DDR3 address translation jumps there, and the first
8 bytes of Zorro III RAM could read as wrong data. `sim/ddr_chain/run.sh` simulates both. The board status
and test results below are teiram's, not from this fork.

Board status (Dec 26 2026): Kickstart 1.3 and Workbench 1.3 from floppy boot into the GUI; R-Type plays with
sound and no graphic glitches; cold power-on works.

Chip and slow RAM go to the two PSRAMs in lockstep (`template/sys/psram/psram_pair.sv`). A
read takes 20 clocks of 141.9 MHz (141 ns), more than the stock 141 ns slot allows, so each
access must start in the half colour clock before its slot.

## Look-ahead of the DMA slot (`pk_*` ports of `agnus.v`)

During cck=0 they give the access Agnus will make in the next cck=1 half: bus taken, memory
needed, address, direction, burst length and blitter write data. Every engine computes its
own next slot from the current state plus the register write in flight (nothing else changes
at the end of a cck=0 half). They are side outputs: the stock build is unchanged (28 outputs
compared with the original, no difference in 1.6 M colour clocks).

One behaviour differs, only with `MISTER_CHAMELEON96`: disk DMA takes its slot on Paula's
request as it was half a slot earlier (`agnus_diskdma.v`). A later request waits for the next
disk slot; if the request goes away in that moment, the slot is taken and nothing is moved.
Disk write data is not in the look-ahead: it comes from Paula in the slot itself.

Known gaps, both on the sprite slots only: a write to VBSTOP or BEAMCON0 in the half slot before
the slot, on the last vertical blanking line; and a VHPOSW write that jumps to a sprite slot
from the half slot where the sprite is being evaluated (1 case in 3 M random colour clocks).

Check: `bash rtl/ch96/sim/run_lookahead.sh [ccks]` (6 random runs, every slot compared).

## CPU accesses to chip and slow RAM

Measured with the full Minimig and random programs (`sim/full/run_full.sh`; 68000, 68010, 68020,
68030): at the first clk_28 edge of the cck=1 half, grant (`~l_as & _ta_n & ~(dbr & dbs)`, no
CIA), address, direction and write data already are those of the access in the cck=0 half that
follows. No access without that grant and no grant without an access. The 68000 asserts
UDS/LDS a clock too late for writes, so `fx68k` gives the lanes early (`pkUDSn`, `pkLDSn` ->
`cpu_wrapper.chip_pk_uds/lds`).

68020/68030: `minimig.v` forces turbo chip and turbo Kickstart (`cachecfg`) once the overlay
is off, so their fetches use the CPU port of `sdram_ctrl`. Here Kickstart must go to DDR3
and turbo chip must be off (chip RAM fetches then use the chip bus).

## The bridge (`chipram_ch96.sv`)

One access per colour clock (40 clk_ram): Agnus' request is sampled at edge 25, the CPU's (or a
disk DMA write) at edge 5, and starts a clock later or when the PSRAM pair is free. Burst
words are rotated into the order of the stock SDRAM burst.

`sim/full/run_chipram.sh` runs the full Minimig with chip/slow RAM on `chipram_ch96` + `psram_pair` + two
chip models. Every word is compared, where the stock logic uses it, with a reference memory that has
the stock `sdram_ctrl` timing, and each run is repeated on that memory: bus, video and audio
hashes must be equal. Covered: 68000/010/020/030, OCS and AGA, 1/2/4 word fetches, long CPU
accesses, blits, copper, audio, sprites, disk DMA both ways (requests and data injected).
Random programs, not Amiga software; Kickstart is an ideal memory there.

Smallest clk_ram count between data and use seen in the runs (C = calibrated coarse point; the board has C=3):

| | C=3 | C=4 |
|---|---|---|
| CPU word | 9 | 8 |
| Agnus word, 1-word fetch | 8..10 | |
| Agnus word 0 of a 4-word fetch from the last word of its line | 4 | 3 |

The last row is the tightest point: the addressed word comes last. By calculation it is 2
clocks at C=3 right after a 32-bit CPU access, which the .sdc assumes. Only bitplane/sprite
pointers not aligned to 8 bytes with FMODE=3 hit it.

The second word of a 32-bit CPU read has its own register (`rdata2`), as in `sdram_ctrl`: the
CPU takes it in the next half slot, when a wide Agnus fetch may already be arriving.

## Project

`Minimig_ch96.qpf/.qsf/.sdc`, `files_ch96.qip`. `template/` is the Template_MiSTer_ch96 submodule.
Timing depends on the seed. The tight path is the hit logic of the stock `cpu_cache_new` (clk_114); on ch96 it is two LUT
levels deep and leaves out address bit 28, which only tells Zorro II RAM from chip RAM (not cached there). Seed 6 has
+0.048 ns in the worst PAL condition (clk_ram). NTSC runs 0.9 % faster and needs 0.065 there. Check both, setup and hold, after
any RTL change.
Not done yet: the Action Replay's NMI vector (read from ROM through `ar_vsel`) and CD32/CDTV chip DMA.
Tested on the board: 68000 and 68020, OCS and AGA (Nexus 7), PAL and NTSC, Kickstart 1.3/3.1/3.2, one hour of
running. Not tested: hard disk, RTG.

Known issues:
- The 68030 is experimental: Nexus 7 stays on its first part (it plays on the 68020), and xSysInfo crashes at random
  without fast RAM. Cause unknown; the 68030 emulation is the original core's.
- 68020 Max and the 68030 are much faster with fast RAM (2 MB or more). Without it, code in chip RAM only has the 256-byte
  instruction cache of the A1200 setting (`ic_cpu` in `cpu_wrapper.v`), as there is no turbo chip RAM here.
- 68030 fast RAM: the menu's 256M and 384M both give 128 MB.
- Main_MiSTer_ch96 must be the version of Dec 26 2026 or later: older ones use DDR3 addresses beyond the board's 512 MB.

## Kickstart and cartridge (`rom_ch96.sv`)

In DDR3, byte $18800000 + `ram_address`, the same place the 68020/030 fetch it from through `ddram_ctrl`
(turbo Kickstart). `minimig.v` decodes ROM cycles without the bus phase (`GARY_ROM`) and holds DTACK (`rom_nrdy`)
until the word is there. Main's uploads come the same way with the CPU halted. A 2 KB cache is looked
up at every clk_28, before AS, so a hit has no wait state: Kickstart 1.3's memory clear loop takes 22.04 CPU
clocks per pass, as on an ideal ROM. Only misses wait for DDR3, so ROM code is nearly cycle-exact.

DDR3 map: $10000000 Zorro III (128 MB), $18000000 Zorro II, $18800000 Kickstart, $19000000 RTG,
$19800000 shared: drive sounds $19800000-$19BFFFFF, A2065 mailbox $19F00000, file share $19FF4000. Zorro III
is one 128 MB board. The RTG driver keeps using $27000000; `Minimig.sv` maps it.

Main needs the same three addresses: `DSND_ADDR` (`minimig_config.cpp`), `SHMEM_ADDR` (`minimig_share.cpp`) and
`DDR3_FLAT_BASE` (`minimig_a2065_ddr3.h`), under `CHAMELEON96` on the local branch `minimig-ch96` of Main_MiSTer. An older Main polls the file share beyond the board's 512 MB: do not use it with this core.

Test: `PLUS="+rom +upload" run_chipram.sh` (Avalon model with random latency; checks the upload and every ROM
word). A Kickstart image as program: `$readmemh` at word $3C0000, `+rom +nodsk +where`.
