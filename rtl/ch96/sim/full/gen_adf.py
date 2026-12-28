"""Generate one Amiga DD sector and an original boot ROM for the ADF transfer test."""
from functools import reduce
from operator import xor
from pathlib import Path
import struct

def longs(v):
    return [v >> 16, v & 0xffff]

def write(file, words, start=''):
    Path(file).write_text(start + ''.join(f'{v:04x}\n' for v in words))

# Amiga MFM encodes the odd bits before the even bits of a block.
mask = 0x55555555
def encode(block):
    return [(v >> 1) & mask for v in block] + [v & mask for v in block]

payload = bytes((i ^ (i >> 4) ^ 0x58) & 255 for i in range(512))
data = encode(struct.unpack('>128I', payload))
header = encode([0xff00000b]) + encode([0] * 4)
blocks = header + encode([reduce(xor, header)]) + encode([reduce(xor, data)]) + data
sector = [0xaaaa, 0xaaaa, 0x4489, 0x4489]
prev = 1
for d in blocks:
    clocks = ~((d << 1) | (d >> 1) | (prev << 31)) & 0xaaaaaaaa
    sector += longs(d | clocks)
    prev = d & 1
assert len(sector) == 544
write('sector.hex', sector)

def custom(addr, value):
    return [0x33fc, value, 0xdf, 0xf000 + addr]

def byte(addr, value):
    return [0x13fc, value] + longs(addr)

for mb in (4, 8):
    top = 0x200000 + (mb << 20) - len(sector) * 2
    rom = longs(0x3f000) + longs(0xf80100) + [0x4e71] * 124
    rom += [0x46fc, 0x2700] + byte(0xbfe201, 3) + byte(0xbfe001, 2)  # overlay off
    rom += [0x203c, 0, 9, 0x4e7b, 2] + byte(0xe80048, 0x20)
    rom += byte(0xbfd300, 0xff) + byte(0xbfd100, 0x77)  # CIAB motor and DF0
    rom += custom(0x9a, 0x7fff) + custom(0x9c, 0x7fff) + custom(0x96, 0x8210)
    rom += custom(0x20, 1) + custom(0x22, 0) + custom(0x24, 0x8000 + len(sector)) * 2
    rom += [0x0839, 1, 0xdf, 0xf01f, 0x67f6]  # wait for DSKBLK
    ptrs = [0x207c, 1, 0, 0x227c] + longs(top) + [0x303c, len(sector)-1]
    rom += ptrs + [0x32d8, 0x51c8, 0xfffc]  # MOVE.W (A0)+,(A1)+
    rom += ptrs + [0xb348, 0x6702, 0x60fe, 0x51c8, 0xfff8]  # CMPM.W
    rom += [0x33fc, 0x600d, 3, 0, 0x60fe]
    write(f'adf-{mb}.hex', rom, '@3c0000\n')
