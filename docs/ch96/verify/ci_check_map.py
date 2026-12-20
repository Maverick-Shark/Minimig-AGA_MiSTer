#!/usr/bin/env python3
"""Step 1 / V2 [QRT] assertions on a Quartus Analysis & Synthesis report.

Used by .github/workflows/ch96-build.yaml after `quartus_sh --flow compile Minimig_ch96`:

    python3 -I docs/ch96/verify/ci_check_map.py output_files/Minimig_ch96.map.rpt \
            --rbf output_files/Minimig_ch96.rbf

Checks (all strict):
  M1 the top-level entity is sys_top;
  M2 the hierarchy root is sys_top;
  M3 emu:emu is a direct child of the root (so the 52 `emu|` paths of Minimig.sdc resolve, decision D1);
  M4 the RBF exists and is not empty (only with --rbf).

`--selftest` runs the parser on synthetic report fragments written from memory of the Quartus 17 layout
(only the table shape matters: a `|name` first column indented by a fixed unit per level). The real
format is confirmed by the first CI run; if the parser cannot find the table it says so and fails, it
never passes silently.
"""
import os
import re
import sys

TABLE_TITLE = 'Analysis & Synthesis Resource Utilization by Entity'


def parse(text):
    """Return (top_entity or None, [(indent, name)]) from a map report text."""
    top = None
    m = re.search(r'^;\s*Top-level Entity Name\s*;\s*(\S+)\s*;', text, re.M)
    if m:
        top = m.group(1)
    rows = []
    start = text.find(TABLE_TITLE)
    if start >= 0:
        for line in text[start:].split('\n')[1:]:
            if line.startswith('+') and rows and not line.startswith('+-'):
                break
            r = re.match(r'^;( *)\|\s*([^;]*?)\s*;', line)
            if r:
                name = r.group(2).strip().rstrip('|').strip()
                rows.append((len(r.group(1)), name))
            elif rows and line.strip() == '':
                break
    return top, rows


def evaluate(top, rows):
    out = []
    out.append(('M1 top-level entity is sys_top', top == 'sys_top', 'found %r' % top))
    if not rows:
        out.append(('M2 hierarchy table found', False, 'table "%s" not found or empty' % TABLE_TITLE))
        return out
    root_indent, root = rows[0]
    out.append(('M2 hierarchy root is sys_top', root == 'sys_top', 'root is %r' % root))
    diffs = sorted({b[0] - a[0] for a in rows for b in rows if b[0] > a[0]})
    unit = diffs[0] if diffs else None
    emu = [r for r in rows if r[1] == 'emu:emu' or r[1].startswith('emu:')]
    ok = bool(emu) and unit is not None and emu[0][0] - root_indent == unit
    detail = 'emu rows=%s root_indent=%s unit=%s' % (emu[:2], root_indent, unit)
    out.append(('M3 emu:emu is a direct child of sys_top', ok, detail))
    return out


def selftest():
    def rpt(top, body):
        return ('; Top-level Entity Name       ; %s   ;\n' % top +
                '+---+\n; ' + TABLE_TITLE + ' ;\n+---+\n; Compilation Hierarchy Node ; ALUTs ;\n+---+\n' +
                body + '+---+\n\n')
    good_a = rpt('sys_top', '; |sys_top ; 10 ;\n;    |emu:emu| ; 5 ;\n;       |hps_io:hps_io| ; 1 ;\n;    |ascal:ascal| ; 3 ;\n')
    good_b = rpt('sys_top', '; |sys_top                         ; 10 (2) ;\n;    |emu:emu                   ; 5 (1) ;\n;       |hps_io:hps_io     ; 1 ;\n')
    nested = rpt('sys_top', '; |sys_top ; 10 ;\n;    |wrap:w ; 5 ;\n;       |emu:emu ; 5 ;\n')
    noemu = rpt('sys_top', '; |sys_top ; 10 ;\n;    |ascal:ascal ; 3 ;\n')
    wrongtop = rpt('ch96_top', '; |ch96_top ; 10 ;\n;    |sys_top:s ; 5 ;\n;       |emu:emu ; 5 ;\n')
    notable = '; Top-level Entity Name ; sys_top ;\n'
    cases = [('good (trailing bar)', good_a, True), ('good (no bar, wide)', good_b, True),
             ('emu nested', nested, False), ('no emu', noemu, False), ('wrong top', wrongtop, False),
             ('no table', notable, False)]
    bad = 0
    for name, text, expect in cases:
        res = evaluate(*parse(text))
        got = all(r[1] for r in res)
        status = 'ok ' if got == expect else 'BAD'
        if got != expect:
            bad += 1
        print('%s selftest %-22s expect=%s got=%s' % (status, name, expect, got))
    return bad


def main(argv):
    if '--selftest' in argv:
        return 1 if selftest() else 0
    rpt = [a for a in argv if not a.startswith('--') and not a.endswith(('.rbf',))]
    rbf = None
    if '--rbf' in argv:
        rbf = argv[argv.index('--rbf') + 1]
        rpt = [a for a in rpt if a != rbf]
    if not rpt:
        print('usage: ci_check_map.py <map.rpt> [--rbf file.rbf] | --selftest')
        return 2
    text = open(rpt[0], encoding='utf-8', errors='replace').read()
    top, rows = parse(text)
    results = evaluate(top, rows)
    if rbf is not None:
        size = os.path.getsize(rbf) if os.path.exists(rbf) else 0
        results.append(('M4 RBF exists and is not empty', size > 0, '%s: %d bytes' % (rbf, size)))
    print('hierarchy rows parsed: %d (first 6: %s)' % (len(rows), rows[:6]))
    fails = 0
    for name, ok, detail in results:
        print(('PASS ' if ok else 'FAIL ') + name + ('' if ok else ' -- ' + detail))
        fails += (not ok)
    return 1 if fails else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
