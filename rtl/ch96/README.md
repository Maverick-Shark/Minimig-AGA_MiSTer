# Minimig-AGA for Chameleon96

See [the ch96_chip RAM2 experiment](ram2/README.md) for the alternative build.

**Experimental build for the dual PSRAM add-on.** Install a Chameleon96 Main dated
26 December 2026 or newer. Older versions can try to use addresses beyond the board's
512 MiB of DDR3L. Use a board image reserving the upper 256 MiB for the FPGA.

Copy `releases/Minimig-AGA_YYYYMMDD_ch96.rbf` to `_Unstable` on the SD card or
install the Minimig-AGA entry from the Chameleon96-devel distribution. Put your own
Kickstart image at `games/Amiga/KICK.ROM` or select it in the Amiga menu. The filename
distinguishes this build from teiram's Minimig. The core still identifies itself
to Main as `Minimig` so both builds share the OSD, configuration and media directory.

This port combines [MiSTer-devel at 484b1b9](https://github.com/MiSTer-devel/Minimig-AGA_MiSTer/commit/484b1b9)
with [Manuel Teira's port at 745310f](https://github.com/teiram/Minimig-AGA_MiSTer_ch96/commit/745310f)
and the [Chameleon96 template](../../template). The older `ch96` clock-test project is separate.
Teira reported board tests on his own build. Those results do not establish HDMI,
Kickstart 3.2, ADF or HDF compatibility on this branch.

## Memory map

| Storage | Byte range | Use |
| --- | --- | --- |
| APS6404L pair | `000000–1FFFFF` | Up to 2 MiB Chip RAM |
| APS6404L pair | `400000–57FFFF` | Up to 1.5 MiB Slow RAM |
| DDR3L | `10000000–17FFFFFF` | One 128 MiB Zorro III board |
| DDR3L | `18000000–187FFFFF` | Zorro II Fast RAM, 2, 4 or 8 MiB |
| DDR3L | `18800000–18FFFFFF` | Kickstart, mirrors and cartridge space |
| DDR3L | `19000000–197FFFFF` | RTG, including the hardware blitter |
| DDR3L | `19800000–19FFFFFF` | Drive sounds, Ethernet mailbox and file share |

The two PSRAMs each supply one byte of a 16-bit word. The FPGA uses block RAM for
caches, FIFOs and local buffers. The template's video scaler starts at `1E800000`.

Zorro II starts at Amiga address `00200000`. Its exclusive end is `00400000`,
`00600000` or `00A00000` according to AutoConfig. The CPU and CD DMA share the decoder.
The 8 MiB setting spans the Amiga's `007FFFFF/00800000` boundary without wrapping the
physical address. Zorro III uses the 128 MiB setting for both large menu choices
(256 and 384 MiB). **The menu is supplied by Main and still shows the larger sizes.**

The fast CPU path maps the Kickstart mirrors at `A80000` and `B00000` like Gary.
On a miss, the DDR controller limits the initial burst and subsequent reads to the
current 8 MiB page. The ROM cache never reads the next line across the RTG boundary.
The Amiga driver may still supply a DE10 address at `27000000`. Scanout and the blitter
use `19000000` plus the 23-bit offset.

## HDF and ADF reads

The ARM runs Main under Linux. Main opens the image on the backing filesystem.
Linux can cache file pages in its own DDR3L region below `10000000`. Neither
image has a fixed physical address. Fast RAM holds any buffers and programs
the guest allocates there. No part of the Fast RAM window is reserved for disks.

| Fast RAM setting | Amiga byte addresses | Physical DDR3L byte addresses |
| --- | --- | --- |
| 4 MiB | `00200000–005FFFFF` | `18000000–183FFFFF` |
| 8 MiB | `00200000–009FFFFF` | `18000000–187FFFFF` |

- **HDF**. [Main's IDE code](https://github.com/teiram/Main_MiSTer_ch96/blob/d98ab96b1fff8da4b526ae099d48f5d1a0ad0b52/ide.cpp#L803-L888)
  reads up to 32 sectors into a 16 KiB Linux buffer per IDE channel.
  The selected [Gayle](../gayle.v) interface has a separate
  [16 KiB FPGA buffer per channel](../ide.v#L242-L310). For fast reads,
  Main sets DRQ before sending the payload. If the CPU catches up, Gayle
  holds the data access until the next pair of 16-bit words is available.
  The 68k reads the IDE data register at `DA2000` and the driver selects
  the destination. The Fast-IDE menu option changes the bus route. Both
  routes advertise fast transfers to Main.
- **ADF**. [Main's floppy code](https://github.com/teiram/Main_MiSTer_ch96/blob/d98ab96b1fff8da4b526ae099d48f5d1a0ad0b52/support/minimig/minimig_fdd.cpp#L200-L341)
  reads a 512-byte sector and sends 544 MFM words to
  [Paula's 4 KiB FPGA FIFO](../paula_floppy_fifo.v). An empty FIFO
  suspends read DMA. Agnus writes the words to Chip RAM in PSRAM at
  the address specified by DSKPT. The guest can later copy data into
  Fast RAM. The DDR3L buffer at `19800000` holds drive sound samples only.

[Main polls the floppy before the two IDE channels](https://github.com/teiram/Main_MiSTer_ch96/blob/d98ab96b1fff8da4b526ae099d48f5d1a0ad0b52/support/minimig/minimig.cpp#L125-L145).
A filesystem read can delay either service. AmigaOS alert `80000004` reports
an illegal instruction. The prompt to wait for disk activity before rebooting
does not measure I/O latency. Reproducing the alert requires more than a
successful sector transfer.

### Reusing memory for code

Two cache failures were reproduced with short 68k programs on the RTL in
`Minimig-AGA_20261228_ch96.rbf`. Both could deliver an old instruction after
a successful write.

* On the 68030 and 68EC030 the Chip RAM instruction cache missed the clear
  commands in MOVEC to CACR. The register masks these write-only bits on
  readback. The wrapper now receives the commands on the write cycle, including
  a single-entry clear using CAAR.
* On 68020 Max, a store while caching was off could leave a valid Fast RAM
  data line stale. The next instruction fetch could use that line after
  caching resumed. CPU stores and DMA snoops now update matching lines even
  while hits are disabled.

These tests reproduce stale instructions independently of disk speed.
They do not establish which instruction caused a particular AmigaOS alert.
Alert `8000000B` means a Line-F exception. The task address identifies the
task, not the faulting instruction.

### DDR write timing

The controller samples the address, both data halves, byte enables and
transfer type together during cache lookup. The next 114 MHz edge handles
the queue and longword merge. This separates TG68K register selection from
the queue logic without changing the DDR address map or CPU clock.
`run_memory.sh` checks split 020 writes, paired 030 writes, interruption
between the halves of a longword and the byte order of the HPS share.

### Incomplete reads in Main

At Main revision `d98ab96`, a short file read can leave bytes from a previous
read in the IDE buffer. The floppy path can even compute a valid MFM checksum
over stale bytes. This was reproduced by requesting two sectors from a file containing
only one complete sector and 100 additional bytes.
Slow delivery of a complete sector did not reproduce that failure.

The optional [Main patch](host/minimig-short-reads.patch) reports a failed
Minimig IDE block as an ATA uncorrectable read error and skips encoding a
short floppy sector. Main retries the same floppy sector on a subsequent
request. Persistent read failures still require repairing or replacing the
image or storage. This patch changes the ARM executable separately from
the FPGA build. The cause of the reported AddDataTypes crash remains open.

The following test compiles the patched Main file I/O, IDE and MFM code on Linux
in a temporary directory. It uses synthetic files and stubs the board I/O.
Pass a clone containing the specified commit. The test leaves the clone intact.

```sh
bash rtl/ch96/host/run_reads.sh /path/to/Main_MiSTer_ch96
```

To build Main with the change, apply the patch in a clean Chameleon96 Main
checkout at `d98ab96` using `git apply /path/to/minimig-short-reads.patch`,
then use that project's Chameleon96 ARM build procedure.

## Chipset timing

The PSRAM pair takes 20 or 21 clocks at about 142 MHz to return the first word.
The original slot is only 20 clocks. The chipset therefore prepares the next request
while the previous half of the colour clock is running.

### Agnus and the CPU

During `cck=0`, the `pk_*` outputs of `agnus.v` predict the next DMA address,
direction, burst length and blitter data. Each engine accounts for the pending
register write. That includes vertical blanking changes and a VHPOSW jump into
a sprite slot while the evaluations for that slot are still in progress.

On Chameleon96, disk DMA reserves the slot from Paula's earlier request. A later
request waits for the next disk slot. A withdrawn request leaves the slot unused.
Write data still comes from Paula during the actual slot.

CPU accesses use the chip bus. The 68000 presents UDS and LDS one clock later than
the address on writes, so `fx68k` exports the upcoming byte enables. The 68020 Max
and 68030 use an instruction cache for Chip RAM and fetch turbo Kickstart from DDR3L.

### PSRAM schedule

The bridge counts 40 RAM clocks per colour clock, starting at `cck=1`. Its three
sampling points have matching constraints in `Minimig_ch96.sdc`.

| RAM edge | Request sampled | First possible issue |
| --- | --- | --- |
| 2 | CPU read | 3 |
| 5 | CPU write or disk DMA write | 6 |
| 25 | Agnus look-ahead | 26 or when the pair is ready |

At calibrated coarse capture settings C=4 and C=5, a 32-bit CPU read can occupy
28 clocks. An AGA burst starting at word 3 needs 27 more clocks to deliver that
word. Starting the CPU read at edge 6 made it arrive at edge 61, one clock after
the chipset needed it. Starting at edge 3 leaves two clocks of margin at edge 60.
The bridge rotates the remaining words into SDRAM order and holds the second CPU
word separately for the next half slot. Settings beyond C=5 are unverified.

## Build and verification

Clone `ch96_new` with `--recurse-submodules`. Build revision `Minimig_ch96` for the
Cyclone V 5CSEBA6U19I7. The push workflow uses teiram's reusable Quartus job.
The default branch controls availability of scheduled and manual GitHub Actions runs.
Timing is sensitive to fitter placement. The PLL starts in PAL and switches to NTSC
at a clock rate about 0.9% faster. Check setup and hold for each new build.

Run from the repository root with Icarus Verilog, GHDL, Verilator, Python 3 and a C++ compiler.

```sh
export OUT="$(mktemp -d)"
bash rtl/ch96/sim/run_memory.sh
bash rtl/ch96/sim/run_pair.sh
bash rtl/ch96/sim/full/run_fast.sh
bash rtl/ch96/sim/run_lookahead.sh 1500000
PLUS=+short_reset bash rtl/ch96/sim/full/run_full.sh 12000
bash rtl/ch96/sim/full/run_chipram.sh 16000
for d in 6.5 8.5; do
    PLUS="+pad=$d" CASES="2:4 3:4" bash rtl/ch96/sim/full/run_chipram.sh 16000
done
PLUS="+rom +upload" CASES="2:4 3:4" bash rtl/ch96/sim/full/run_chipram.sh 16000
ADF=1 PLUS="+pad=8.5" bash rtl/ch96/sim/full/run_chipram.sh 58000
ADF=1 PLUS="+pad=8.5 +starve" bash rtl/ch96/sim/full/run_chipram.sh 58000
```

The standalone Fast RAM program uses the TG68K, CPU wrapper, AutoConfig and DDR
controller. It rewrites and executes a Fast RAM routine across a cache disable
and enable, checks longword and byte accesses, copies synthetic sectors
from Gayle into the top of Fast RAM and runs code delivered by the transfer.
The bench also compares every word directly in DDR3L. It exercises word and
longword PIO, delayed data after DRQ, variable DDR waitrequest and two
consecutive 16 KiB blocks. The waits counter measures only selected IDE reads
held by Gayle, in simulated 28 MHz clock cycles.

In one 68EC030 simulation with 4 MiB, longword PIO and 44 extra clocks between
host words, the CPU waited 10,823 clocks. The whole program took 528 µs.
Announcing DRQ after filling the buffer removed the IDE data waits and raised
the total time to 573 µs. The second case spends longer polling for DRQ.
These are synthetic delays, independent of SD card speed.

By default the chipset test uses a fixed-latency fast port, generates synthetic DMA
requests and checks PSRAM against the original chip bus timing. The ROM upload
case also models stalls on the DDR3L bus.

`ADF=1` uses the real Paula floppy FIFO and the cached DDR controller. An original
boot ROM rewrites a Chip RAM subroutine and tests both instruction cache clear
commands. It selects DF0, programs disk DMA and waits for DSKBLK. The host supplies
a generated sector or a sector from a local 880 KiB DD image as 544 MFM words.
The CPU copies the raw words to the end of Fast RAM and decodes the 512-byte
payload across the Amiga address `00400000` or `00800000`. It compares the
decoded data with the original bytes. The bench checks PSRAM and DDR3L directly.
The default CPU modes are 68020 Max, 68EC030 and 68030 with 2 MiB Chip RAM and
4 or 8 MiB Fast RAM.

After preparing `OUT` as above, use a local image and a zero-based sector number
from 0 to 1759. The generated test files in `OUT` include the sector data.

```sh
ADF=1 ADF_IMAGE=/path/to/disk.adf ADF_LBA=0 PLUS="+pad=8.5 +starve" \
  bash rtl/ch96/sim/full/run_chipram.sh 58000
```

With `+starve` the host lets the FIFO drain twice and waits a further
4,000 clocks each time. The test checks that DMA remains pending, no extra words
are written and the transfer resumes at the correct offset.
These are functional simulations. They do not run Kickstart, AmigaOS or Main.

The pad delays are assumptions. At the template model's 0.3 ns SIO delay relative
to SCLK, the model reports input hold warnings. The pair test also uses an
illustrative 2.5 ns SIO delay with CE# unchanged. It checks all three capture
settings without input timing warnings in that case. The FPGA timing report
does not measure delays through the HPS loan pins. Board verification is needed.

### Remaining limitations

- The Action Replay NMI vector and CD32/CDTV DMA to Chip RAM remain unsupported.
- Teira reported 68030 issues with Nexus 7 and xSysInfo on his build. The 68030
  remains experimental here. The reported Kickstart 3.2 disk loading issues with
  4 or 8 MiB of Fast RAM still need verification on a board.
- Chip RAM fetches on the 68020 Max and 68030 use the chip bus and a small
  instruction cache. Installing Fast RAM can improve performance.

## Kickstart and cartridge

Main uploads the ROM with the CPU halted. The chipset and the fast 68020/030 path
share its DDR3L mapping at `18800000` plus the mapped ROM address. The chipset
checks a 2 KiB cache before AS. A miss delays DTACK until the word arrives.

Main and the FPGA must use matching shared addresses. Drive sounds start at
`19800000`, the A2065 mailbox at `19F00000` and file sharing at `19FF4000`.
