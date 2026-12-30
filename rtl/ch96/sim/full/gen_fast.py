"""Generate a small original 68k ROM. No Kickstart image required."""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from cache_rom import fast_code

size = int(sys.argv[1])
assert size in (2, 4, 8)
last = 0x200000 + (size << 20)
addr = [0x200000, 0x200004, 0x200008, 0x20000c]
for edge in range(0x400000, last + 1, 0x200000):
    addr.extend([edge-8, edge-4])
    if edge != last:
        addr.extend([edge, edge+4])

def longword(x):
    return [x >> 16, x & 0xffff]

# Reset vectors, then enable instructions and clear the cache via MOVEC.
rom = [0x0003, 0xf000, 0x00f8, 0x0100] + [0x4e71]*124
rom += [0x46fc, 0x2700, 0x203c, 0, 9, 0x4e7b, 2]
# Configure the first Zorro II card at $200000.
rom += [0x13fc, 0x20, 0x00e8, 0x0048]
rom += fast_code(last-0x104)
values = {}
for i, a in enumerate(addr):
    values[a] = 0xace01234 ^ (i * 0x01010101)
    rom += [0x23fc] + longword(values[a]) + longword(a)
for a in addr[::-1] + addr:
    # MOVE.L abs,D0 / CMPI.L #value,D0 / BEQ.S +2 / BRA.S * (on error)
    rom += [0x2039] + longword(a) + [0x0c80] + longword(values[a]) + [0x6702, 0x60fe]
# Byte stores in both lanes at the very top of the selected board.
for lane in range(4):
    rom += [0x13fc, 0x51+lane] + longword(last-4+lane)
rom += [0x2039] + longword(last-4) + [0x0c80, 0x5152, 0x5354, 0x6702, 0x60fe]
# READ SECTORS, or READ MULTIPLE with two maximum-size blocks. Poll
# DRQ for each block and copy with MOVE.W or MOVE.L $DA2000,(A0)+.
multi = "--multi" in sys.argv
wide = "--long" in sys.argv
blocks, sectors = (2, 32) if multi else (1, 1)
words = blocks * sectors * 256
start = last - words * 2
cmd = 0xc4 if multi else 0x20
for reg, val in [(0x18, 0xe0), (8, blocks*sectors), (12, 0), (16, 0), (20, 0), (28, cmd)]:
    rom += [0x13fc, val, 0x00da, 0x2000+reg]
rom += [0x207c] + longword(start)
for _ in range(blocks):
    rom += [0x0839, 3, 0xda, 0x201c, 0x67f6]
    rom += [0x303c, sectors * (128 if wide else 256) - 1]
    rom += [0x20f9 if wide else 0x30f9, 0xda, 0x2000, 0x51c8, 0xfff8]
# Compare RDSK and the incrementing pattern, then jump to the last
# five words of the transfer. Only this routine can signal completion.
rom += [0x207c] + longword(start)
rom += [0x2018, 0x0c80, 0x5244, 0x534b, 0x6702, 0x60fe]
rom += [0x303c, words-2-5-1, 0x323c, 0x8102]
rom += [0xb258, 0x6702, 0x60fe, 0x5241, 0x51c8, 0xfff6]
rom += [0x4ef9] + longword(last-10)
assert len(rom) < 2048
print(''.join(f'{w:04x}\n' for w in rom), end='')
