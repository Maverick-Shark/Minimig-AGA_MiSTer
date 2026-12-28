# Minimig-AGA for Chameleon96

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
```

The standalone Fast RAM program uses the TG68K, CPU wrapper, AutoConfig and DDR
controller. It checks longword and byte accesses, requests a synthetic sector from
the Gayle IDE interface and copies it into the last 512 bytes of the board. It
compares every word before jumping into Fast RAM to report completion.

By default the chipset test uses a fixed-latency fast port, generates synthetic DMA
requests and checks PSRAM against the original chip bus timing. The ROM upload
case also models stalls on the DDR3L bus.

`ADF=1` uses the real Paula floppy FIFO and the cached DDR controller. An original
boot ROM selects DF0, programs disk DMA and waits for DSKBLK. The host supplies
one generated 512-byte Amiga sector encoded as 544 MFM words. The CPU copies the
sector from Chip RAM to the end of the Fast RAM board and compares it. The bench
also checks the stored words directly in both PSRAM models and DDR3L. It runs the
68020 Max and 68EC030 with 4 and 8 MiB using the Amiga menu configuration bytes.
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
