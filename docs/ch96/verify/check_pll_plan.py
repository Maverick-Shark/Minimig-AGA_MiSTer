#!/usr/bin/env python3
"""Step 2 check 1 [SBX]: the numbers in rtl/ch96_pll_plan.vh.

For every ratio it recomputes the clocks from the counter and fraction values,
compares them with the DE10 PLL (same clk_sys / clk_114 for PAL and NTSC),
checks the counter settings and the PLL limits, and compares the VCO and the
output counters with the table of psram_budget.py (roadmap Appendix B.2).
"""
import os, re, subprocess, sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..', '..'))
FREF = 50.0e6
results = []


def check(name, ok, detail=''):
    results.append(ok)
    print('%s %s%s' % ('PASS' if ok else 'FAIL', name, (' -- ' + detail) if detail and not ok else ''))


def rd(p):
    return open(os.path.join(ROOT, p)).read()


def plans(text):
    """{ratio: {macro: value}} for the three branches of the plan header."""
    out, cur = {}, None
    for line in text.splitlines():
        l = line.strip()
        if l.startswith(('`ifdef CH96_SCLK_7X', '`elsif CH96_SCLK_6X', '`else')):
            cur = {}
        elif l.startswith('`endif'):
            break
        m = re.match(r'`define\s+(CH96_\w+)\s+(\S.*?)\s*(//.*)?$', l)
        if m and cur is not None:
            v = m.group(2).strip('"')
            v = re.sub(r"^32'd", '', v)
            cur[m.group(1)[5:]] = v
            if m.group(1) == 'CH96_R':
                out[int(v)] = cur
    return out


# DE10 reference: M = 9, /16 and /4, K for PAL and NTSC (rtl/pll, Minimig.sv)
k_de10 = [int(x) for x in re.search(r"cfg_data <= ntsc_r \? (\d+) : (\d+);", rd('Minimig.sv')).groups()]
de10 = {'pal': FREF * (9 + k_de10[1] / 2**32) / 16, 'ntsc': FREF * (9 + k_de10[0] / 2**32) / 16}
ideal = {'pal': 28.375160e6, 'ntsc': 315e6 / 11}
check('0 DE10 clk_sys is within 1 ppm of the Amiga values (28.375160 / 315/11 MHz)',
      all(abs(de10[s] / ideal[s] - 1) < 1e-6 for s in de10), str(de10))

p = plans(rd('rtl/ch96_pll_plan.vh'))
check('1 the header defines plans for R = 5, 6, 7', sorted(p) == [5, 6, 7], str(sorted(p)))

budget = subprocess.run([sys.executable, os.path.join(ROOT, 'docs/ch96/verify/psram_budget.py')],
                        capture_output=True, text=True).stdout
table = set()
for row in re.findall(r'^\|\s*(\d)\s*\|\s*([\d.]+)\s*\|\s*(\d+)\s*\|\s*(\d+)\s*\|\s*(\d+)\s*\|', budget, re.M):
    table.add((int(row[0]), float(row[1]), int(row[2]), int(row[3]), int(row[4])))

for r, d in sorted(p.items()):
    g = lambda n: int(d[n])
    m = {'pal': g('M_PAL'), 'ntsc': g('M_NTSC')}
    k = {'pal': g('K_PAL'), 'ntsc': g('K_NTSC')}
    vco = {s: FREF * (m[s] + k[s] / 2**32) for s in m}
    csys, c114, cram = g('CSYS'), g('C114'), g('CRAM')
    tag = 'R=%d ' % r
    for s in ('pal', 'ntsc'):
        fs = vco[s] / csys
        check(tag + '%s clk_sys within 1 ppm of the Amiga value and of the DE10 PLL' % s,
              abs(fs / ideal[s] - 1) < 1e-6 and abs(fs / de10[s] - 1) < 1e-6,
              '%.3f Hz vs %.3f Hz' % (fs, de10[s]))
        check(tag + '%s VCO in 600..1600 MHz (Cyclone V -I7)' % s, 600e6 <= vco[s] <= 1600e6,
              '%.3f MHz' % (vco[s] / 1e6))
    check(tag + 'clk_114 = 4 x clk_sys and clk_ram = R x clk_sys', csys == 4 * c114 and csys == r * cram)
    check(tag + 'frequency strings match the values',
          abs(float(d['VCO_STR'].split()[0]) * 1e6 - vco['pal']) < 2 and
          abs(float(d['FRAM_STR'].split()[0]) * 1e6 - vco['pal'] / cram) < 2,
          '%s / %s' % (d['VCO_STR'], d['FRAM_STR']))
    check(tag + 'K string equals K', d['K_PAL_STR'] == d['K_PAL'])
    check(tag + 'M counter high/low/odd',
          (g('M_PAL_HI'), g('M_PAL_LO'), d['M_PAL_ODD']) ==
          ((m['pal'] + 1) // 2, m['pal'] // 2, 'true' if m['pal'] % 2 else 'false'))
    check(tag + 'C counter high/low/odd and halves',
          (g('C114_HI'), g('C114_LO'), d['C114_ODD']) ==
          ((c114 + 1) // 2, c114 // 2, 'true' if c114 % 2 else 'false')
          and 2 * g('CSYS_HALF') == csys and 2 * g('CRAM_HALF') == cram)
    taps, prst, ph = g('CAP_TAPS'), g('CAP_PRST'), g('CAP_PHMUX')
    ps = taps / 8 / vco['pal'] * 1e12
    frac = ps / (cram / vco['pal'] * 1e12)
    check(tag + 'clk_cap delay: preset/phase mux/string agree, 0.1..0.2 of the period',
          taps == (prst - 1) * 8 + ph and 1 <= prst <= cram and 0 <= ph <= 7 and
          d['CAP_STR'] == '%d ps' % int(ps + 0.5) and 0.1 < frac < 0.2,
          '%d taps = %.1f ps, %.3f T' % (taps, ps, frac))
    check(tag + 'phase steps per clk_ram period fit the 64-bit sweep row', 8 * cram <= 64)
    check(tag + 'same VCO and output counters as psram_budget.py (Appendix B.2)',
          any(t[0] == r and abs(t[1] - vco['pal'] / 1e6) < 0.01 and t[2:] == (csys, c114, cram)
              for t in table), str((r, vco['pal'] / 1e6, csys, c114, cram)))

v = rd('rtl/pll_ch96/pll_ch96_0002.v')
used = ['M_PAL_HI', 'M_PAL_LO', 'M_PAL_ODD', 'K_PAL_STR', 'VCO_STR', 'FRAM_STR', 'C114_HI', 'C114_LO',
        'C114_ODD', 'CSYS_HALF', 'CRAM_HALF', 'CAP_PRST', 'CAP_PHMUX', 'CAP_STR']
miss = [n for n in used if '`CH96_' + n not in v]
check('2 pll_ch96_0002.v takes its settings from the plan header', not miss, ' '.join(miss))
check('2b N counter bypassed and pll_vco_div 1, so f = 50 MHz x (M + K/2^32) / C',
      '.n_cnt_bypass_en("true")' in v and '.pll_vco_div(1)' in v and '.m_cnt_bypass_en("false")' in v)
check('3 the PLL is reconfigurable (needed for PAL/NTSC and phase steps)',
      '.pll_subtype("Reconfigurable")' in v)

print('\n%d checks, %d passed, %d failed' % (len(results), sum(results), len(results) - sum(results)))
sys.exit(0 if all(results) else 1)
