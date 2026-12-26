#!/usr/bin/env python3
"""Step 1 / V1 [SBX]: static checks of the Chameleon96 project plumbing.

No Quartus needed.  Run from anywhere:  python3 docs/ch96/verify/check_ch96_project.py
Exit code 0 only if every check passes.

What it proves (and what it does not):
  * with MISTER_CHAMELEON96 undefined the guarded files are byte-identical (modulo
    line endings) to the DE10 baseline commit, so the DE10 build cannot change;
  * in ch96 mode the port list, nets, instance connections and file closure are
    consistent (names, not electrical behaviour);
  * the framework deltas are the ones the Chameleon96 template carries (drift).
It does NOT prove Quartus accepts the code (that is V2) nor that it runs (V3).
"""
import difflib, os, re, subprocess, sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..', '..'))
BASE = '7251946'
MACRO = 'MISTER_CHAMELEON96'
CH96_MACROS = {MACRO, 'MISTER_FB', 'MISTER_FB_PALETTE', 'MISTER_DISABLE_ALSA'}
GUARDED = ['sys/sys_top.v', 'sys/sysmem.sv', 'sys/emu_ports.vh',
           'sys/pll_hdmi/pll_hdmi_0002.v', 'Minimig.sv']
UNCHANGED = ['Minimig.qsf', 'Minimig.qpf', 'Minimig.sdc', 'files.qip', 'sys/sys.qip',
             'sys/sys.tcl', 'sys/sys_top.sdc', 'sys/build_id.tcl']
TEMPLATE_COMMIT = '284e9a9'

results = []


def check(name, ok, detail=''):
    results.append((name, ok, detail))
    print(('PASS ' if ok else 'FAIL ') + name + ((' -- ' + detail) if detail and not ok else ''))


def rd(path):
    with open(os.path.join(ROOT, path), 'rb') as f:
        return f.read().decode('utf-8', 'replace').replace('\r\n', '\n')


def git(*a):
    return subprocess.run(['git', '-C', ROOT] + list(a), capture_output=True, text=True)


def base_text(path):
    r = git('show', '%s:%s' % (BASE, path))
    return r.stdout.replace('\r\n', '\n') if r.returncode == 0 else None


DIRECTIVE = re.compile(r'^\s*`(ifdef|ifndef|else|elsif|endif)\b\s*(\w*)')


def preprocess(text, resolve, defined, expand_includes=False):
    """Resolve `ifdef/`ifndef/`else/`endif for macros in `resolve` only (others are kept
    as text).  `defined` = macros considered defined.  Directive lines of resolved macros
    are dropped.  Optionally expands `include "ch96/..." (and sys/emu_ports.vh)."""
    out, stack = [], []   # stack entries: (ours, active_before, cond)
    def active():
        return all(a for (o, a, c) in stack if o) if stack else True
    for line in text.split('\n'):
        m = DIRECTIVE.match(line)
        if m:
            kind, name = m.groups()
            if kind in ('ifdef', 'ifndef'):
                ours = name in resolve
                cond = (name in defined) if kind == 'ifdef' else (name not in defined)
                stack.append([ours, cond, cond])
                if not ours and active():
                    out.append(line)
                continue
            if kind == 'else':
                e = stack[-1]
                if e[0]:
                    e[1] = not e[2]
                    continue
                if active():
                    out.append(line)
                continue
            if kind == 'endif':
                e = stack.pop()
                if e[0]:
                    continue
                if active():
                    out.append(line)
                continue
            if active():
                out.append(line)
            continue
        if not active():
            continue
        im = re.match(r'^\s*`include\s+"([^"]+)"', line)
        if expand_includes and im and (im.group(1).startswith('ch96/') or im.group(1) == 'sys/emu_ports.vh'):
            inc = preprocess(rd(im.group(1)), resolve, defined, expand_includes)
            out.append(inc.rstrip('\n'))
            continue
        out.append(line)
    assert not stack, 'unbalanced ifdef/endif'
    return '\n'.join(out)


def ports_of_header(text):
    """Port names of the first module header in already-preprocessed text."""
    m = re.search(r'\bmodule\s+\w+\s*(?:#\s*\(.*?\)\s*)?\((.*?)\)\s*;', text, re.S)
    body = re.sub(r'//[^\n]*', '', m.group(1))
    names = []
    for item in body.split(','):
        item = item.strip()
        if not item:
            continue
        item = re.sub(r'\[[^\]]*\]', ' ', item)
        toks = re.findall(r'[A-Za-z_]\w*', item)
        if toks:
            names.append(toks[-1])
    return names


def instance_conns(text, module, inst):
    m = re.search(r'\b%s\s+%s\s*\((.*?)\n\)\s*;' % (module, inst), text, re.S)
    if not m:
        return None
    body = re.sub(r'//[^\n]*', '', m.group(1))
    return re.findall(r'\.\s*(\w+)\s*\(', body)


# ---------------------------------------------------------------- check 1
bad = []
for p in GUARDED:
    base = base_text(p)
    cur = rd(p)
    if base is None:
        bad.append(p + ' (missing in baseline)')
        continue
    try:
        off = preprocess(cur, {MACRO}, set())
    except AssertionError as e:
        bad.append('%s: %s' % (p, e))
        continue
    if off != base:
        d = list(difflib.unified_diff(base.split('\n'), off.split('\n'), 'baseline', 'macro-off', lineterm='', n=0))
        bad.append('%s differs (%d diff lines, first: %s)' % (p, len(d), d[2:4]))
check('1a macro-off text of every guarded file equals baseline %s' % BASE, not bad, '; '.join(bad))

changed = git('diff', '--name-only', BASE, '--', *UNCHANGED).stdout.split()
check('1b DE10 project files are unchanged vs baseline', not changed, ' '.join(changed))

# files touched outside the allowed set (new files are fine under ch96/, docs/, .github/, template)
allowed_prefix = ('docs/ch96/', 'ch96/', '.github/workflows/ch96', 'template', '.gitmodules',
                  'Minimig_ch96.',
                  # new Chameleon96 sources (Step 2)
                  'rtl/ch96_', 'rtl/pll_ch96', 'rtl/sim/ch96_')
touched = git('diff', '--name-only', BASE).stdout.split() + git('ls-files', '--others', '--exclude-standard').stdout.split()
stray = [t for t in touched if t not in GUARDED and not t.startswith(allowed_prefix)]
check('1c no file outside the Chameleon96 set is modified', not stray, ' '.join(stray))

# ---------------------------------------------------------------- check 2
qsf = rd('Minimig_ch96.qsf')
need = ['TOP_LEVEL_ENTITY sys_top', 'FAMILY "Cyclone V"', 'DEVICE 5CSEBA6U19I7', 'DEVICE_FILTER_PACKAGE UFBGA',
        'DEVICE_FILTER_PIN_COUNT 484', 'DEVICE_FILTER_SPEED_GRADE 7', 'GENERATE_RBF_FILE ON',
        'VERILOG_MACRO "MISTER_CHAMELEON96=1"', 'VERILOG_MACRO "MISTER_FB=1"',
        'VERILOG_MACRO "MISTER_FB_PALETTE=1"', 'VERILOG_MACRO "MISTER_DISABLE_ALSA=1"',
        'SDC_FILE Minimig_ch96.sdc', 'source template/sys/pins_ch96.tcl', 'source ch96/hps_ch96.tcl',
        'source files.qip', 'PARTITION_HIERARCHY root_partition',
        'QIP_FILE rtl/pll_ch96.qip', 'SYSTEMVERILOG_FILE rtl/ch96_pll_ctrl.sv',
        'SYSTEMVERILOG_FILE rtl/ch96_diag.sv', 'SYSTEMVERILOG_FILE template/sys/psram/diag/hex_overlay.sv']
miss = [n for n in need if n not in qsf]
check('2a Minimig_ch96.qsf has the planned entity/device/macros/sources', not miss, ', '.join(miss))
order = [qsf.find('SDC_FILE Minimig_ch96.sdc'), qsf.find('source files.qip')]
check('2b framework SDC precedes files.qip (Minimig.sdc)', 0 <= order[0] < order[1])
check('2c DE10 sources are not pulled in (sys.tcl/sys_analog.tcl/SDRAM)',
      'sys/sys.tcl' not in qsf and 'sys_analog' not in qsf)
check('2d qpf revision and Quartus version', 'PROJECT_REVISION = "Minimig_ch96"' in rd('Minimig_ch96.qpf')
      and 'QUARTUS_VERSION = "17.0"' in rd('Minimig_ch96.qpf'))
check('2e DE10 qsf does not define the ch96 macro', MACRO not in rd('Minimig.qsf'))

# ---------------------------------------------------------------- check 3
defined = set(CH96_MACROS)
top_on = preprocess(rd('sys/sys_top.v'), CH96_MACROS | {'MISTER_DUAL_SDRAM', 'MISTER_DEBUG_NOHDMI',
                    'MISTER_SMALL_VBUF'}, defined, expand_includes=True)
ch96_ports = ports_of_header(top_on)
pins = rd('template/sys/pins_ch96.tcl') if os.path.exists(os.path.join(ROOT, 'template/sys/pins_ch96.tcl')) else ''
pin_names = set(re.findall(r'-to\s+(\w+)', pins))
check('3a template submodule present at the pinned commit',
      bool(pins) and git('-C', 'template', 'rev-parse', '--short', 'HEAD').returncode in (0, 128) and
      subprocess.run(['git', '-C', os.path.join(ROOT, 'template'), 'rev-parse', '--short', 'HEAD'],
                     capture_output=True, text=True).stdout.strip().startswith(TEMPLATE_COMMIT),
      'run: git submodule update --init')
check('3b ch96 ports == pad names constrained in pins_ch96.tcl', set(ch96_ports) == pin_names,
      'ports-pins=%s pins-ports=%s' % (sorted(set(ch96_ports) - pin_names), sorted(pin_names - set(ch96_ports))))
de10_ports = ports_of_header(preprocess(base_text('sys/sys_top.v'), {'MISTER_DUAL_SDRAM'}, set()))
# HDMI_I2C_SCL/SDA are replaced by the I2C2 pads (guarded hdmi_i2c block)
REPLACED = {'HDMI_I2C_SCL': 'I2C2_SCL', 'HDMI_I2C_SDA': 'I2C2_SDA'}
nets = rd('ch96/sys_top_nets.vh')
declared = set(re.findall(r'^\s*(?:wire|reg)\b[^;=]*?\b(\w+)\s*(?:=[^;]*)?;', nets, re.M))
for line in re.findall(r'^\s*wire\b([^;]*);', nets, re.M):
    for part in line.split(','):
        part = re.sub(r'\[[^\]]*\]', ' ', part.split('=')[0])
        t = re.findall(r'[A-Za-z_]\w*', part)
        if t:
            declared.add(t[-1])
declared.add('clk_50m')
lost = [p for p in de10_ports if p not in set(ch96_ports) | declared and REPLACED.get(p) not in ch96_ports]
dup = [p for p in ch96_ports if p in declared]
check('3c every DE10 sys_top port is a ch96 port or an internal net', not lost, ' '.join(lost))
check('3d no name is both a ch96 port and an internal net', not dup, ' '.join(dup))
check('3e DE10 port count sanity', len(de10_ports) > 50 and len(ch96_ports) == 15,
      '%d DE10 ports, %d ch96 ports' % (len(de10_ports), len(ch96_ports)))
check('3f every pad drive in the nets file uses a declared pad (LCD/I2S/LED)',
      all(re.search(r'assign\s+%s\b' % n, nets) for n in
          ['LCD_R', 'LCD_G', 'LCD_B', 'LCD_DE', 'LCD_HSYNC', 'LCD_VSYNC', 'LCD_PIXEL_CLK',
           'I2S_MCLK', 'I2S_TXC', 'I2S_TXFS', 'I2S_TXD', 'LED_YELLOW', 'LED_BLUE']))

# ---------------------------------------------------------------- check 4
emu_ports_on = preprocess(rd('sys/emu_ports.vh'), set(CH96_MACROS) | {'MISTER_DUAL_SDRAM'}, defined)
emu_ports = ports_of_header('module emu(\n' + emu_ports_on + '\n);')
conn = instance_conns(top_on, 'emu', 'emu')
check('4a emu instance found in ch96-mode sys_top.v', conn is not None)
if conn:
    extra = [c for c in conn if c not in emu_ports]
    free = [p for p in emu_ports if p not in conn]
    check('4b every emu connection names an emu port', not extra, ' '.join(extra))
    check('4c every emu port is connected', not free, ' '.join(free))
    check('4d CLK_100M and PSRAM/PSRAM2 ports are connected',
          all(x in conn for x in ['CLK_100M', 'PSRAM_SCLK', 'PSRAM_CE_N', 'PSRAM_SIO_OUT', 'PSRAM_SIO_OE',
                                  'PSRAM_SIO_IN', 'PSRAM2_SCLK', 'PSRAM2_CE_N', 'PSRAM2_SIO_OUT',
                                  'PSRAM2_SIO_OE', 'PSRAM2_SIO_IN']))
sm_on = preprocess(rd('sys/sysmem.sv'), {MACRO}, defined)
sm_ports = ports_of_header(sm_on)
sm_conn = instance_conns(top_on, 'sysmem_lite', 'sysmem')
check('4e sysmem_lite connections match its ports (incl. clk_50m)',
      sm_conn is not None and not [c for c in sm_conn if c not in sm_ports] and 'clk_50m' in sm_conn
      and 'clk_50m' in sm_ports,
      ' '.join([c for c in (sm_conn or []) if c not in sm_ports]))
mm = rd('Minimig.sv')
mm_on = preprocess(mm, {MACRO}, defined)
check('4f Minimig.sv stubs present (ch96_hold, io_wait=0, DDR gate, PSRAM idle)',
      all(x in mm_on for x in ['ch96_hold', "assign io_wait = 1'b0", 'DDRAM_RD = ch96_ddram_rd & ~ch96_hold',
                               "assign PSRAM_CE_N     = 1'b1", "assign PSRAM2_CE_N    = 1'b1"]))
check('4g PSRAM ports of emu are all driven by Minimig.sv in ch96 mode',
      all(re.search(r'assign\s+%s\b' % n, mm_on) for n in
          ['PSRAM_SCLK', 'PSRAM_CE_N', 'PSRAM_SIO_OUT', 'PSRAM_SIO_OE',
           'PSRAM2_SCLK', 'PSRAM2_CE_N', 'PSRAM2_SIO_OUT', 'PSRAM2_SIO_OE']))

mm_code = re.sub(r'//[^\n]*', '', mm_on)
name = re.search(r'localparam\s+CONF_STR\s*=\s*\{\s*"([^;"]*);', mm_code)
name = name.group(1) if name else ''
# The HPS app draws the Minimig menu and runs its Minimig support for exactly this name
# (compared without case). That support needs the DDR3 addresses of the HPS patch (4k).
check('4i ch96 core name is "Minimig", so the HPS app shows the Minimig menu',
      name == 'Minimig', repr(name))

hps = rd('docs/ch96/hps/0001-chameleon96-minimig-ddr3-addresses.patch')
added = {k: int(v, 16) for k, v in re.findall(r'^\+#define\s+(\w+)\s+(0x[0-9A-Fa-f]+)', hps, re.M)}
block = re.search(r'^CH96 = \[(.*?)^\]', rd('docs/ch96/verify/ddr_map_check.py'), re.M | re.S)
ddr_map = block.group(1) if block else ''
want = {}
for macro, region in (('SHMEM_ADDR', 'Shared folder buffer'), ('DSND_ADDR', 'Drive sounds'),
                      ('DDR3_FLAT_BASE', 'A2065 board RAM + mailbox')):
    m = re.search(r'\("%s",\s+(0x[0-9A-Fa-f]+)' % re.escape(region), ddr_map)
    want[macro] = int(m.group(1), 16) if m else None
check('4k HPS patch moves the three Minimig DDR3 addresses to the ch96 map, below 512 MB',
      added == want and all(v is not None and v < 0x20000000 for v in want.values()),
      ' '.join('%s=%#x' % kv for kv in sorted(added.items())))


def drivers(net):
    return [(i, ' '.join(v.split())) for i, v in
            re.findall(r'assign\s+%s\b\s*(\[\d+\])?\s*=\s*([^;]+);' % net, mm_code)]


lights = {'LED_USER': 'ch96_blink_sys[24]', 'LED_DISK': "{1'b1, ch96_blink_50[25]}",
          'LED_POWER': "{1'b1, locked}"}
bad_lights = [n for n, v in lights.items() if drivers(n) != [('', v)]]
bad_lights += ['%s also on a port' % n for n in lights
               if re.search(r'\.\w+\s*\(\s*%s\b' % n, mm_code)]
bad_lights += [c for c, clk in (('ch96_blink_sys', 'clk_sys'), ('ch96_blink_50', 'CLK_50M'))
               if not re.search(r'always\s*@\(posedge\s+%s\)\s*%s\s*<=' % (clk, c), mm_code)]
check('4j bring-up LEDs: D5=clk_sys blink, D6=50 MHz blink, D7=core PLL lock, one driver each',
      not bad_lights, ' '.join(bad_lights))

rambase = re.findall(r"\.RAMBASE\(\s*(32'h[0-9A-Fa-f]+)\s*\)", top_on)
check("4h ascal RAMBASE is 32'h1E800000 in ch96 mode (as template sys_top.v; DE10 keeps 32'h20000000 by 1a)",
      rambase == ["32'h1E800000"], str(rambase))

# ---------------------------------------------------------------- check 5
def qip_files(path, extra_vars=None):
    files = []
    txt = rd(path)
    for l in txt.split('\n'):
        m = re.search(r'-name\s+\w*_FILE\s+(.*)$', l)
        if not m or l.lstrip().startswith('#'):
            continue
        arg = m.group(1).strip()
        j = re.match(r'\[file join \$(?:::quartus\(qip_path\)|ch96_sys_dir)\s+(\S+)\s*\]', arg)
        files.append(('sys/' + j.group(1)) if j else arg)
    return files

fq = qip_files('files.qip')
sq = qip_files('ch96/sys_ch96.qip')
missing = [f for f in fq + sq if f.startswith(('sys/', 'rtl/')) or '/' not in f
           if not f.startswith('[') and not os.path.exists(os.path.join(ROOT, f))]
check('5a every file named by files.qip / sys_ch96.qip exists', not missing, ' '.join(missing))
mods = {}
for f in fq + sq:
    fp = os.path.join(ROOT, f)
    if os.path.isfile(fp) and f.endswith(('.v', '.sv', '.vhd')) and not f.endswith('.vhd'):
        for m in re.finditer(r'^\s*module\s+(\w+)', rd(f), re.M):
            mods.setdefault(m.group(1), set()).add(f)
dups = {k: v for k, v in mods.items() if len(v) > 1}
check('5b no module is defined in two files of the ch96 file set', not dups, str(dups))
sys_qip_lines = [l for l in rd('sys/sys.qip').split('\n') if l.strip() and 'sys_top.sdc' not in l]
mine = rd('ch96/sys_ch96.qip').split('\n')
mine = [l for l in mine if l.strip() and not l.startswith('#') and not l.startswith('set ch96_sys_dir')]
norm = [l.replace('$::quartus(qip_path)', '$ch96_sys_dir').replace('$ch96_sys_dir pll_q', '$ch96_sys_dir/pll_q')
        .replace('$::quartus(qip_path) pll_q', '$ch96_sys_dir/pll_q') for l in sys_qip_lines]
check('5c sys_ch96.qip == sys/sys.qip minus sys_top.sdc (paths re-rooted)',
      [re.sub(r'\s+', ' ', a) for a in norm] == [re.sub(r'\s+', ' ', b) for b in mine])
inc_missing = []
for p in GUARDED:
    for m in re.finditer(r'`include\s+"(ch96/[^"]+)"', rd(p)):
        if not os.path.exists(os.path.join(ROOT, m.group(1))):
            inc_missing.append(m.group(1))
check('5d every `include "ch96/..." target exists', not inc_missing, ' '.join(inc_missing))
check('5e build_id.tcl is the one of the template',
      rd('sys/build_id.tcl') == rd('template/sys/build_id.tcl') if os.path.exists(os.path.join(ROOT, 'template/sys/build_id.tcl')) else False)

# ---------------------------------------------------------------- check 6 (drift vs template)
tdir = 'template/'
def trd(p):
    return rd(tdir + p) if os.path.exists(os.path.join(ROOT, tdir + p)) else None

def norm_lines(t):
    return [re.sub(r'\s+', ' ', l).strip() for l in t.split('\n')
            if l.strip() and not l.strip().startswith('//') and not l.strip().startswith('`')]

def drift(name, mine_text, tmpl_text, allow_tmpl_only=(), allow_mine_only=()):
    a, b = norm_lines(tmpl_text), norm_lines(mine_text)
    from collections import Counter
    ca, cb = Counter(a), Counter(b)
    t_only = [l for l in (ca - cb).elements() if not any(re.search(p, l) for p in allow_tmpl_only)]
    m_only = [l for l in (cb - ca).elements() if not any(re.search(p, l) for p in allow_mine_only)]
    check('6 drift %s vs template' % name, not t_only and not m_only,
          'template-only=%s mine-only=%s' % (t_only[:6], m_only[:6]))

if trd('sys/sysmem.sv') is not None:
    drift('sys/sysmem.sv', sm_on, trd('sys/sysmem.sv'))
    drift('sys/emu_ports.vh', emu_ports_on, preprocess(trd('sys/emu_ports.vh'), set(CH96_MACROS) | {'MISTER_DUAL_SDRAM'}, defined),
          allow_tmpl_only=(), allow_mine_only=(r'^(input|output) .*LFB_', r'MISTER_FB'))
    drift('sys/pll_hdmi/pll_hdmi_0002.v', preprocess(rd('sys/pll_hdmi/pll_hdmi_0002.v'), {MACRO}, defined),
          trd('sys/pll_hdmi/pll_hdmi_0002.v'))
    # sys_top: the template is older than the fork in two places (registered audio, LFB_*);
    # its header/fan/loan-I/O code lives in ch96/*.vh here.
    all_mine = top_on   # includes (ports, nets, fan) already expanded
    OPTS = set(CH96_MACROS) | {'MISTER_DUAL_SDRAM', 'MISTER_DEBUG_NOHDMI', 'MISTER_SMALL_VBUF'}
    drift('sys/sys_top.v', all_mine, preprocess(trd('sys/sys_top.v'), OPTS, defined),
          allow_tmpl_only=(
              r'^(input|output|inout) ',                    # DE10 header, replaced by pads
              r'^//+ ?(CLOCK|HDMI|SDR|PSRAM|VGA|AUDIO|SDIO|I/O|ADC|MB |USER IO)',
              r'AUDIO_(SPDIF|R|L) +=? ?av_dis \? 1\'bZ : \(SW\[0\] \| mcp_en\)',  # combinational audio
              r'^output FAN_PWM',
              r'^wire sd_cd = SDCD_SPDIF',                  # constant card-detect in ch96 mode
              r'HDMI_I2C_S(CL|DA)',                         # renamed to the I2C2 pads
          ),
          allow_mine_only=(
              r'^(input|output|inout) ', r'^wire ', r'^assign ', r'^cyclonev_hps_interface_loan_io', r'^\.loan', r'^\);',
              r'LFB_', r'aud_(spdif|r|l)_q', r'^always @\(posedge clk_audio\)', r'^reg aud_', r'^end$',
              r'^`',                                          # remaining directives
              r'^// ', r'^localparam',
              r'^\.s(cl|da)\(I2C2_S(CL|DA)\),?$', r'^\($',  # I2C2 pad names; header paren
          ))
else:
    check('6 drift checks (template submodule files present)', False, 'run: git submodule update --init')

# ---------------------------------------------------------------- check 7: workflow & macros
wf = rd('.github/workflows/ch96-build.yaml')
check('7a build-only workflow compiles Minimig_ch96 with Quartus 17.0 and does not release',
      'raetro/quartus:17.0' in wf and 'Minimig_ch96' in wf and 'contents: read' in wf and 'releases/' not in wf)
check('7b macro used in the guarded set and defined only in the ch96 qsf',
      all(MACRO in rd(p) for p in GUARDED) and MACRO in qsf and MACRO not in rd('Minimig.qsf'))
check('7c hps_ch96.tcl places uart and hdmi_i2c only (no spi atom: ALSA disabled)',
      'HPSINTERFACEPERIPHERALUART_X52_Y67_N111' in rd('ch96/hps_ch96.tcl')
      and 'HPSINTERFACEPERIPHERALI2C_X52_Y60_N111' in rd('ch96/hps_ch96.tcl')
      and 'SPIMASTER' not in rd('ch96/hps_ch96.tcl'))

sdc = rd('Minimig_ch96.sdc')
check('7d sdc: root-level names (no *| prefix on hdmi_i2c/pll_hdmi/pll_audio)',
      not re.search(r'\*\|(hdmi_i2c|pll_hdmi|pll_audio)\|', sdc) and 'hdmi_i2c|out_clk' in sdc)
check('7e SDCD_SPDIF has a single driver in ch96 mode (tri-state in sys_top.v only)',
      not re.search(r'SDCD_SPDIF\s*=\s*1', top_on) and len(re.findall(r'assign\s+SDCD_SPDIF', top_on)) == 1)

# ---------------------------------------------------------------- check 8: net-level lint of ch96-mode sys_top
# A small tokenizer-based lint (no Verilog tool is available here). It is calibrated by running the same
# analysis on the DE10 baseline text (with the ch96 build's other macros) and only failing on NEW findings.
KEYWORDS = set('''module endmodule input output inout wire reg integer genvar localparam parameter logic tri assign
always initial begin end if else case casez casex endcase default for while repeat forever posedge negedge or and not
nand nor xor xnor buf function endfunction task endtask generate endgenerate defparam signed unsigned supply0 supply1
real time event wait disable force release fork join automatic bit byte int shortint longint var tri0 tri1 triand trior
wand wor return break continue do'''.split())


def _strip(t):
    t = re.sub(r'/\*.*?\*/', ' ', t, flags=re.S)
    t = re.sub(r'//[^\n]*', '', t)
    t = re.sub(r'"(?:\\.|[^"\\])*"', '""', t)
    return re.sub(r'`\w+', '', t)


def _top_module(t):
    m = re.search(r'\bmodule\s+sys_top\b(.*?)\bendmodule\b', _strip(t), re.S)
    return m.group(0)


def _split_top(s2):
    depth, cur, parts = 0, '', []
    for ch in s2:
        if ch in '([{':
            depth += 1
        if ch in ')]}':
            depth -= 1
        if ch == ',' and depth == 0:
            parts.append(cur)
            cur = ''
        else:
            cur += ch
    parts.append(cur)
    return parts


def lint(text):
    body = _top_module(text)
    h = re.search(r'\bmodule\s+sys_top\s*\((.*?)\)\s*;', body, re.S)
    rest = body[h.end():]
    occ, width, inits = [], {}, set()
    for item in h.group(1).split(','):
        item = re.sub(r'\s+', ' ', item.strip())
        m = re.match(r'(input|output|inout)\s*(reg|wire)?\s*(\[[^\]]*\])?\s*(\w+)$', item)
        if m:
            occ.append(m.group(4))
            width[m.group(4)] = (m.group(3) or '').replace(' ', '')
    kinds = {}
    for m in re.finditer(r'\b(wire|reg|integer|genvar|localparam|parameter|logic|tri)\b([^;]*);', rest):
        kind, body_s = m.group(1), m.group(2)
        w = re.match(r'\s*(?:signed\s*)?(\[[^\]]*\])?', body_s)
        for part in _split_top(body_s[w.end():]):
            nm = re.match(r'\s*(\w+)', part)
            if nm:
                occ.append(nm.group(1))
                kinds[nm.group(1)] = kind
                if kind in ('wire', 'tri', 'logic'):
                    width.setdefault(nm.group(1), (w.group(1) or '').replace(' ', ''))
                    if '=' in part:
                        inits.add(nm.group(1))
    declared = set(occ)
    inst = set(re.findall(r':\s*(\w+)', rest))
    for m in re.finditer(r'\b(\w+)\s*(?:#\s*\([^;]*?\)\s*)?(\w+)\s*\(\s*(?:\.|\n|\))', rest):
        if m.group(1) not in KEYWORDS:
            inst.add(m.group(2))
            inst.add(m.group(1))
    r2 = re.sub(r'\.\s*\w+\s*\(', ' (', rest)
    r2 = re.sub(r"\d*'[sS]?[bBoOdDhH][0-9a-fA-F_xXzZ?]+", ' 0 ', r2)
    r2 = re.sub(r'\$\w+', ' ', r2)
    used = set(re.findall(r'\b[A-Za-z_]\w*\b', r2))
    undeclared = sorted(u for u in used if u not in declared and u not in inst and u not in KEYWORDS)
    from collections import Counter
    dups = sorted(n for n, c in Counter(occ).items() if c > 1)
    assigns = Counter()
    bits = Counter()
    for m in re.finditer(r'\bassign\b\s*(?:#\s*\d+\s*)?([^;=]*?)=(?!=)', rest):
        lhs = m.group(1)
        for b in re.finditer(r'\b([A-Za-z_]\w*)\s*\[(\d+)\]', lhs):
            bits[(b.group(1), b.group(2))] += 1
        for nm in re.findall(r'\b[A-Za-z_]\w*\b', re.sub(r'\[[^\]]*\]', '', lhs)):
            assigns[nm] += 1
    # a wire that is read but has no driver at all: no assign, no initialiser and no appearance inside
    # any instance port connection (which may be an output).  Conservative: a net only wired to an
    # instance input counts as driven, so this never reports a net that something might drive.
    conn_ids = set()
    for m in re.finditer(r'\.\s*\w+\s*\(', rest):
        i, depth = m.end(), 1
        while i < len(rest) and depth:
            depth += (rest[i] == '(') - (rest[i] == ')')
            i += 1
        conn_ids.update(re.findall(r'\b[A-Za-z_]\w*\b', rest[m.end():i - 1]))
    occ_count = Counter(re.findall(r'\b[A-Za-z_]\w*\b', r2))
    undriven = sorted(n for n, k in kinds.items()
                      if k in ('wire', 'tri', 'logic') and n not in inits and not assigns.get(n)
                      and n not in conn_ids and occ_count.get(n, 0) >= 2)
    return dict(width=width, undeclared=undeclared, dups=dups, inits=inits, assigns=assigns, bits=bits,
                undriven=undriven)


OPTS_ALL = set(CH96_MACROS) | {'MISTER_DUAL_SDRAM', 'MISTER_DEBUG_NOHDMI', 'MISTER_SMALL_VBUF'}
L_on = lint(top_on)
L_base = lint(preprocess(base_text('sys/sys_top.v'), OPTS_ALL - {MACRO}, set(CH96_MACROS) - {MACRO}))
new_undecl = [u for u in L_on['undeclared'] if u not in L_base['undeclared']]
check('8a no new undeclared identifier in ch96-mode sys_top (vs DE10 baseline lint noise: %d names)'
      % len(L_base['undeclared']), not new_undecl, ' '.join(new_undecl))
new_dups = [d for d in L_on['dups'] if d not in L_base['dups']]
check('8b no name is declared twice in ch96-mode sys_top', not new_dups, ' '.join(new_dups))
wmis = [(n, L_base['width'][n], L_on['width'][n]) for n in L_base['width']
        if n in L_on['width'] and L_base['width'][n] != L_on['width'][n]]
check('8c every replacement net has the width of the DE10 port it replaces', not wmis, str(wmis))
conf = sorted(n for n in L_on['inits'] if L_on['assigns'].get(n))
check('8d no net has both an initialiser and an assign (double driver)', not conf, ' '.join(conf))
dupbits = sorted('%s[%s]' % k for k, v in L_on['bits'].items() if v > 1)
check('8e no bit of any net is assigned twice (loan_io_*, PSRAM*_SIO_IN, ...)', not dupbits, ' '.join(dupbits))
newmulti = sorted(n for n, v in L_on['assigns'].items() if v > 1 and v > L_base['assigns'].get(n, 0)
                  and not any(k[0] == n for k in L_on['bits']))
check('8f no whole-net assigned in two places beyond the baseline', not newmulti, ' '.join(newmulti))
new_undriven = [n for n in L_on['undriven'] if n not in L_base['undriven']]
check('8j no new net is read without a driver (baseline lint noise: %d names)' % len(L_base['undriven']),
      not new_undriven, ' '.join(new_undriven))

def _loan(t):
    d = {}
    for m in re.finditer(r'assign\s+(loan_io_(?:out|oe))\[(\d+)\]\s*=\s*([^;]+);', t):
        d[(m.group(1), int(m.group(2)))] = re.sub(r'\s+', '', m.group(3)).replace('led[', 'LED[')
    for m in re.finditer(r'assign\s+([\w\[\]]+)\s*=\s*loan_io_in\[(\d+)\]\s*;', t):
        d[('in', int(m.group(2)))] = re.sub(r'\s+', '', m.group(1))
    return d

if os.path.exists(os.path.join(ROOT, 'template/sys/ch96_top.sv')):
    lt, lm = _loan(rd('template/sys/ch96_top.sv')), _loan(nets)
    check('8g loan I/O map (LEDs, PSRAM 1 and 2, fan) equals template/sys/ch96_top.sv', lt == lm,
          'only-template=%s only-mine=%s' % (sorted(set(lt) - set(lm))[:5], sorted(set(lm) - set(lt))[:5]))
else:
    check('8g loan I/O map equals the template (submodule present)', False, 'run: git submodule update --init')

# 8h/8i: pad wiring and constants against the instance in template/sys/ch96_top.sv (independent derivation)
if os.path.exists(os.path.join(ROOT, 'template/sys/ch96_top.sv')):
    tt = _strip(rd('template/sys/ch96_top.sv'))
    inst_m = re.search(r'\bsys_top\s+\w+\s*\((.*?)\n\s*\)\s*;', tt, re.S)
    pairs = re.findall(r'\.(\w+)\s*\(\s*([^()]*?)\s*\)', inst_m.group(1))
    tmap = {a: b.strip() for a, b in pairs}
    pad_ports = set(ch96_ports)
    exp = {}
    for core, expr in tmap.items():
        if expr in pad_ports and core not in ('HDMI_I2C_SCL', 'HDMI_I2C_SDA'):
            exp[expr] = core                     # pad <- core signal (whole-signal pads)
    for m in re.finditer(r'assign\s+(LCD_[RGB]|LED_YELLOW|LED_BLUE)\s*=\s*(\w+)(\[[^\]]*\])?\s*;', tt):
        core = {'hdmi_d': 'HDMI_TX_D', 'led': 'LED'}[m.group(2)]
        exp[m.group(1)] = core + (m.group(3) or '')
    got = {m.group(1): re.sub(r'\s+', '', m.group(2)) for m in
           re.finditer(r'^assign\s+(\w+)\s*=\s*([^;]+);', nets, re.M)
           if m.group(1) in pad_ports}
    bad = ['%s: template %s, mine %s' % (k, v, got.get(k)) for k, v in sorted(exp.items()) if got.get(k) != v]
    check('8h every pad is driven by the same core signal/slice as in template ch96_top.sv (%d pads)' % len(exp),
          not bad and len(exp) >= 13, '; '.join(bad))
    consts = {a: b for a, b in tmap.items() if re.fullmatch(r"\d+'[bdh][01]+", b)}
    consts.update({'FPGA_CLK1_50': 'clk_50m', 'FPGA_CLK2_50': 'clk_50m', 'FPGA_CLK3_50': 'clk_50m'}
                  if all(tmap.get(k) == 'clk_50m' for k in ('FPGA_CLK1_50', 'FPGA_CLK2_50', 'FPGA_CLK3_50')) else {})
    badc = []
    for name, val in sorted(consts.items()):
        mm_ = re.search(r'^wire\s*(?:\[[^\]]*\])?\s*%s\s*=\s*([^;]+);' % name, nets, re.M)
        if not mm_ or re.sub(r'\s+', '', mm_.group(1)) != val:
            badc.append('%s: template %s, mine %s' % (name, val, mm_.group(1) if mm_ else None))
    sd = tmap.get('SDCD_SPDIF')                  # template wires it to a constant-1 net; mine: sd_cd in sys_top.v
    check('8i constants of the DE10-only inputs equal the template instance (%d)' % len(consts),
          not badc and sd is not None and "1'b1" in tt, '; '.join(badc))
else:
    check('8h/8i pad wiring and constants against the template', False, 'run: git submodule update --init')

ci_files = ['docs/ch96/verify/ci_check_map.py', 'docs/ch96/verify/ci_sta_report.tcl',
            'docs/ch96/verify/check_pll_plan.py', 'rtl/sim/ch96_pll/run.sh']
check('7f every script the workflow calls exists',
      all(f in wf and os.path.exists(os.path.join(ROOT, f)) for f in ci_files),
      ' '.join(f for f in ci_files if f not in wf or not os.path.exists(os.path.join(ROOT, f))))
st = subprocess.run([sys.executable, '-I', os.path.join(ROOT, 'docs/ch96/verify/ci_check_map.py'), '--selftest'],
                    capture_output=True, text=True)
check('7g ci_check_map.py selftest passes (synthetic report fragments)', st.returncode == 0, st.stdout[-300:])
try:
    import yaml
    wfd = yaml.safe_load(wf)
    jobs = wfd.get('jobs', {})
    check('7h workflow YAML parses; jobs static/sim/build/de10-baseline-map; the jobs that read git history fetch it',
          set(jobs) == {'static', 'sim', 'build', 'de10-baseline-map'} and
          all(any(s.get('with', {}).get('fetch-depth') == 0 for s in jobs[j]['steps'])
              for j in ('static', 'de10-baseline-map')))
except ImportError:
    check('7h workflow YAML (PyYAML not installed: textual check)', 'fetch-depth: 0' in wf and 'jobs:' in wf)

fails = [r for r in results if not r[1]]
print('\n%d checks, %d passed, %d failed' % (len(results), len(results) - len(fails), len(fails)))
sys.exit(1 if fails else 0)
