#!/usr/bin/env python3
"""Cache test program for the full Minimig bench: tight loops, code that rewrites itself and clears the
cache, a routine 256 bytes away (same cache lines), ROM calls. Counts passes in chip RAM $30000.
usage: gen_loop.py out.hex [cacr, default 1]"""
import sys
l = lambda v: [v >> 16 & 0xFFFF, v & 0xFFFF]
C = int(sys.argv[2], 0) if len(sys.argv) > 2 else 1
M = {}
def put(b, ws):
    for i, w in enumerate(ws): M[b // 2 + i] = w
put(0x780000, l(0x3F000) + l(0xF80100))
put(0x780100, [0x46FC, 0x2700, 0x13FC, 3, 0xBF, 0xE201, 0x13FC, 2, 0xBF, 0xE001, 0x203C] + l(C) + [0x4E7B, 2, 0x7400, 0x4EF9] + l(0x10000))
put(0x781000, [0x5281, 0x5281, 0x5281, 0x4E75])                      # addq.l #1,d1 x3; rts
jsr = lambda a: [0x4EB9] + l(a)
main = [0x303C, 60, 0x5281, 0x51C8, 0xFFFC]                          # 61 x (addq.l #1,d1; dbra)
main += jsr(0x10102) + jsr(0xF81000)
main += [0x5282, 0x3602, 0x0243, 0x007F, 0x0043, 0x7800, 0x33C3] + l(0x10100 + 0x100)   # moveq #n,d4 written into the routine
main += [0x203C] + l(C | 8) + [0x4E7B, 2] + jsr(0x10200) + jsr(0x10200) + [0x33C4] + l(0x30002) + [0x33C2] + l(0x30000)
main += [0x4EF9] + l(0x10000)
put(0x10000, main); put(0x10102, [0x5281] * 6 + [0x4E75]); put(0x10200, [0x7800, 0x5281, 0x4E75])
with open(sys.argv[1], "w") as f:
    last = None
    for a in sorted(M):
        if a != (last if last is not None else -2) + 1: f.write("@%x\n" % a)
        f.write("%04x\n" % M[a]); last = a
