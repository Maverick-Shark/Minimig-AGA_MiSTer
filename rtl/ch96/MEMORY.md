# Where Minimig-AGA keeps its memory

The original core on the DE10-Nano, and this port on the Chameleon96. Addresses with `$` are Amiga
addresses, the others are byte addresses in the board's memory.

## The two boards

| | DE10-Nano (MiSTer) | Chameleon96 |
| --- | --- | --- |
| SDRAM | 32 to 128 MB module, 16 bits at 113.5 MHz | none |
| PSRAM | none | two APS6404L-SQN, 8 MB each, on 4-bit buses. Run in lockstep they are one 16-bit memory of 16 MB at 141.9 MHz |
| DDR3 | 1 GB on 32 bits. Linux has the lower half, the FPGA `20000000-3FFFFFFF` | 512 MB on 16 bits. Linux has the lower half, the FPGA `10000000-1FFFFFFF` |
| Block RAM | 553 M10K blocks of 10 Kbit | the same |

## Who uses what

| Amiga device | Amiga address | Original core | Chameleon96 |
| --- | --- | --- | --- |
| Chip RAM, 0.5 to 2 MB | `$000000-$1FFFFF` | SDRAM `000000-1FFFFF` | PSRAM `000000-1FFFFF` |
| Slow RAM, up to 1.5 MB | `$C00000-$D7FFFF` | SDRAM `400000-57FFFF` | PSRAM `400000-57FFFF` |
| Kickstart, 256 or 512 KB | `$F80000-$FFFFFF` | SDRAM `780000-7FFFFF` | DDR3 `18F80000-18FFFFFF` |
| Second half of a 1 MB ROM | `$E00000-$E7FFFF` | SDRAM `600000-67FFFF` | DDR3 `18E00000-18E7FFFF` |
| HRTmon, Action Replay | `$A00000-$AFFFFF` | SDRAM `200000-2FFFFF` | DDR3 `18A00000-18AFFFFF` |
| Zorro II Fast RAM, 2, 4 or 8 MB | `$200000-$9FFFFF` | DDR3 `30000000-307FFFFF` (address modulo 8 MB) | DDR3 `18000000-187FFFFF` (contiguous) |
| Zorro III Fast RAM, first board | from AutoConfig | DDR3 `28000000-2FFFFFFF`, 128 MB | DDR3 `10000000-17FFFFFF`, 128 MB |
| Zorro III Fast RAM, second board | from AutoConfig | DDR3 `30000000-3FFFFFFF`, 256 MB | no room, left out |
| RTG graphics card | `$02000000` or Zorro III | DDR3 `27000000-277FFFFF` | DDR3 `19000000-197FFFFF` |
| Drive sounds | none | DDR3 `27800000` | DDR3 `19800000` |
| A2065 Ethernet mailbox | card at `$E90000` and up | DDR3 `1FF00000` | DDR3 `19F00000` |
| Shared folder | `$DD4000-$DD5FFF` | DDR3 `27FF4000` | DDR3 `19FF4000` |
| Linux console, scaler | none | DDR3 `22000000`, `20000000` | DDR3 `1D000000-1E7B7FFF`, `1E800000-1FFFFFFF` |

Hard disk and floppy images have no place of their own: Main reads them from the card and hands them
over sector by sector through block RAM.

## Block RAM

The same in both cores unless noted. Sizes from the Quartus 17.1 build of this port, which uses about
290 KB in about 340 of the 553 blocks.

| Purpose | KB | M10K |
| --- | --- | --- |
| Fast RAM cache: 4 KB for instructions, 4 KB for data (each two ways of 256 lines of 8 bytes), and the tags | 10.5 | 24 |
| A second cache of that kind in front of the SDRAM. **Original core only** | 10.5 | 24 |
| Kickstart cache for the chip bus, 256 lines of 8 bytes. **Chameleon96 only** | 2.8 | 4 |
| Chip RAM instruction cache of the 68020/030, 64 long words | 0.4 | 3 |
| CPU cores: fx68k microcode, TG68K registers | 5.0 | 8 |
| CPU speed tables (A1200, 40 and 50 MHz types) | 13.5 | 17 |
| Hard disk buffers: 16 KB per channel, two channels, twice (Gayle on the chip bus and the fast route) | 64 | 64 |
| Floppy FIFO | 4 | 5 |
| Akiko (CD32): sector buffer, NVRAM, FIFOs | 19.6 | 20 |
| CDTV: sector FIFO, NVRAM, memory card | 32 | 35 |
| CD audio | 8 | 7 |
| Denise colour tables, sprite pointers | 2 | 7 |
| RTG blitter: row buffer, palette | 17 | 15 |
| Cartridge register mirror, Toccata, drive sounds, MT32-pi | 3.1 | 8 |
| Video: HQ2x lines, scaler, OSD, gamma, masks | 107 | 120 |

## How each memory is reached

**Chip and Slow RAM.** The chipset has a fixed rhythm: a colour clock of 280 ns with one slot for Agnus
and one for the CPU, 141 ns each. Agnus takes up to four words per slot (AGA), the CPU up to two. SDRAM
answers well inside a slot. The PSRAM pair needs 20 or 21 clocks of 141.9 MHz for the first word, all of
the slot, so Agnus announces its next access half a colour clock ahead (see the
[README](README.md#chipset-timing)).

**Kickstart.** The original core copies it to SDRAM. The PSRAM has no slots left for it here, so it is in
DDR3. The chip bus reads it through its own small cache, the fast CPU types through the Fast RAM cache.

**Fast RAM and RTG.** All of it goes through one DDR3 controller at 113.5 MHz with the cache above. A miss
reads a burst through the HPS bridge and takes some 20 to 40 clocks. Writes go into a queue and update
matching cache lines. DMA from the CD controllers and the blitter's barrier use the same port.

## What this means for each CPU type

| Type in the menu | CPU core and speed | Fast RAM cache | Chip RAM instruction cache |
| --- | --- | --- | --- |
| 68000 | fx68k, 7 MHz | always on | not used |
| 68EC020 | TG68K, held to the speed of an A1200 | always on | follows CACR |
| 68020 Max | TG68K, full speed | **follows CACR: software switches it off and on** | follows CACR |
| 68EC030, 68030 | TG68K, 40 MHz, 50 MHz or full speed | always on | **follows CACR and its 68030 clear bits** |

The two bold entries are where the crashes came from. They have nothing to do with the size of Fast RAM:
2, 4 and 8 MB fail in the same way. The [README](README.md#why-the-fast-cpu-types-crashed) has the details.
