#!/usr/bin/env python3
"""Step 1 / V2 [QRT] assertions on a Quartus Analysis & Synthesis report.

Used by .github/workflows/ch96-build.yaml after `quartus_sh --flow compile Minimig_ch96`:

    python3 -I docs/ch96/verify/ci_check_map.py output_files/Minimig_ch96.map.rpt \
            --rbf output_files/Minimig_ch96.rbf

Checks (all strict):
  M1 the top-level entity is sys_top;
  M2 the hierarchy root is sys_top and it is the only root;
  M3 emu:emu is a direct child of that root (so the 52 `emu|` paths of Minimig.sdc resolve, decision D1);
  M4 the RBF exists and is not empty (only with --rbf).

`--selftest` runs the parser on synthetic report fragments written from memory of the Quartus 17 layout
(only the table shape matters: a `|name` first column, nested either by a fixed indent per level or by a
full path `|sys_top|emu:emu|`). The table is located by its heading (a row between two borders), so the
Table of Contents entry with the same title is skipped. The real format is confirmed by the first CI run;
if the parser cannot find the table it says so and fails, it never passes silently.
"""
import os
import re
import sys

TABLE_TITLE = 'Analysis & Synthesis Resource Utilization by Entity'
ROW = re.compile(r'^;( *)\|\s*([^;]*?)\s*;')


def find_table(lines):
    """Index of the first line after the table heading, or None.

    The heading is a `; title ;` row between two borders; a Table of Contents entry is a row between rows
    and is skipped."""
    for i, line in enumerate(lines):
        if line.startswith(';') and TABLE_TITLE in line:
            before = lines[i - 1] if i > 0 else ''
            after = lines[i + 1] if i + 1 < len(lines) else ''
            if before.startswith('+-') and after.startswith('+-'):
                return i + 2
    return None


def parse(text):
    """Return (top_entity or None, [(depth, name)]) from a map report text.

    depth is the indent of the first column plus 3 per extra path component, so both the indented layout
    (`;    |emu:emu`) and the full-path layout (`; |sys_top|emu:emu|`) give a comparable nesting."""
    text = text.replace('\r', '')
    top = None
    m = re.search(r'^;\s*Top-level Entity Name\s*;\s*(\S+)\s*;', text, re.M)
    if m:
        top = m.group(1)
    rows = []
    lines = text.split('\n')
    first = find_table(lines)
    if first is not None:
        for line in lines[first:]:
            if line.startswith('+-') and rows:
                break
            r = ROW.match(line)
            if r:
                parts = [p.strip() for p in r.group(2).split('|') if p.strip()]
                if parts:
                    rows.append((len(r.group(1)) + 3 * (len(parts) - 1), parts[-1]))
            elif rows and line.strip() == '':
                break
    return top, rows


def parent_index(rows, i):
    """Index of the nearest earlier row with a smaller depth, or None."""
    for j in range(i - 1, -1, -1):
        if rows[j][0] < rows[i][0]:
            return j
    return None


def evaluate(top, rows):
    out = [('M1 top-level entity is sys_top', top == 'sys_top', 'found %r' % top)]
    if not rows:
        out.append(('M2 hierarchy table found', False, 'table "%s" not found or empty' % TABLE_TITLE))
        return out
    root_depth, root = rows[0]
    single = all(r[0] > root_depth for r in rows[1:])
    out.append(('M2 hierarchy root is sys_top and the only root', root == 'sys_top' and single,
                'root is %r, single root=%s' % (root, single)))
    emu = [i for i, r in enumerate(rows) if r[1].startswith('emu:')]
    parent = parent_index(rows, emu[0]) if emu else None
    out.append(('M3 emu:emu is a direct child of sys_top', bool(emu) and parent == 0,
                'emu rows=%s parent=%s' % ([rows[i] for i in emu[:2]],
                                           rows[parent] if parent is not None else None)))
    return out


def selftest():
    def rpt(top, body, toc=False, decoy=False):
        head = '; Top-level Entity Name       ; %s   ;\n' % top
        pre = ''
        if toc:
            pre = ('+---+\n; Table of Contents ;\n+---+\n;  Flow Summary ; 2 ;\n;  ' + TABLE_TITLE +
                   ' ; 15 ;\n;  Other ; 16 ;\n+---+\n\n')
        if decoy:
            pre += '+---+\n; Some Other Table ;\n+---+\n; Node ; X ;\n+---+\n; |decoy ; 1 ;\n+---+\n\n'
        return (head + pre +
                '+---+\n; ' + TABLE_TITLE + ' ;\n+---+\n; Compilation Hierarchy Node ; ALUTs ;\n+---+\n' +
                body + '+---+\n\n')

    good_a = rpt('sys_top', '; |sys_top ; 10 ;\n;    |emu:emu| ; 5 ;\n;       |hps_io:hps_io| ; 1 ;\n'
                            ';    |ascal:ascal| ; 3 ;\n')
    good_b = rpt('sys_top', '; |sys_top                         ; 10 (2) ;\n;    |emu:emu                   ; 5 (1) ;\n'
                            ';       |hps_io:hps_io     ; 1 ;\n')
    two_space = rpt('sys_top', '; |sys_top ; 10 ;\n;  |emu:emu ; 5 ;\n;    |hps_io:hps_io ; 1 ;\n')
    path_style = rpt('sys_top', '; |sys_top| ; 10 ;\n; |sys_top|emu:emu| ; 5 ;\n'
                                '; |sys_top|emu:emu|hps_io:hps_io| ; 1 ;\n; |sys_top|ascal:ascal| ; 3 ;\n')
    nested = rpt('sys_top', '; |sys_top ; 10 ;\n;    |wrap:w ; 5 ;\n;       |emu:emu ; 5 ;\n')
    noemu = rpt('sys_top', '; |sys_top ; 10 ;\n;    |ascal:ascal ; 3 ;\n')
    wrongtop = rpt('ch96_top', '; |ch96_top ; 10 ;\n;    |sys_top:s ; 5 ;\n;       |emu:emu ; 5 ;\n')
    second_root = rpt('sys_top', '; |sys_top ; 10 ;\n; |other ; 5 ;\n;    |emu:emu ; 5 ;\n')
    path_nested = rpt('sys_top', '; |sys_top| ; 10 ;\n; |sys_top|wrap:w| ; 5 ;\n; |sys_top|wrap:w|emu:emu| ; 5 ;\n')
    notable = '; Top-level Entity Name ; sys_top ;\n'
    cases = [('good (trailing bar)', good_a, True), ('good (no bar, wide)', good_b, True),
             ('good (2-space unit)', two_space, True), ('good (full path)', path_style, True),
             ('good (CRLF)', good_a.replace('\n', '\r\n'), True),
             ('good (TOC + decoy)', rpt('sys_top', '; |sys_top ; 10 ;\n;    |emu:emu ; 5 ;\n', True, True), True),
             ('emu nested', nested, False), ('emu nested (path)', path_nested, False),
             ('no emu', noemu, False), ('wrong top', wrongtop, False),
             ('second root', second_root, False), ('no table', notable, False),
             ('TOC only', rpt('sys_top', '').replace('+---+\n; ' + TABLE_TITLE + ' ;\n+---+\n',
                                                     '+---+\n; ' + TABLE_TITLE + ' ;\n;  x ;\n'), False)]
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
