#!/usr/bin/env python3
"""PSRAM-vs-Amiga timing budget and PLL plan for the Minimig ch96 port
(ROADMAP Step 3 and Appendix B).

It recomputes, from first principles, the numbers behind roadmap decision D3:
how long one APS6404L access takes (single chip or the two chips in lockstep)
against the deadlines of the Amiga chip bus, for a few SCLK choices, and which
PLL settings give those SCLK values.

Model (APS6404L, QPI mode, SDR)
  read  (EBh) = command 2 + address 6 + wait 6 + data clocks
  write (02h) = command 2 + address 6 + data clocks
  data clocks = 2 per byte per chip (4 bits per clock).  Two chips in
  lockstep (high byte / low byte) halve the data clocks of a 16-bit word.
  `extra` = controller overhead in clocks on top of the bare frame:
     ideal 0   - a controller that adds nothing (lower bound)
     lean  4   - template:psram.sv LEAN=2 with the CPC FAST_PATH bridge: byte
                 read measured as 20 clocks (psram README), bare frame 16
     v3   10   - template:psram.sv defaults: byte read 26 clocks (same README)

Deadlines (ns from the start of a bus slot, PAL) are taken from the project
doc claude/minimig-de10-vs-chameleon96.md section 6.  They come from reading
sdram_ctrl.v and the chipset timing, not from a simulation: Step 3 re-derives
them before the gate decision.  NTSC deadlines are scaled with the slot length.

Usage:  python3 -I docs/ch96/verify/psram_budget.py [--ntsc] [--check]
Exit 0 when --check passes.  Pure Python 3, no dependencies.
"""
import argparse
import math
import sys

F_SYS = {"PAL": 28.375160, "NTSC": 28.636364}          # MHz, Minimig pll_0002.v / NTSC cfg
SLOT_CLK_SYS = 4                                       # one 7.09 MHz bus slot = 4 x clk_sys
DEADLINE_PAL_NS = [                                    # name, ns, op, words
    ("CPU 16-bit read",                106.0, "read", 1),
    ("Chipset 16-bit read",            141.0, "read", 1),
    ("AGA 64-bit fetch (last word)",   211.0, "read", 4),
]
OVERHEAD = [("ideal", 0), ("lean", 4), ("v3", 10)]
RATIOS = [5, 6, 7]                                     # SCLK = ratio x clk_sys
EXTRA_SCLK_MHZ = [("CPC proven", 128.0)]
VCO_RANGE = (600.0, 1434.0)                            # MHz, assumed for the -I7 grade; verify in Step 2


def frame_clocks(op, lockstep, words, extra):
    bytes_per_chip = words if lockstep else 2 * words
    data = 2 * bytes_per_chip
    base = 2 + 6 + 6 + data if op == "read" else 2 + 6 + data
    return base + extra


def ns(clocks, mhz):
    return clocks * 1000.0 / mhz


def deadline(name_ns, std):
    # scale the PAL deadline to the slot length of the chosen standard
    return name_ns * F_SYS["PAL"] / F_SYS[std]


def table(std):
    f0 = F_SYS[std]
    print("Standard: %s, clk_sys %.6f MHz, bus slot %.2f ns" % (std, f0, SLOT_CLK_SYS * 1000.0 / f0))
    sclks = [("%dx clk_sys" % r, r * f0) for r in RATIOS] + EXTRA_SCLK_MHZ
    for dname, dns_pal, op, words in DEADLINE_PAL_NS:
        d = deadline(dns_pal, std)
        print("\n### %s - data needed at %.1f ns" % (dname, d))
        head = "| controller | chips | clocks | " + " | ".join("%s (%.1f MHz)" % s for s in sclks) + " |"
        print(head)
        print("|" + "---|" * (3 + len(sclks)))
        for oname, extra in OVERHEAD:
            for lockstep in (True, False):
                c = frame_clocks(op, lockstep, words, extra)
                cells = []
                for _, f in sclks:
                    t = ns(c, f)
                    cells.append("%.0f ns (%+.0f)" % (t, d - t))
                print("| %s | %s | %d | %s |" % (oname, "lockstep" if lockstep else "single", c, " | ".join(cells)))
        print("\nMinimum SCLK to meet %.0f ns:" % d)
        for oname, extra in OVERHEAD:
            for lockstep in (True, False):
                c = frame_clocks(op, lockstep, words, extra)
                print("  %-5s %-8s %2d clocks -> %.1f MHz" % (oname, "lockstep" if lockstep else "single", c, c * 1000.0 / d))
    print("\nWrites (16-bit word): " + ", ".join(
        "%s %d clocks" % ("lockstep" if ls else "single", frame_clocks("write", ls, 1, 0)) for ls in (True, False))
        + " (bare frame)")


def pll_plans(std):
    """VCO / counter choices that give clk_sys, clk_114 = 4 x clk_sys and clk_ram = R x clk_sys
    from a single PLL with integer output counters."""
    f0 = F_SYS[std]
    print("\nSingle-PLL plans (%s): counters C_sys, C_114 (=C_sys/4), C_ram (=C_sys/R); VCO in %.0f-%.0f MHz"
          % (std, VCO_RANGE[0], VCO_RANGE[1]))
    print("| R | VCO MHz | C_sys | C_114 | C_ram | clk_ram MHz | DPS step ps | steps per clk_ram period |")
    print("|---|---|---|---|---|---|---|---|")
    rows = []
    for r in RATIOS:
        k = 4 * r // math.gcd(4, r)                     # C_sys must be a multiple of 4 and of R
        j = 1
        while True:
            c_sys = k * j
            vco = c_sys * f0
            if vco > VCO_RANGE[1]:
                break
            if vco >= VCO_RANGE[0]:
                c_ram = c_sys // r
                step_ps = 1e6 / (8.0 * vco)             # 1/8 of the VCO period (AN 661)
                period_ps = 1e6 / (r * f0)
                rows.append((r, vco, c_sys, c_sys // 4, c_ram, r * f0, step_ps, period_ps / step_ps))
            j += 1
    for r, vco, cs, c1, cr, fr, sp, spp in rows:
        print("| %d | %.2f | %d | %d | %d | %.2f | %.0f | %.0f |" % (r, vco, cs, c1, cr, fr, sp, spp))
    return rows


def check():
    fails = 0

    def expect(ok, msg):
        nonlocal fails
        fails += 0 if ok else 1
        print(("PASS  " if ok else "FAIL  ") + msg)

    f5 = 5 * F_SYS["PAL"]
    slot = SLOT_CLK_SYS * 1000.0 / F_SYS["PAL"]
    expect(abs(slot - 141.0) < 0.1, "bus slot %.2f ns (project doc: 141 ns)" % slot)
    expect(abs(f5 - 141.9) < 0.1, "5x clk_sys PAL = %.2f MHz (project doc: 141.9 MHz)" % f5)
    f5n = 5 * F_SYS["NTSC"]
    expect(abs(f5n - 143.2) < 0.1, "5x clk_sys NTSC = %.2f MHz (project doc: 143.2 MHz)" % f5n)
    for lockstep, op, words, want, label in [
        (True,  "read",  1, 113.0, "2 chips lockstep, 16-bit read"),
        (False, "read",  1, 127.0, "1 chip, 16-bit read"),
        (True,  "read",  4, 155.0, "2 chips lockstep, 64-bit read"),
        (False, "read",  4, 211.0, "1 chip, 64-bit read"),
        (False, "write", 1,  85.0, "1 chip, 16-bit write"),
    ]:
        t = ns(frame_clocks(op, lockstep, words, 0), f5)
        expect(abs(t - want) < 1.0, "%s at 5x: %.1f ns (project doc: %.0f ns)" % (label, t, want))
    # verdicts the roadmap relies on
    cpu = DEADLINE_PAL_NS[0][1]
    chip = DEADLINE_PAL_NS[1][1]
    aga = DEADLINE_PAL_NS[2][1]
    t = ns(frame_clocks("read", True, 1, 0), f5)
    expect(t > cpu and t < chip, "lockstep, bare frame, 5x: misses the CPU deadline (%.0f>%.0f) but meets the chipset one (%.0f<%.0f)" % (t, cpu, t, chip))
    t = ns(frame_clocks("read", True, 1, 4), f5)
    expect(abs(t - chip) < 1.5, "lockstep, lean controller (+4), 5x: %.1f ns vs %.0f ns deadline = no margin" % (t, chip))
    f6 = 6 * F_SYS["PAL"]
    t = ns(frame_clocks("read", True, 1, 4), f6)
    expect(chip - t > 20.0, "lockstep, lean controller (+4), 6x (%.1f MHz): %.1f ns, margin %.0f ns on the chipset deadline" % (f6, t, chip - t))
    t = ns(frame_clocks("read", True, 1, 4), f6)
    expect(t > cpu, "lockstep, lean controller (+4), 6x: still misses the CPU deadline (%.0f > %.0f ns)" % (t, cpu))
    t = ns(frame_clocks("read", True, 4, 4), f6)
    expect(aga - t > 40.0, "lockstep, lean controller (+4), 6x: AGA 64-bit fetch %.0f ns, margin %.0f ns" % (t, aga - t))
    fmin = frame_clocks("read", True, 1, 4) * 1000.0 / cpu
    expect(fmin > 180.0, "CPU 16-bit read from PSRAM needs >= %.0f MHz with a lean lockstep controller (above the 176-192 MHz demonstrated by PSRAMTest edge)" % fmin)
    rows = pll_plans("PAL")
    expect(any(r[0] == 5 and abs(r[1] - 1135.01) < 0.05 for r in rows), "5x PAL has a single-PLL plan at VCO 1135.01 MHz (C_sys 40, C_114 10, C_ram 8)")
    expect(any(r[0] == 6 and abs(r[1] - 1021.5) < 0.1 for r in rows), "6x PAL has a single-PLL plan at VCO 1021.5 MHz (C_sys 36, C_114 9, C_ram 6)")
    print("\n%s: %d failed check(s)" % ("FAIL" if fails else "OK", fails))
    return 1 if fails else 0


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--ntsc", action="store_true", help="use the NTSC clocks")
    ap.add_argument("--check", action="store_true", help="assert the numbers quoted in the roadmap")
    args = ap.parse_args()
    if args.check:
        return check()
    std = "NTSC" if args.ntsc else "PAL"
    table(std)
    pll_plans(std)
    return 0


if __name__ == "__main__":
    sys.exit(main())
