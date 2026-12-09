#!/usr/bin/env python3
"""DDR3 map checks for the Minimig ch96 port (ROADMAP Appendix A, Step 8).

What it does
  1. Reads the DDR3 base constants that are hard-coded in the RTL and checks
     them against the DE10-Nano map (so the table cannot silently drift).
  2. Shows where each DE10 byte address lands on the Chameleon96, whose
     512 MiB DDR3 controller keeps only 26 bits of the 64-bit-word address
     (DDR_MAP.md, "Addressing contract").  Anything at 0x20000000 and above
     wraps onto the lower 512 MiB, i.e. onto Linux memory or the framework
     buffers.
  3. Validates the proposed ch96 map (inside the free window, aligned, no
     overlaps, no wrap) and prints the replacement constants.

Usage:   python3 -I docs/ch96/verify/ddr_map_check.py [--repo DIR] [--rev REV] [--quiet]
  --rev REV  read the RTL constants from that git revision instead of the
             working tree (the DE10 baseline stays checkable after Step 8
             has moved the constants).
Exit 0 when every check passes.  Pure Python 3, no dependencies.
"""
import argparse
import os
import re
import subprocess
import sys

REV = None                                  # set from --rev

MiB = 1 << 20
KiB = 1 << 10

# ---- Chameleon96 DDR3 layout, from the project doc DDR_MAP.md -------------
LINUX_TOP = 0x10000000                      # 0x00000000-0x0FFFFFFF is Linux
WINDOW = (0x10000000, 0x1B800000)           # free for every non-ao486 RBF (184 MiB)
CTRL_WORD_BITS = 26                         # 512 MiB controller keeps 26 word-address bits
KEEP_OUT = [                                # first match wins
    (0x1B800000, 0x1BC00000, "C64 GCR shadow (idle on other RBFs)"),
    (0x1BC00000, 0x1C000000, "ao486 slack (idle on other RBFs)"),
    (0x1C000000, 0x1D000000, "core FB of MISTER_FB arcade RBFs / sdram_on_ddr"),
    (0x1D000000, 0x1E7B8000, "app/Linux framebuffer (LFB)"),
    (0x1E7B8000, 0x1E800000, "slack"),
    (0x1E800000, 0x20000000, "ascal scaler buffers (always live)"),
]

# ---- DE10-Nano regions (byte address) as the RTL forms them ---------------
# (name, byte base, size, what the RTL says)
DE10 = [
    ("A2065 board RAM + mailbox", 0x1FF00000, 64 * KiB, "a2065_ddr3_mailbox.v DDR3_BASE"),
    ("RTG video memory",          0x27000000, 8 * MiB,  "rtg_blit.v RTG_DDR_WORD_BASE"),
    ("Drive sounds",              0x27800000, 4 * MiB,  "drive_sounds.v DS_BASE"),
    ("Shared folder buffer",      0x27FF4000, 8 * KiB,  "memory_router.v sel_dd -> ddram_ctrl"),
    ("Zorro III RAM, 128 MB",     0x28000000, 128 * MiB, "memory_router.v + ddram_ctrl"),
    ("Zorro II Fast RAM (8 MiB)", 0x30000000, 8 * MiB,  "memory_router.v + ddram_ctrl"),
    ("Zorro III RAM, 256 MB",     0x30000000, 256 * MiB, "memory_router.v + ddram_ctrl (no ch96 slot)"),
]

# ---- proposed ch96 layout (ROADMAP decision D4) ----------------------------
CH96 = [
    ("Zorro III RAM, 128 MB",     0x10000000, 128 * MiB),
    ("Zorro II Fast RAM (8 MiB)", 0x18000000, 8 * MiB),
    ("RTG video memory",          0x19000000, 8 * MiB),
    ("Drive sounds",              0x19800000, 4 * MiB),
    ("Shared folder buffer",      0x19FF4000, 8 * KiB),
    ("A2065 board RAM + mailbox", 0x1A000000, 64 * KiB),
]


def classify(lo, size):
    """Names of every ch96 DDR3 area that [lo, lo+size) overlaps."""
    hi = lo + size
    names = []
    if lo < LINUX_TOP:
        names.append("LINUX memory")
    for klo, khi, name in KEEP_OUT:
        if lo < khi and hi > klo:
            names.append(name)
    if lo < WINDOW[1] and hi > WINDOW[0]:
        names.append("free window")
    if hi > 0x20000000:
        names.append("beyond the 512 MiB DDR3")
    return names


def wrap(byte_addr):
    """Byte address the 512 MiB controller actually sees (26-bit word address)."""
    word = byte_addr >> 3
    return (word & ((1 << CTRL_WORD_BITS) - 1)) << 3


class Result:
    def __init__(self, quiet):
        self.fails = 0
        self.quiet = quiet

    def check(self, ok, msg):
        if not ok:
            self.fails += 1
        if not ok or not self.quiet:
            print(("PASS  " if ok else "FAIL  ") + msg)


def read(repo, rel):
    if REV:
        return subprocess.run(["git", "-C", repo, "show", "%s:%s" % (REV, rel)],
                              check=True, capture_output=True, text=True,
                              encoding="utf-8", errors="replace").stdout
    with open(os.path.join(repo, rel), encoding="utf-8", errors="replace") as f:
        return f.read()


def source_constants(repo, r):
    """Check the hard-coded constants against the DE10 table."""
    s = read(repo, "rtl/A2065/a2065_ddr3_mailbox.v")
    m = re.search(r"localparam\s+DDR3_BASE\s*=\s*29'h([0-9A-Fa-f]+)", s)
    r.check(bool(m) and int(m.group(1), 16) << 3 == 0x1FF00000,
            "a2065_ddr3_mailbox.v DDR3_BASE word 0x%s -> byte 0x%08X (table: 0x1FF00000)"
            % (m.group(1) if m else "?", (int(m.group(1), 16) << 3) if m else 0))

    s = read(repo, "rtl/rtg_blit.v")
    m = re.search(r"RTG_DDR_WORD_BASE\s*=\s*29'h([0-9A-Fa-f]+)", s)
    r.check(bool(m) and int(m.group(1), 16) << 3 == 0x27000000,
            "rtg_blit.v RTG_DDR_WORD_BASE word 0x%s -> byte 0x%08X (table: 0x27000000)"
            % (m.group(1) if m else "?", (int(m.group(1), 16) << 3) if m else 0))

    s = read(repo, "rtl/drive_sounds.v")
    m = re.search(r"DS_BASE\s*=\s*10'h([0-9A-Fa-f]+)", s)
    # ddr_addr <= {DS_BASE, snd[3:0], 15 bits}: DS_BASE sits in word bits [28:19]
    r.check(bool(m) and int(m.group(1), 16) << 22 == 0x27800000,
            "drive_sounds.v DS_BASE 0x%s -> byte 0x%08X (table: 0x27800000)"
            % (m.group(1) if m else "?", (int(m.group(1), 16) << 22) if m else 0))
    r.check("ddr_addr <= {DS_BASE, snd, trig[v] ? 15'd0 : at[16:2]}" in s
            or "{DS_BASE, snd," in s,
            "drive_sounds.v forms ddr_addr as {DS_BASE, snd, 15 bits}")

    s = read(repo, "rtl/ddram_ctrl.v")
    r.check("ram_addr <= {3'b001, ra_next}" in s,
            "ddram_ctrl.v prefixes every DDR3 address with 3'b001 (word bits [28:26] -> byte 0x20000000+)")

    s = read(repo, "sys/sys_top.v")
    r.check(re.search(r"\.RAMBASE\(32'h20000000\)", s) is not None,
            "sys/sys_top.v ascal RAMBASE 32'h20000000 (DE10 value; ch96 framework uses 32'h1E800000)")


def hazard_table(r):
    print("\nDE10 bases as seen by a 512 MiB controller (26-bit word address):")
    print("| Region | DE10 byte base | Controller sees | Lands in |")
    print("|---|---|---|---|")
    wraps = 0
    linux_hits = []
    ascal_hits = []
    for name, base, size, _ in DE10:
        w = wrap(base)
        where = classify(w, size)
        if w != base:
            wraps += 1
        if "LINUX memory" in where:
            linux_hits.append(name)
        if "ascal scaler buffers (always live)" in where:
            ascal_hits.append(name)
        print("| %s | 0x%08X | 0x%08X | %s |" % (name, base, w, "; ".join(where)))
    r.check(wraps >= 5,
            "at least five DE10 regions wrap on a 512 MiB controller (%d do): relocation is mandatory" % wraps)
    r.check(len(linux_hits) >= 4,
            "DE10 regions that would land in LINUX memory if left unchanged: %s" % ", ".join(linux_hits))
    r.check(len(ascal_hits) >= 1,
            "DE10 regions that would land on the always-live scaler buffers: %s" % ", ".join(ascal_hits))


def validate_ch96(r):
    print("\nProposed ch96 map:")
    print("| Region | Byte range | Size | Word base (29-bit) | New RTL constant |")
    print("|---|---|---|---|---|")
    consts = {
        "RTG video memory": "rtg_blit.v RTG_DDR_WORD_BASE = 29'h%08X",
        "A2065 board RAM + mailbox": "a2065_ddr3_mailbox.v DDR3_BASE = 29'h%08X",
    }
    spans = []
    for name, base, size in CH96:
        end = base + size
        word = base >> 3
        extra = ""
        if name in consts:
            extra = consts[name] % word
        elif name == "Drive sounds":
            extra = "drive_sounds.v DS_BASE = 10'h%03X" % (base >> 22)
        print("| %s | 0x%08X-0x%08X | %s | 0x%08X | %s |"
              % (name, base, end - 1, ("%d MiB" % (size // MiB)) if size >= MiB else ("%d KiB" % (size // KiB)),
                 word, extra))
        r.check(WINDOW[0] <= base and end <= WINDOW[1],
                "%s inside the free window 0x%08X-0x%08X" % (name, WINDOW[0], WINDOW[1] - 1))
        r.check(base % size == 0, "%s is aligned to its size" % name)
        r.check(((end - 1) >> 3) < (1 << CTRL_WORD_BITS),
                "%s needs no word-address bit above %d (no wrap)" % (name, CTRL_WORD_BITS - 1))
        hits = [kname for lo, hi, kname in KEEP_OUT if not (end <= lo or base >= hi)]
        r.check(not hits, "%s touches no keep-out area%s" % (name, (": " + "; ".join(hits)) if hits else ""))
        spans.append((base, end, name))
    spans.sort()
    for (b1, e1, n1), (b2, e2, n2) in zip(spans, spans[1:]):
        r.check(e1 <= b2, "%s and %s do not overlap" % (n1, n2))
    ds = [b for n, b, _ in CH96 if n == "Drive sounds"][0]
    r.check(ds % (4 * MiB) == 0 and (ds >> 22) < 1024,
            "drive sounds base is 4 MiB aligned and fits the 10-bit DS_BASE field")
    used = sum(s for _, _, s in CH96)
    print("\nTotal mapped: %.2f MiB of the %d MiB window" % (used / MiB, (WINDOW[1] - WINDOW[0]) // MiB))


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    here = os.path.dirname(os.path.abspath(__file__))
    ap.add_argument("--repo", default=os.path.normpath(os.path.join(here, "..", "..", "..")),
                    help="Minimig repo root (default: three levels above this script)")
    ap.add_argument("--rev", default=None, help="git revision to read the RTL from (default: working tree)")
    ap.add_argument("--quiet", action="store_true", help="print only failures and the tables")
    args = ap.parse_args()
    global REV
    REV = args.rev
    r = Result(args.quiet)
    source_constants(args.repo, r)
    hazard_table(r)
    validate_ch96(r)
    print("\n%s: %d failed check(s)" % ("FAIL" if r.fails else "OK", r.fails))
    return 1 if r.fails else 0


if __name__ == "__main__":
    sys.exit(main())
