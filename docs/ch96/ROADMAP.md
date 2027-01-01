# Minimig-AGA on Chameleon96: roadmap

Updated 2026-12-29. Branch `ch96-teiram` of `Maverick-Shark/Minimig-AGA_MiSTer`. Prepared with Claude Code.

The port follows [teiram/Minimig-AGA_MiSTer_ch96](https://github.com/teiram/Minimig-AGA_MiSTer_ch96) (`745310f`),
merged on top of MiSTer-devel `7251946`. The first roadmap (an own design) is in the history of branch `ch96`.

## What is fixed

- Top level `sys_top`; the `sys/` framework stays, Chameleon96 parts behind `MISTER_CHAMELEON96`.
- Chip and slow RAM: two PSRAMs in lockstep at 141.875 MHz. Kickstart and fast RAM: DDR3.
- `template/` submodule (teiram/Template_MiSTer_ch96) at `ea9aebc`.
- Linux program: teiram/Main_MiSTer_ch96, commit `8cb5701` or newer.
- DDR3 used by the FPGA, all below 512 MB (Linux has the first 256 MB):

| Address | Use |
|---|---|
| `0x10000000` | Zorro III fast RAM (128 MB) |
| `0x18000000` | Zorro II fast RAM |
| `0x18800000` | Kickstart and cartridge ROM |
| `0x19000000` | RTG card memory |
| `0x19800000` | drive sounds; A2065 at `0x19F00000`; shared folder at `0x19FF4000` |
| `0x1E800000` | scaler framebuffers |

## How each step is verified

- **V1 static:** `docs/ch96/verify/check_ch96_project.py` (CI job `static`) or a written review.
- **V2 dynamic:** simulation or Quartus, mostly in CI (workflow `ch96-build`).
- **V3 independent:** the board [HW], or a reviewer who did not do the work [REV].

A step is done when all three pass. Results go in [`verify/LOG.md`](verify/LOG.md).

## Step 0 — Analysis and first roadmap (done)

V1, V2, V3: done on branch `ch96`.

## Step 1 — Chameleon96 project with `sys_top` (done)

V1: static checks. V2: Quartus 17.0 in CI. V3: your Quartus 17.1 build and boot.

## Step 2 — Move to teiram's design (this branch)

- V1: static checks: files, addresses below 512 MB, and his changes unmodified.
- V2: his three simulations (slot look-ahead, CPU accesses, chip RAM on PSRAM models); Quartus compile with
  seeds 6, 1 and 3; DE10-Nano synthesis still passes.
- V3: your board (Step 3).

## Step 3 — First boot on your board

Load the RBF, start the freshly built Linux program, press F12. Settings first: 68000, ECS, 0.5 MB chip +
0.5 MB slow, Kickstart 1.3, one floppy (ADF).

- V1: the Linux program's log shows the Chameleon96 addresses (`0x19...`), none at `0x27...`.
- V2: rerun the simulations for any fix.
- V3: [HW] OSD opens, Kickstart screen, Workbench boots, sound, PAL and NTSC.

## Step 4 — Timing margin

teiram's build has very little margin (+0.048 ns in PAL; NTSC needs a bit more than it has). In this fork the
DDR3 arbiter chain failed first; `rtl/ch96/ddr_pipe.sv` puts register stages into it, and its read data
is registered once as well. The simulation of that wiring (`rtl/ch96/sim/ddr_chain`) also found that the
first 8 bytes of Zorro III RAM could read as wrong data, because of a jump in the DDR3 address map that
comes from teiram's port; `rtl/ddram_ctrl.v` is fixed.

- V1: no constraint in `Minimig_ch96.sdc` matches nothing.
- V2: Quartus 17.1 and CI: positive slack for PAL and NTSC, setup and hold.
- V3: [HW] ten cold starts and one hour of running.

## Step 5 — Features nobody has tested: hard disk, RTG, drive sounds, network

- V1: review of each DDR3 address and driver.
- V2: RTG blitter simulation with the `0x19000000` base.
- V3: [HW] each feature on the board.

## Step 6 — Known gaps: CD32/CDTV chip DMA, Action Replay NMI, 68030

- V1: review of the missing paths.
- V2: a simulation that shows each problem, then the fix.
- V3: [HW] a CD32 title, the Action Replay freeze button, a 68030 program.

## Step 7 — Keep up with MiSTer-devel and teiram

- V1: static checks after each merge.
- V2: simulations and CI builds.
- V3: [HW] short boot test.
