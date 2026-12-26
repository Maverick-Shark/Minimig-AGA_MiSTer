#!/usr/bin/env python3
"""Random 68000 program + chipset setup as a 4M-word memory image for the full Minimig bench.
usage: gen_prog.py seed aga(0/1) out.hex [cacr]     ($readmemh with @addresses, word address = ram_address[22:1])"""
import random, sys
seed, aga, out = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3]
R = random.Random(seed); M = {}
KICK, SLOW = 0x780000, 0x400000          # ram_address byte offsets of $F80000 and $C00000
def put(b, ws):
    for i, w in enumerate(ws): M[b // 2 + i] = w & 0xFFFF
def l(v): return [v >> 16, v & 0xFFFF]
def movea(n, v): return [0x207C | n << 9] + l(v)
def reg(r, v): return [0x3D7C, v, r]     # move.w #v,(r,A6)
def d16(sz): return R.randrange(0, 0x3FFE) & (~1 if sz else ~0)
def ins():
    k, n, m = R.randrange(20), R.randrange(4), R.randrange(8); w = d16(1); b = d16(0)
    return ([0x3028 | m << 9 | n, w], [0x2028 | m << 9 | n, w], [0x1028 | m << 9 | n, b], [0x3140 | n << 9 | m, w],
            [0x2140 | n << 9 | m, w], [0x1140 | n << 9 | m, b], [0xD068 | m << 9 | n, w], [0xD168 | m << 9 | n, w],
            [0x4268 | n, w], [0x48E8 | n, 0x00FF, w], [0x4CE8 | n, 0x00FF, w], [0x4E71], [0xC0E8 | m << 9 | n, w],
            [0x30D8 | 4 << 9 | 5], [0x20D8 | 4 << 9 | 5], [0xD040 | m << 9 | n],
            [0x4EB9] + l(R.choice([0xC08000, 0xF81000, 0x018000])),
            reg(0x180 + 2 * R.randrange(32), R.getrandbits(16)), [0x302E | m << 9, R.choice([2, 4, 6, 0x1E])],
            reg(0x120 + 2 * R.randrange(16), R.getrandbits(3) if 0 else R.choice([4, 0x3000, 0x3ffc])))[k]
def ptrs(): return movea(0, 0x040000) + movea(1, 0xC40000) + movea(2, 0x048000) + movea(3, 0xC48000) + movea(4, 0x050000) + movea(5, 0xC50000)
def sub(n): return sum((ins() if (x := 0) is None else safe() for _ in range(n)), []) + [0x4E75]
def safe():
    while True:
        i = ins()
        if i[0] != 0x4EB9: return i
def blit():
    con0 = R.choice([0x09F0, 0x0FCA, 0x0BFA, 0x01F0, 0x0D3C, 0x0100]); w = R.randrange(1, 12); h = R.randrange(1, 14)
    r = reg(0x40, con0 | R.randrange(16) << 12) + reg(0x42, R.randrange(16) << 12) + reg(0x44, R.getrandbits(16)) + reg(0x46, R.getrandbits(16))
    for p, a in ((0x50, 0x60000), (0x4C, 0x64000), (0x48, 0x68000), (0x54, 0x6C000)):
        a += R.randrange(0, 0x2000) & ~1; r += reg(p, a >> 16) + reg(p + 2, a & 0xFFFF)
    for x in (0x60, 0x62, 0x64, 0x66): r += reg(x, 2 * R.randrange(8))
    return r + reg(0x58, h << 6 | w)
# reset vectors and boot code in Kickstart (also seen at 0 through the overlay)
boot = [0x46FC, 0x2700, 0x13FC, 3, 0x00BF, 0xE201, 0x13FC, 2, 0x00BF, 0xE001] + movea(6, 0xDFF000) + movea(7, 0x03F000)
boot += reg(0x9A, 0x7FFF) + reg(0x96, 0x7FFF) + reg(0x80, 0) + reg(0x82, 0x8000) + reg(0x8E, 0x1C81) + reg(0x90, 0x2CC1)
boot += reg(0x92, 0x38) + reg(0x94, 0xD0) + reg(0x88, 0)
for i in range(4): boot += reg(0xA0 + 16 * i, 7) + reg(0xA2 + 16 * i, 0x1000 * i) + reg(0xA4 + 16 * i, 40) + reg(0xA6 + 16 * i, 124 + i) + reg(0xA8 + 16 * i, 40)
if len(sys.argv) > 4: boot += [0x203C] + l(int(sys.argv[4], 0)) + [0x4E7B, 0x0002]      # move.l #cacr,d0; movec d0,cacr
boot += reg(0x20, 7) + reg(0x22, 0x8000) + reg(0x96, 0x83FF) + reg(0x88, 0) + [0x4EF9] + l(0x010000)
put(KICK, l(0x03F000) + l(0xF80100)); put(KICK + 0x100, boot); put(KICK + 0x1000, sub(24))
main = ptrs()
for _ in range(R.randrange(6, 12)):
    main += sum((ins() for _ in range(25)), [])
    if R.random() < .7: main += blit()
main += [0x4EF9] + l(0x010000)
put(0x010000, main); put(0x018000, sub(24)); put(SLOW + 0x8000, sub(24))
# copper: all bitplanes, mode changes during the frame, colours
cop = []
for p in range(8):
    a = 0x80000 + 0x8000 * p + (2 * R.randrange(8) if seed & 1 else 0); cop += [0xE0 + 4 * p, a >> 16, 0xE2 + 4 * p, a & 0xFFFF]
for s in range(8): cop += [0x120 + 4 * s, 7, 0x122 + 4 * s, 0x4000 + 0x100 * s]
y = 0x1A
while y < 0xF8:
    pl = R.randrange(1, 9 if aga else 7); hi = R.randrange(2)
    if hi and not aga: pl = min(pl, 4)
    cop += [y << 8 | 1, 0xFFFE, 0x100, hi << 15 | (pl & 7) << 12 | 0x200 | (pl >> 3) << 4]
    if aga: cop += [0x1FC, R.choice([0, 1, 3, 0xF, 0xC, 5])]
    cop += [0x108, 2 * R.randrange(4), 0x10A, 2 * R.randrange(4), 0x180, R.getrandbits(12)]
    y += R.randrange(3, 12)
put(0x8000, cop + [0xFFFF, 0xFFFE])
for s in range(8): put(0x74000 + 0x100 * s, [0x1C40 + 0x10 * s, 0xF000] + [R.getrandbits(16) for _ in range(100)])
for a in range(0x40000, 0x5C000, 2): M.setdefault(a // 2, R.getrandbits(16))
for a in range(0x78000, 0x7C000, 2): M.setdefault(a // 2, R.getrandbits(16))
for a in range(0x60000, 0x70000, 2): M.setdefault(a // 2, R.getrandbits(16))
for a in range(0x80000, 0xC0000, 2): M.setdefault(a // 2, R.getrandbits(16))
for a in range(0x40000, 0x5C000, 2): M.setdefault((SLOW + a) // 2, R.getrandbits(16))
with open(out, "w") as f:
    last = None
    for a in sorted(M):
        if a != (last or -2) + 1: f.write("@%x\n" % a)
        f.write("%04x\n" % M[a]); last = a
