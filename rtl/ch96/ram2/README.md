# Experimental Chip RAM on Chameleon96 port 2

Build `Minimig_chip.qpf` from the repository root with the pinned template.
This experimental revision still requires the dual APS6404L add-on. The
`Minimig_ch96` revision and the `ch96_new` branch retain the PSRAM implementation.
Only the `ch96_chip` workflow publishes `Minimig-AGA-Chip_YYYYMMDD_ch96.rbf`.
Use the branch-specific name to distinguish it from inherited RBFs.

## Why keep PSRAM connected?

The chipset cannot postpone a DMA slot. A DDR read can be delayed by
the HPS, a palette transfer or refresh. A read to the pair starts on
every Chip RAM access. A complete valid RAM2 cache hit supplies the
data sooner. Otherwise the normal pair transfer supplies all the words.
A delayed DDR reply can populate a later cache entry. It can never
replace a word that has already been promised to Agnus or the CPU.

This tests latency and timing margin. The number of available Amiga bus
slots and the number of PSRAM reads stay unchanged. Higher bandwidth on
the DDR interface alone does not increase the CPU clock or disk speed.

## Hardware

* The Amiga sees the same bank mapper. Chip RAM bytes 0 through 0x1fffff
  are mirrored at DDR3L 0x1a000000 through 0x1a1fffff, Avalon word base
  0x03400000. Slow RAM stays on the pair. RAM1 and the scaler are unchanged.
* Upon calibration the bridge zeros both copies using 524,288 long writes
  before releasing the core, about 55 ms at PAL. A normal soft reset does
  not repeat this. Each subsequent Chip RAM write invalidates the affected
  cache index. A write during a fill cancels the rest of that fill. Pending
  writes drain before new reads. Overflow of the 32-entry write queue
  disables the cache. It can only restart after calibration drops, all
  pending work drains and both copies are initialized again.
* The 2 KiB direct-mapped cache holds 256 eight-byte lines. An aligned
  even-line miss can prefetch the next line. A hit returns its first word
  after 12 memory clocks, or 16 for paired CPU reads to preserve the old
  second word through edge 20. The PSRAM path takes 20 or 21 clocks.
* RAM2 runs on the 100 MHz HPS user clock. The bridge and cache use
  the 141.88/143.18 MHz PSRAM clock. ALSA and palette requests stay at
  24.576 MHz. Each client holds one command stable across a synchronized
  request and acknowledgment. A complete response is buffered before
  playback, up to two beats for Chip RAM or 128 for the service port.
  Service requests take priority at command boundaries. The HPS safe
  terminators remain in place.
* Quartus generates a local copy of the template top and file list. The
  adapter checks the template hooks for uniqueness and leaves the pinned
  submodule clean. Both revisions use the existing setup, hold and
  PSRAM placement checks. The new revision also checks the synthesis
  report for the entire 18,944-bit M10K data and tag array.

## Reproduce

Run `bash rtl/ch96/sim/run_ram2.sh` with Icarus Verilog. It checks cold
initialization, byte lanes, line boundaries, store/fill races, burst
stalls, palette and audio responses, and the overflow fallback. Append
`+stress` for 16,384 randomized operations with variable response delays.
The cold boot test runs through the pair and port 2 with 1,024 words by
default. Set `FULL_CLEAR=1` for all 1,048,576 words and both guard words.

For the full model, first run `run_full.sh` with OUT as described in
[the port notes](../README.md#build-and-verification), then run

```sh
RAM2=1 CASES="2:4 3:4" bash rtl/ch96/sim/full/run_chipram.sh 16000
RAM2=1 ADF=1 CASES="15:4 15:8 46:4 46:8" PLUS="+pad=8.5 +starve" \
  bash rtl/ch96/sim/full/run_chipram.sh 52000
```

Set ADF_IMAGE and ADF_LBA for a local disk sector. Add +psram_only to
PLUS to feed the original pair data to the chipset under identical stimulus.
The full model preloads both memories and models RAM2 with fixed response
latency. The disk test uses a synthetic 68k program, sends 544 MFM words
through Paula and checks the raw sector in PSRAM, the RAM2 copy and
Fast RAM plus the 512 decoded bytes. It does not boot a retail Kickstart.
