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
  0x03400000. Slow RAM stays on the pair. RAM1 addresses and the scaler are unchanged.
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
* The experimental revision computes the ROM and RTG arbiters' wait
  signals assuming each respective client is requesting. Idle clients can
  see ready earlier. Active requests keep the original priority, burst
  ownership and stall behaviour. This shortens the return path through
  the two arbiters. The generated SDC adds placement margin for the CPU
  and DDR paths. The final timing analysis uses the same clocks and limits.
* The Fast RAM cache acknowledges a hit from its existing registered WAIT
  state. The first returned beat of a miss still sets a separate sticky
  acknowledgement. With `RAM2=1`, the memory, Fast RAM and disk benches
  also compare that signal with the previous logic every clock.

## Results on 06be3c4

Keep the PSRAM pair for Chip RAM. Cache hits return data earlier, but the
hybrid did not improve the worst DMA margin. A DDR-only design using this
bridge would miss chipset deadlines even at an optimistic read latency.

The full Verilator model measures the first returned word at the Chip RAM
clock, after crossing the bridge. The nominal response time in the table
is from acceptance by the DDR model to sampling by the 100 MHz port.
Each row reports one workload. A late fill can still help a later access.
A miss with no new burst uses the PSRAM pair while the bridge is occupied.

| Workload | DDR response | Chip reads | Cache hits | New bursts | First beat in time | Late | Miss without burst |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| ADF sector and copy | 200 ns | 1,352 | 1,277 | 75 | 0 | 75 | 0 |
| AGA program 4 | 200 ns | 6,685 | 3,200 | 2,679 | 0 | 2,679 | 806 |
| AGA program 4 | 100 ns | 6,685 | 3,104 | 3,503 | 3,430 | 73 | 78 |

* All 73 late replies at 100 ns were for DMA. The AGA runs matched the
  stock bus, video and audio hashes. At 200 ns the minimum interval from
  data to DMA use was two PSRAM clocks (about 14 ns) with either source
  selected. This is a functional simulation measurement, distinct from
  the post-fit timing slack.
* Two local DD images each supplied one sector. All eight combinations
  of image, 68020 Max or 68EC030, and 4 or 8 MiB Z2 passed with two host
  stalls per transfer. The fixed program and transfer length produce the
  same read pattern for both sectors. The tests do not establish that a
  full Workbench boot or a particular disk image will run reliably.
* Icarus verified 524,288 paired writes with randomized port stalls,
  matching DDR addresses and byte enables, and checked the two guard
  words in the PSRAM models. The separate stress run exercised 10,990
  reads, 5,521 writes, service traffic, forced overflow and recovery.
* The full model reports PSRAM hold-time violations with its default
  0.3 ns output skew. It prints only the first three per chip. The
  68EC030 / 8 MiB disk test also passed without those warnings in a
  local copy using the cold clear test's illustrative 2.5 ns SIO skew.
  Neither setting measures board skew.
* In a separate local check, three 512 KiB Kickstart images gave matching
  early traces with and without cached reads. Even a longer 175,000
  colour-clock run with Kickstart 3.2 was still reading ROM and had made
  no Chip RAM accesses. Only the synthetic tests above exercised the cache.

## Reproduce

Run `bash rtl/ch96/sim/run_ram2.sh` with Icarus Verilog. It checks cold
initialization, byte lanes, line boundaries, store/fill races, burst
stalls, palette and audio responses, and the overflow fallback. Append
`+stress` for 16,384 randomized operations with variable response delays.
The cold boot test runs through the pair and port 2 with 1,024 words by
default. Set `FULL_CLEAR=1` for all 1,048,576 words and both guard words.

Run `RAM2=1 bash rtl/ch96/sim/run_memory.sh` for the cache and RTG checks
and `RAM2=1 bash rtl/ch96/sim/full/run_fast.sh` for the CPU and IDE tests.

For the full model, first run `run_full.sh` with OUT as described in
[the port notes](../README.md#build-and-verification), then run

```sh
RAM2=1 CASES="2:4 3:4" PLUS="+pad=8.5" bash rtl/ch96/sim/full/run_chipram.sh 16000
RAM2=1 ADF=1 CASES="15:4 15:8 46:4 46:8" PLUS="+pad=8.5 +starve" \
  bash rtl/ch96/sim/full/run_chipram.sh 52000
```

The default RAM2 latency is 18 wait clocks plus two interface clocks.
Set `DEFS="+define+RAM2_LAT=8"` for the 100 ns comparison.
Set ADF_IMAGE and ADF_LBA for a local disk sector. Add +psram_only to
PLUS to feed the original pair data to the chipset under identical stimulus.
The full model preloads both memories and models RAM2 with fixed response
latency. The disk test uses a synthetic 68k program, sends 544 MFM words
through Paula and checks the raw sector in PSRAM, the RAM2 copy and
Fast RAM plus the 512 decoded bytes. It does not boot a retail Kickstart.
