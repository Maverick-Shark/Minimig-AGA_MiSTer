"""Small self-modifying routines for the TG68K test ROMs."""

def longword(x):
    return [x >> 16, x & 0xffff]

def movec(value, reg=2):
    return [0x203c] + longword(value) + [0x4e7b, reg]

def store(addr, value):
    # MOVE.L #<MOVEQ #value,D1 / RTS>,addr
    return [0x23fc, 0x7200 | value, 0x4e75] + longword(addr)

def execute(addr, expected):
    # JSR addr / CMPI.L #expected,D1 / BEQ.S +2 / BRA.S * (on error)
    return [0x4eb9] + longword(addr) + [0x0c81, 0, expected, 0x6702, 0x60fe]

def chip_code():
    # Keep the subroutine's cache index away from the calling code in ROM.
    # An unrelated fetch at the same index would evict the stale entry.
    addr = 0x110fc
    return (movec(addr, 0x802) + store(addr, 1) + execute(addr, 1)
            + store(addr, 2) + movec(5) + execute(addr, 2)  # clear CAAR entry
            + store(addr, 3) + movec(9) + execute(addr, 3))  # clear all

def fast_code(addr):
    # Use Z2 for the stack too (the standalone bench has no Chip RAM).
    # Prime a data line, rewrite it with caching disabled, then force an
    # instruction fetch to the same address after re-enabling the cache.
    return ([0x2e7c, 0x20, 0x4000] + store(addr, 1) + [0x2239] + longword(addr)
            + movec(0) + [0x4e71]*4 + store(addr, 2) + movec(1)
            + [0x4e71]*4 + execute(addr, 2))
