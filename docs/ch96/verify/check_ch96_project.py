#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""V1 [SBX] static checks of the Chameleon96 build (teiram's design under sys_top).

Usage: python3 -I docs/ch96/verify/check_ch96_project.py
Needs the full git history (CI: fetch-depth 0) and the template submodule.
Exit 0 when nothing failed.  Pure Python 3 and git.
"""
import collections
import os
import re
import subprocess
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', '..'))
UPSTREAM = '7251946'      # MiSTer-devel commit this branch is based on
HIS_BASE = '7a138eb'      # MiSTer-devel commit teiram's port starts from
HIS_TIP = '745310f'       # teiram/Minimig-AGA_MiSTer_ch96
MERGED = '8123646'        # this branch with his port merged, before later changes to Minimig.sv
TEMPLATE_PIN = 'ea9aebce630a3c7821c459d023d6537d10c41658'
TEMPLATE_URL = 'https://github.com/teiram/Template_MiSTer_ch96.git'
MACROS = {'MISTER_CHAMELEON96', 'MISTER_FB', 'MISTER_FB_PALETTE', 'MISTER_DISABLE_ALSA'}

failed = 0
passed = 0


def check(cond, msg):
    global failed, passed
    if cond:
        passed += 1
    else:
        failed += 1
        print('FAIL ' + msg)


def read(rel):
    with open(os.path.join(ROOT, rel), encoding='utf-8', errors='replace') as f:
        return f.read()


def git(*args):
    return subprocess.run(['git', '-C', ROOT] + list(args), capture_output=True, text=True,
                          errors='replace', check=True).stdout


# ---------------------------------------------------------------- project files
def resolve(expr, cur):
    """File name of one assignment value (the Tcl forms this project uses)."""
    expr = expr.strip()
    expr = re.sub(r'\[regexp -inline \{\[0-9\]\+\} \$quartus\(version\)\]', '17', expr)
    expr = expr.replace('$ch96_sys_dir', 'sys').replace('$ch96_dir', os.path.dirname(cur))
    expr = expr.replace('$::quartus(qip_path)', os.path.dirname(cur) or '.')
    expr = expr.replace('$::psram_place_dir', os.path.dirname(cur))
    expr = expr.strip('"').replace('quartus_sh:', '')
    m = re.match(r'\[join \[list (.*)\] \{\}\]$', expr)
    if m:
        return os.path.normpath(''.join(m.group(1).split()))
    m = re.match(r'\[file join (.*?)\s*\]$', expr)
    if m:
        return os.path.normpath(os.path.join(*m.group(1).split()))
    return os.path.normpath(expr)


def walk(rel, seen, sources):
    """Follow set_global_assignment *_FILE and source lines, collecting files."""
    if rel in seen:
        return
    seen.add(rel)
    for line in re.sub(r'\\\n\s*', ' ', read(rel)).split('\n'):
        line = line.strip()
        m = re.match(r'set_global_assignment\s+-name\s+(\w+_FILE)\s+(.*?)(\s+-\w+\s+\S+)*$', line)
        if m and m.group(1) not in ('GENERATE_RBF_FILE',):
            path = resolve(m.group(2), rel)
        else:
            m = re.match(r'source\s+(\S+)$', line)
            if not m:
                continue
            path = resolve(m.group(1), rel)
        if not os.path.isfile(os.path.join(ROOT, path)):
            alt = os.path.normpath(os.path.join(os.path.dirname(rel), path))
            if os.path.isfile(os.path.join(ROOT, alt)):
                path = alt
            else:
                check(False, '%s: referenced file %s does not exist' % (rel, path))
                continue
        sources.append(path)
        if path.endswith(('.qip', '.tcl')) and 'PRE_FLOW' not in line:
            walk(path, seen, sources)


# ---------------------------------------------------------------- Verilog preprocessing
def preprocess(text, macros):
    text = re.sub(r'/\*.*?\*/', ' ', text, flags=re.S)
    text = re.sub(r'//[^\n]*', '', text)
    out, stack, macros = [], [], set(macros)
    for line in text.split('\n'):
        d = re.match(r'\s*`(ifdef|ifndef|elsif|else|endif|define)\b\s*(\w*)', line)
        live = all(s[0] for s in stack)
        if not d:
            if live:
                out.append(line)
            continue
        kind, name = d.group(1), d.group(2)
        if kind in ('ifdef', 'ifndef'):
            cond = (name in macros) == (kind == 'ifdef')
            stack.append([cond, cond])                    # [this branch live, any branch taken]
        elif kind == 'elsif' and stack:
            cond = not stack[-1][1] and name in macros
            stack[-1] = [cond, stack[-1][1] or cond]
        elif kind == 'else' and stack:
            stack[-1] = [not stack[-1][1], True]
        elif kind == 'endif' and stack:
            stack.pop()
        elif kind == 'define' and live:
            macros.add(name)
            out.append(line)
    return '\n'.join(out)


def literals(text):
    """(width, value, spelling) of every sized hex literal."""
    for m in re.finditer(r"\b(29|32)\s*'\s*[sS]?[hH]\s*([0-9a-fA-F_]+)", text):
        yield int(m.group(1)), int(m.group(2).replace('_', ''), 16), m.group(0)


def instantiated(module, inst, texts):
    pat = re.compile(r'\b%s\b\s*(#\s*\((?:[^();]|\((?:[^()]|\([^()]*\))*\))*\))?\s*\b%s\b\s*\('
                     % (re.escape(module), re.escape(inst)))
    return any(pat.search(t) for t in texts)


def diff_lines(a, b, path):
    out = git('diff', '--no-color', '-w', '-U0', a, b, '--', path)
    return collections.Counter(l for l in out.split('\n')
                               if l[:1] in '+-' and l and not l.startswith(('+++', '---')))


def main():
    qsf = read('Minimig_ch96.qsf')
    # A. project settings
    for pat in (r'TOP_LEVEL_ENTITY\s+sys_top\b', r'DEVICE\s+5CSEBA6U19I7\b', r'SDC_FILE\s+Minimig_ch96\.sdc'):
        check(re.search(pat, qsf), 'qsf: %s missing' % pat)
    check(len(re.findall(r'TOP_LEVEL_ENTITY', qsf)) == 1, 'qsf: exactly one TOP_LEVEL_ENTITY')
    have = set(re.findall(r'VERILOG_MACRO\s+"(\w+)=1"', qsf))
    check(have == MACROS, 'qsf: macros are %s, expected %s' % (sorted(have), sorted(MACROS)))
    for src in ('template/sys/pins_ch96.tcl', 'ch96/hps_ch96.tcl', 'files_ch96.qip'):
        check(re.search(r'^source\s+%s\s*$' % re.escape(src), qsf, re.M), 'qsf: does not source ' + src)

    # B. every referenced file exists
    sources, seen = [], set()
    walk('Minimig_ch96.qsf', seen, sources)
    files = set(sources)
    check(len(files) > 60, 'file graph: only %d files found (parser broken?)' % len(files))

    # C. the DE10 core file list is fully covered
    de10, _seen = [], set()
    walk('files.qip', _seen, de10)
    missing = sorted(set(de10) - files - {'Minimig.sdc'})
    check(not missing, 'files.qip entries not in the Chameleon96 build: %s' % missing)

    # D. template submodule
    entry = git('ls-tree', 'HEAD', 'template').split()
    check(len(entry) >= 3 and entry[2] == TEMPLATE_PIN, 'template submodule is not pinned at ' + TEMPLATE_PIN[:7])
    check(TEMPLATE_URL in read('.gitmodules'), '.gitmodules: url is not ' + TEMPLATE_URL)

    # E. instance names used by the placement and timing files
    hdl = [f for f in files if f.endswith(('.v', '.sv', '.vh'))]
    live = {f: preprocess(read(f), MACROS) for f in hdl}
    texts = list(live.values())
    pairs = set()
    for f in ('files_ch96.qip', 'Minimig_ch96.sdc'):
        body = re.sub(r'(?m)^\s*#.*$', '', read(f))
        pairs |= set(re.findall(r'\b([a-z_]\w*):([a-z_]\w*)\b', body))
    pairs.discard(('quartus_sh', 'sys'))
    check(len(pairs) >= 6, 'only %d module:instance pairs found in the qip/sdc' % len(pairs))
    for module, inst in sorted(pairs):
        check(instantiated(module, inst, texts), 'no instance "%s" of module %s (used by the qip/sdc)' % (inst, module))
    for module, inst in (('clocks_ch96', 'clocks_ch96'), ('pll_ch96', 'pll'), ('pll_ch96_0002', 'pll_inst'),
                         ('cyclonev_hps_interface_peripheral_i2c', 'hdmi_i2c'), ('pll_hdmi', 'pll_hdmi'),
                         ('pll_audio', 'pll_audio'), ('emu', 'emu')):
        check(instantiated(module, inst, texts), 'no instance "%s" of module %s (SDC path)' % (inst, module))

    # F. DDR3 addresses: nothing of the FPGA may sit at or above 0x20000000 (512 MB board)
    for f, text in sorted(live.items()):
        for width, value, spelled in literals(text):
            byte = value * 8 if width == 29 else value
            flag = os.path.basename(f) == 'akiko.v' and value == 0x20000000      # interrupt flag bit
            if 0x20000000 <= byte < 0x40000000 and not flag:
                check(False, '%s: %s is byte address 0x%08X, above the 512 MB limit' % (f, spelled, byte))
    for f, needle in (('rtl/rtg_blit.v', "29'h03200000"),
                      ('rtl/A2065/a2065_ddr3_mailbox.v', "29'h033E0000"),
                      ('Minimig.sv', "drive_sounds #(10'h066)"),
                      ('Minimig.sv', "9'b0001_1001_0"),
                      ('rtl/ch96/rom_ch96.sv', "9'b0001_1_00_01"),
                      ('sys/sys_top.v', "RAMBASE(32'h1E800000)")):
        check(f in live and needle in live[f], '%s: %s is not active in the Chameleon96 build' % (f, needle))

    # G. the merge carries teiram's changes unmodified, apart from the reviewed exceptions
    adapted = {'Minimig_ch96.qsf', 'Minimig_ch96.sdc', 'files_ch96.qip', 'rtl/ch96/README.md'}
    dropped = {'releases/Minimig_20261226_ch96.rbf'}
    theirs = {'.github/workflows/ch96.yml'}                    # added by the user (8123646)
    his = git('diff', '--name-only', HIS_BASE, HIS_TIP).split()
    check(len(his) > 30, 'teiram change list: only %d files' % len(his))
    for f in his:
        if f in dropped:
            check(not os.path.exists(os.path.join(ROOT, f)), f + ' should have been removed')
        elif f == 'template' or f in adapted or f in theirs:
            continue
        elif not git('diff', '--name-only', HIS_TIP, 'HEAD', '--', f).strip():
            check(True, f)
        else:
            tip = MERGED if f in ('Minimig.sv', 'rtl/ddram_ctrl.v') else 'HEAD'    # later changes: section J
            a, b = diff_lines(HIS_BASE, HIS_TIP, f), diff_lines(UPSTREAM, tip, f)
            only_his, only_ours = a - b, b - a
            if f == 'Minimig.sv':                        # only the include of emu_ports.vh differs
                only_his = [l for l in only_his if not re.match(
                    r'\+\s*(`include "(template/)?sys/emu_ports\.vh"|`ifdef MISTER_CHAMELEON96|`else|`endif)\s*$', l)]
                only_ours = [l for l in only_ours if 'sys/emu_ports.vh' not in l]
            check(not only_his and not only_ours,
                  '%s: differs from teiram\'s change: %s %s' % (f, list(only_his)[:3], list(only_ours)[:3]))

    # H. the MiSTer framework only gains lines (the DE10-Nano path stays as upstream)
    removed = [l for l in git('diff', '-U0', UPSTREAM, 'HEAD', '--', 'sys').split('\n')
               if l.startswith('-') and not l.startswith('---')]
    check(not removed, 'sys/: upstream lines removed or changed: %s' % removed[:3])

    # I. old bring-up files are gone, no conflict markers
    # (section J below: the register stages in the memory wiring)
    for f in ('rtl/ch96_diag.sv', 'rtl/ch96_pll_ctrl.sv', 'rtl/ch96_pll_plan.vh', 'rtl/pll_ch96.v',
              'rtl/pll_ch96.qip', 'rtl/sim/ch96_pll/run.sh'):
        check(not os.path.exists(os.path.join(ROOT, f)), f + ': old bring-up file still present')
    changed = git('diff', '--name-only', '--diff-filter=AM', UPSTREAM, 'HEAD').split()
    for f in changed:
        if os.path.isfile(os.path.join(ROOT, f)) and not f.endswith('.rbf'):
            check(not re.search(r'(?m)^(<<<<<<< |>>>>>>> )', read(f)), f + ': merge conflict marker')

    # J. register stages (ddr_pipe) on both sides of rtg_arb and on the read data; DE10-Nano wiring unchanged
    check('rtl/ch96/ddr_pipe.sv' in files, 'files_ch96.qip: rtl/ch96/ddr_pipe.sv missing')
    top = ' '.join(live['Minimig.sv'].split())
    for needle in ('ddr_pipe low_pipe', 'ddr_pipe io_pipe', '.wr_pending(lowp_wr_pending)',
                   'assign blt_barrier_req_q = rtg_blt_barrier_req & ~lowp_wr_pending;',
                   '.blt_barrier_req (blt_barrier_req_q),', '.m1_address(lowp_address)',
                   '.m1_waitrequest(lowp_waitrequest)', '.m0_address (iop_address),',
                   '.m0_read (iop_read),', '.m0_write (iop_write),', '.m0_waitrequest (iop_waitrequest),',
                   '.s_waitrequest(low2_waitrequest)', '.s_waitrequest(io_mem_waitrequest)',
                   '.s_readdata(rsp_readdata), .s_readdatavalid(rsp_readdatavalid)', '.ddr_dout(io_mem_readdata),'):
        check(needle in top, 'Minimig.sv: "%s" not active on the Chameleon96' % needle)
    de10_macros = MACROS - {'MISTER_CHAMELEON96'}
    was = preprocess(git('show', MERGED + ':Minimig.sv'), de10_macros).split()
    now = preprocess(read('Minimig.sv'), de10_macros).split()
    check(was == now, 'Minimig.sv: the DE10-Nano build differs from ' + MERGED)
    # no downward two-word read across a jump in the Chameleon96 address map; DE10-Nano unchanged
    needle = "cpu_below_sb <= (cpuAddr[28:3] == sb_last - 1'd1) && |cpuAddr[22:3];"
    check(needle in ' '.join(live['rtl/ddram_ctrl.v'].split()), 'ddram_ctrl.v: "%s" not active' % needle)
    was = preprocess(git('show', MERGED + ':rtl/ddram_ctrl.v'), de10_macros).split()
    now = preprocess(read('rtl/ddram_ctrl.v'), de10_macros).split()
    check(was == now, 'ddram_ctrl.v: the DE10-Nano build differs from ' + MERGED)

    # J. roadmap: every step states its three verifications
    steps = re.split(r'(?m)^## Step ', read('docs/ch96/ROADMAP.md'))[1:]
    check(len(steps) >= 5, 'ROADMAP.md: fewer than 5 "## Step N" sections')
    for i, body in enumerate(steps):
        check(body.startswith('%d ' % i) or body.startswith('%d.' % i), 'ROADMAP.md: step %d out of order' % i)
        body = body.split('\n## ')[0]
        for v in ('V1', 'V2', 'V3'):
            check(re.search(r'\b%s\b' % v, body), 'ROADMAP.md: step %d has no %s' % (i, v))

    print('%d files in the build; %d checks passed, %d failed' % (len(files), passed, failed))
    return 1 if failed else 0


if __name__ == '__main__':
    sys.exit(main())
