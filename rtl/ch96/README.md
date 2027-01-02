# Minimig-AGA for Chameleon96

This is branch `ch96_cld`: [MiSTer-devel at 484b1b9](https://github.com/MiSTer-devel/Minimig-AGA_MiSTer/commit/484b1b9),
the Chameleon96 port of branch `ch96_new` at 2fec861 on top of it, and the fixes below. That port also
uses [Manuel Teira's work at 745310f](https://github.com/teiram/Minimig-AGA_MiSTer_ch96/commit/745310f).
Teira's [Chameleon96 template](../../template) is a submodule. The fan's PWM control comes with it: set
`CH96_FAN_FREQ` and `CH96_FAN_DUTY` in `MiSTer.ini` (50 Hz and 50 % by default).

**Everything here was tested in simulation, and the build meets its timing checks. It has not been on a board yet.**

It needs the PSRAM add-on with two APS6404L, a Chameleon96 Main from 26 December 2026 or later (older ones
use addresses beyond the board's 512 MB) and a board image that leaves the upper 256 MB to the FPGA.
Copy the `.rbf` to `_Unstable` on the SD card and put a Kickstart image at `games/Amiga/KICK.ROM`, or
select one in the Amiga menu. The core shares its menu, settings and media folder with teiram's Minimig.

## Why the fast CPU types crashed

The same programs, run on every branch in simulation with 2, 4 and 8 MB of Fast RAM:

| CPU type | MiSTer | ch96 | ch96-teiram | ch96_new to 28 Dec | ch96_new since 29 Dec | ch96_cld |
| --- | --- | --- | --- | --- | --- | --- |
| 68EC020 | ok | ok | ok | ok | ok | ok |
| 68020 Max | **wrong data** | **wrong data** | **wrong data** | **wrong data** | ok | ok |
| 68EC030, 68030 | ok | ok | **old code** | **old code** | ok | ok |

The size of Fast RAM makes no difference. Two faults in the caches do:

* **68020 Max, Fast RAM.** This type is the only one that lets software switch the Fast RAM cache off. A
  store in that time went to memory but not to a copy the cache still held. Once the cache was on again
  the CPU read the old data, or ran the old code. Stores now update the copy with the cache off too.
* **68EC030 and 68030, Chip RAM.** Their Chip RAM instruction cache never saw the 68030's commands to clear
  it: the bits in CACR read back as 0, and the logic looked at the register. After loading a program the
  CPU could run what had been there before. The command is now taken from the write itself. The MiSTer core
  is not affected, because it does not use this cache with a 68030.

Both lead to random "Software Failure" boxes, because AmigaOS loads and relocates code all the time.
ch96_new has these two fixes since 29 December. If a build with them still crashes, the cause is one of the
points below or something the simulation does not show.

### What ch96_cld changes besides

These faults are real in the design. How often they strike on a board is not known.

* **The memories of the Fast RAM cache could lose data.** The cache runs at 113.5 MHz and took its addresses
  straight from the CPU, up to 5.6 ns after they were needed at the first clock edge (measured in a 17.1
  build). Quartus warns that a memory block can lose what it holds when its address changes at a clock
  edge, on reads too ([message 176045](https://resources.altera.com/quartushelp/23.1/msgs/msgs/ifsac_fsac_ram_metastability_info.htm)).
  The memories are now off in that clock. The speed is the same.
* **A cache clear and the CPU could write one entry in the same clock**, which leaves it undefined. It came up
  3 to 8 times in each random program as 68EC030 and 68030, at most once as 68020 Max, never as 68EC020.
  The clear and the CPU now wait for each other.
* **Lines read in advance survived a CPU reset.** They could belong to the previous Kickstart.
* **Hard disk: two reads in a row could return the same word twice** (68020 Max and 68EC020, also in the
  MiSTer core). The usual copy loops store each word before they read the next, and were never affected.
  Every access now ends before the next one starts.
* **A slow build could find the wrong CPU clock edge.** Quartus now checks this path (it has 4.5 ns to spare).
* **Late paths at 113.5 MHz.** Fast RAM, ROM, RTG, drive sounds and Ethernet share the DDR3 port through a
  chain of arbiters. The port's wait signal ran through all of them and then through an adder, and missed the
  clock by 0.8 ns in the first 17.1 build of this branch. It is shorter now, and so is the acknowledge of the
  Fast RAM cache. Formal proofs (Yosys) show that both do the same as before.
* **Every day gave another fit.** The build date is part of the text that Main reads, and that text was made of
  logic cells. The same source could pass its timing on one day and miss it on the next. The text is in a block
  RAM now, so only its contents change: builds dated 30 December 2026 and 5 January 2027 have exactly the same
  timing.

## Memory

[MEMORY.md](MEMORY.md) lists what the original core keeps in SDRAM, DDR3 and block RAM, and where this port
puts it. In short:

| Storage | Byte range | Use |
| --- | --- | --- |
| PSRAM pair | `000000-1FFFFF` | Up to 2 MB Chip RAM |
| PSRAM pair | `400000-57FFFF` | Up to 1.5 MB Slow RAM |
| DDR3L | `10000000-17FFFFFF` | One 128 MB Zorro III board |
| DDR3L | `18000000-187FFFFF` | Zorro II Fast RAM, 2, 4 or 8 MB |
| DDR3L | `18800000-18FFFFFF` | Kickstart, mirrors and cartridge space |
| DDR3L | `19000000-197FFFFF` | RTG, including the hardware blitter |
| DDR3L | `19800000-19FFFFFF` | Drive sounds, Ethernet mailbox and file share |

Zorro II Fast RAM starts at `$200000` and ends at `$400000`, `$600000` or `$A00000`. The 8 MB setting crosses
`$7FFFFF/$800000` without a jump in the physical address. Zorro III has 128 MB for both large menu choices.
**The menu comes from Main and still shows 256 and 384 MB.** The Amiga's RTG driver may still give the
DE10 address `27000000`: scanout and the blitter use `19000000` plus the 23-bit offset.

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

## Build with Quartus 17.1

1. `git clone --recurse-submodules -b ch96_cld https://github.com/Maverick-Shark/Minimig-AGA_MiSTer`
   (or `git submodule update --init template` in an existing clone). To take a newer template:
   `git submodule update --remote template`, then build and test again.
2. Open `Minimig_ch96.qpf`, revision `Minimig_ch96` (Cyclone V 5CSEBA6U19I7), and start the compilation.
   It takes 40 minutes or more. Add files in `files_ch96.qip`, not in the Quartus window.
3. The flow ends with two checks. `check_timing.tcl` wants setup and hold met with a margin for NTSC, whose
   clocks are 0.9 % faster than the PAL ones Quartus analyses. The template's `psram_place_check.tcl` wants
   the PSRAM registers next to their pins. **If one of them reports an error, do not use the `.rbf`**,
   even though Quartus has written it. Change `SEED` in `Minimig_ch96.qsf` and compile again.
4. The result is `output_files/Minimig_ch96.rbf`.

With 17.1.0 Build 590 (Lite) and the `SEED` in the project the tightest path has 0.33 ns to spare at 113.5 MHz,
over all eight corners from -40 to 100 °C. The build takes 81 % of the logic and 61 % of the block RAM. `SEED` 7
passes as well, 2 misses by 0.3 ns.

GitHub compiles this branch with the same version after every push, with
[`ch96.yml`](../../.github/workflows/ch96.yml) and the template's workflow. It takes about 40 minutes. If both
checks pass, the result is pushed to [`releases`](../../releases) as `Minimig-AGA_YYYYMMDD_ch96.rbf`, so pull
before your next push. If one fails, nothing is published, and the page of the run under *Actions* says why.
Changes that only touch documents, `releases` or `rtl/ch96/sim` do not start it.

The PSRAM pins are HPS loan I/O, which Quartus does not time. In this build CE# and the data reach them 0.9 to
1.8 ns after SCLK in the fast corner and 1.9 to 3.6 ns in the slow one. The data sheet asks for 2 to 3 ns of
hold, so this is on the short side in a fast, cold chip. Launching half a clock later would leave 0 to 2.6 ns of
setup, which is no better, so it stays as the template has it. If the board test below finds errors in Chip RAM,
the next thing to try is an SCLK from a PLL output of its own, about 1 ns earlier.

## Check it on the board

1. The PSRAM first: [PSRAMTest](https://github.com/shaeon/PSRAMTest_MiSTer_ch96) at 142 MHz should run for
   some minutes with 0 errors. If it does not, no Minimig build can be stable on that module.
2. The board test, which needs no AmigaOS: copy `boardtest.rom` to `games/Amiga`, select it as the ROM in the
   Amiga menu and set 2 MB of Chip RAM. It checks ROM, Fast RAM, Chip RAM and the caches, then runs random
   programs, over and over. The screen is blue during the first pass (some seconds), then green, or red from the
   first error on. Let it run for some minutes as 68EC020, 68020 Max, 68EC030 and 68030 with 2, 4 and 8 MB.
   ch96_new up to 28 December fails line 4 as 68020 Max and line 5 as 68EC030 and 68030. A red screen on this
   branch means that something goes wrong on the board that the simulation does not show. The numbers on it
   say where.
3. Boot as 68EC020 with 2 MB, then the same disk as 68020 Max, 68EC030 and 68030, then 4 and 8 MB.
4. Note the number in the red box. The first half is the alert, the second the task: `80000003` address
   error, `80000004` illegal instruction, `8000000B` Line-F, `81000005` damaged memory list.

`bash rtl/ch96/sim/board/run_board.sh boardtest.rom` makes the file. The random programs of the board test must
leave the same results as in the simulation, which the script runs first.

## Tests with Verilator

They need Verilator 5, GHDL, Icarus Verilog, Python 3, a C++ compiler and, for the 68k programs,
`binutils-m68k-linux-gnu`. All of them print PASS or FAIL. `OUT` is where they build.

```sh
export OUT="$(mktemp -d)"
bash rtl/ch96/sim/stress/run_stress.sh             # CPU, caches, Fast RAM: random programs, 2/4/8 MB
bash rtl/ch96/sim/system/run_system.sh             # the whole core with the chipset at work, and the hard disk
bash rtl/ch96/sim/run_memory.sh                    # decoder, cache snoops, blitter barrier
bash rtl/ch96/sim/run_pair.sh                      # the template's PSRAM pair
bash rtl/ch96/sim/full/run_fast.sh                 # Fast RAM and IDE
bash rtl/ch96/sim/run_lookahead.sh 1500000         # Agnus' announcements
PLUS=+short_reset bash rtl/ch96/sim/full/run_full.sh 12000
bash rtl/ch96/sim/full/run_chipram.sh 16000        # Chip RAM with the real PSRAM controller
```

`run_stress.sh` runs the real TG68K, `cpu_wrapper`, DDR3 controller and caches. The programs mix reads,
writes, copies, interrupts and self-modifying code in Fast RAM, Chip RAM and ROM, and switch and clear the
caches. Every word the CPU takes is compared with a reference. The DDR3 port has random delays and block
RAM behaves as the hardware does, undefined after a collision ([dpram_strict.sv](sim/dpram_strict.sv)).
Every program also runs with the CPU signals random in the first fast clock after they change. To see
the faults of another branch, point it at a checkout:

```sh
git worktree add ../teiram origin/ch96-teiram
TREE=../teiram bash rtl/ch96/sim/stress/run_stress.sh 3:8:81 2:8:smc-chip     # cpu:MB:program
```

`run_system.sh` does the same with the whole core: display, sprites, copper, blits and disk transfers from
Main's side of the bus. `REALPS=1` puts in the real PSRAM controller with its calibration and two modelled
chips. The simulator also boots a ROM. The free AROS ROM as 68020 Max with 8 MB:

```sh
OUT=/tmp/sys SERIAL=1 bash rtl/ch96/sim/system/build.sh
cd /tmp/sys && obj_system/Vtb_top --rom aros-rom.bin --ext aros-ext.bin --cpu 0x03 --mem 0x33 --ms 6000 --frame screen.ppm
```

### More Chip RAM and disk cases

```sh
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

## Remaining limitations

- The Action Replay NMI vector and CD32/CDTV DMA to Chip RAM remain unsupported.
- Teira reported 68030 issues with Nexus 7 and xSysInfo on his build. The 68030 is still experimental here.
- Chip RAM fetches on the 68020 Max and 68030 use the chip bus and a small instruction cache. Fast RAM makes
  these types much faster.
- AmigaOS itself was not run in the simulations, only the free AROS ROM.

## Kickstart and cartridge

Main uploads the ROM with the CPU halted. The chipset and the fast 68020/030 path
share its DDR3L mapping at `18800000` plus the mapped ROM address. The chipset
checks a 2 KiB cache before AS. A miss delays DTACK until the word arrives.

Main and the FPGA must use matching shared addresses. Drive sounds start at
`19800000`, the A2065 mailbox at `19F00000` and file sharing at `19FF4000`.
