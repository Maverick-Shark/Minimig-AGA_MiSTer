#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""check_roadmap.py -- V1 (static) check of docs/ch96/ROADMAP.md      [SBX]

Keeps the roadmap honest.  It checks

  A  structure: steps 0..N in order, labelled bullets, V1/V2/V3 each with a
     run-on tag, "Depends on" names only lower steps, gates, ids, tables
  B  every `path` written in backticks exists, or sits in a clause marked
     "(new)".  A prefix (template: cpc: pcw: ts2068:) means another clone;
     those paths are skipped when the clone is not on this machine
  C  facts about the baseline commit, read with `git show <rev>:<file>`, so
     later commits on the branch do not change the answer
  D  facts about the other repositories (skipped when the clone is absent)
  E  the appendices against the output of ddr_map_check.py and
     psram_budget.py

Usage:  python3 -I docs/ch96/verify/check_roadmap.py [--repo DIR]
            [--roadmap FILE] [--baseline REV] [--clone NAME=DIR]... [--quiet]
Exit 0 when nothing failed.  Pure Python 3 and git, no other dependency.
"""
import argparse
import datetime
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
BASELINE = "7251946"
PINS = {"template": "284e9a9", "cpc": "5c80b58", "pcw": "3138e4f", "ts2068": "1adf39e"}
CLONE_DEFAULTS = {
    "template": ["/home/claude/teiram/template_mister_ch96", "../template_mister_ch96"],
    "cpc": ["/home/claude/teiram/amstrad_mister_ch96", "../amstrad_mister_ch96"],
    "pcw": ["/home/claude/teiram/amstrad-pcw_mister_ch96", "../amstrad-pcw_mister_ch96"],
    "ts2068": ["/home/claude/maverick/ts2068_ch96", "../ts2068_ch96"],
}
NO_CLONE_PREFIXES = {"main", "dist"}           # named in the roadmap, never cloned here
OWNERS = ("Maverick-Shark/", "teiram/", "shaeon/", "MiSTer-devel/")      # GitHub owner/repo names
PROJECT_DOCS = {"DDR_MAP.md", "DOCUMENTACION_microSD.md", "claude/minimig-aga-memory-map.md",
                "claude/minimig-de10-vs-chameleon96.md"}                 # live in the claude.ai Project
EXTERNAL = {"update.sh"}                                                  # on the SD card, not in a repo
KNOWN_EXT = {"v", "sv", "vh", "vhd", "py", "md", "qsf", "qpf", "sdc", "qip", "tcl", "yaml", "yml",
             "sh", "csv", "json", "ini", "rbf", "cpp", "s", "do", "txt", "c", "h"}
V2_TAGS = {"SBX", "SIM", "QRT", "CI", "HW"}
V3_TAGS = {"HW", "REV"}
STEP_RE = re.compile(r"^### Step (\d+) \u2014 (.+)$", re.M)


class Res:
    def __init__(self, quiet):
        self.quiet, self.passed, self.failed, self.skipped = quiet, 0, 0, 0

    def ok(self, cond, msg):
        cond = bool(cond)
        self.passed += cond
        self.failed += not cond
        if not cond or not self.quiet:
            print(("PASS  " if cond else "FAIL  ") + msg)
        return cond

    def skip(self, msg):
        self.skipped += 1
        if not self.quiet:
            print("SKIP  " + msg)

    def section(self, title):
        if not self.quiet:
            print("\n== " + title)


def git(repo, *args, check=True):
    p = subprocess.run(["git", "-C", repo] + list(args), capture_output=True, text=True,
                       encoding="utf-8", errors="replace")
    if check and p.returncode:
        raise RuntimeError("git %s failed: %s" % (" ".join(args), p.stderr.strip()))
    return p


def is_ancestor(repo, rev):
    return git(repo, "merge-base", "--is-ancestor", rev, "HEAD", check=False).returncode == 0


def run_script(name, *args):
    p = subprocess.run([sys.executable, "-I", os.path.join(HERE, name)] + list(args),
                       capture_output=True, text=True, encoding="utf-8", errors="replace")
    return p.returncode, p.stdout


# --------------------------------------------------------------------------- A
def block_of(text, m, heads, i):
    end = heads[i + 1].start() if i + 1 < len(heads) else len(text)
    nxt = re.search(r"^## ", text[m.end():end], re.M)
    return text[m.end(): m.end() + nxt.start()] if nxt else text[m.end():end]


def check_structure(text, r):
    r.section("A. structure")
    heads = list(STEP_RE.finditer(text))
    nums = [int(m.group(1)) for m in heads]
    r.ok(len(nums) >= 2 and nums == list(range(len(nums))),
         "steps are numbered 0..%d in order, no gaps" % (len(nums) - 1))
    blocks = {int(m.group(1)): (m.group(2), block_of(text, m, heads, i)) for i, m in enumerate(heads)}
    labels = [("Goal", r"^- \*\*Goal:\*\*"),
              ("Changes or Rungs", r"^- \*\*(?:Changes|Rungs)\b[^*\n]*:\*\*"),
              ("Depends on", r"^- \*\*Depends on:\*\*"),
              ("Exit or Gate criteria", r"^- \*\*(?:Exit criteria|Gate G\d criteria)")]
    for n, (title, body) in sorted(blocks.items()):
        miss = [name for name, rx in labels if not re.search(rx, body, re.M)]
        tags = [re.search(r"^- \*\*V%d (?:static|dynamic|independent) \[(\w+)\]:\*\*" % k, body, re.M)
                for k in (1, 2, 3)]
        miss += ["V%d" % (k + 1) for k, t in enumerate(tags) if not t]
        r.ok(not miss, "Step %d has all labelled bullets%s" % (n, " (missing: %s)" % ", ".join(miss) if miss else ""))
        if all(tags):
            t1, t2, t3 = (t.group(1) for t in tags)
            r.ok(t1 == "SBX" and t2 in V2_TAGS and t3 in V3_TAGS,
                 "Step %d verification tags: V1 [%s] (must be SBX), V2 [%s], V3 [%s] (HW or REV)" % (n, t1, t2, t3))
        dep = re.search(r"^- \*\*Depends on:\*\*(.*)$", body, re.M)
        if dep:
            ds = [int(x) for x in re.findall(r"\b(\d+)\b", dep.group(1))]
            good = ("none" in dep.group(1).lower()) if n == 0 else (ds and all(d < n for d in ds))
            r.ok(good, "Step %d depends only on lower steps (%s)" % (n, dep.group(1).strip()[:50]))
    # step table in section 5
    sec5 = text[text.index("## 5. Roadmap"):text.index("### Step 0")]
    rows = re.findall(r"^\| (\d+) \| (.+?) \| (.+?) \|$", sec5, re.M)
    r.ok([int(x[0]) for x in rows] == nums, "the step table in section 5 lists exactly the step headings")
    r.ok(all(x[2].strip() == "OPEN" for x in rows if x[0] != "0") and rows and rows[0][2].startswith("DONE when"),
         "no step except Step 0 is marked as anything but OPEN, and Step 0 is conditional")
    # gates
    gates = re.findall(r"^\| G(\d) \| Step (\d+) \|", text, re.M)
    r.ok([g[0] for g in gates] == [str(i + 1) for i in range(len(gates))] and len(gates) >= 3,
         "gates G1..G%d are numbered in order" % len(gates))
    for g, s in gates:
        r.ok(int(s) in blocks and ("Gate G%s" % g) in blocks[int(s)][0],
             "Gate G%s sits after Step %s and that step heading says so" % (g, s))
    deps = {}
    for n, (_, body) in blocks.items():
        dm = re.search(r"^- \*\*Depends on:\*\*(.*)$", body, re.M)
        deps[n] = {int(x) for x in re.findall(r"\b(\d+)\b", dm.group(1))} if dm and n else set()

    def closure(n, seen=None):
        seen = set() if seen is None else seen
        for d in deps.get(n, ()):
            if d not in seen:
                seen.add(d)
                closure(d, seen)
        return seen

    for n in sorted(blocks):
        if n >= 11:
            need = {int(s) for _, s in gates if int(s) < n}
            r.ok(need <= closure(n),
                 "Step %d depends, directly or through other steps, on every gate step before it (%s)" % (n, sorted(need)))
    # ids
    for prefix, name in (("R", "requirement"), ("D", "decision"), ("K", "risk")):
        ids = [int(x) for x in re.findall(r"^\| %s(\d+)[ |]" % prefix, text, re.M)]
        r.ok(ids and ids == list(range(1, len(ids) + 1)),
             "%s ids %s1..%s%d are contiguous and unique" % (name, prefix, prefix, len(ids)))
    # tables
    bad, lines, i = [], text.splitlines(), 0
    while i < len(lines):
        if lines[i].startswith("|"):
            j = i
            while j < len(lines) and lines[j].startswith("|"):
                j += 1
            cols = {len(re.split(r"(?<!\\)\|", ln.strip())) - 2 for ln in lines[i:j]}
            if len(cols) != 1:
                bad.append(i + 1)
            i = j
        else:
            i += 1
    r.ok(not bad, "every table row has as many cells as its header (bad tables start at lines %s)" % bad)
    return blocks


# --------------------------------------------------------------------------- B
def classify(tok):
    m = re.match(r"^(template|cpc|pcw|ts2068|main|dist):(.+)$", tok)
    prefix, tok = (m.group(1), m.group(2)) if m else (None, tok)
    if not re.fullmatch(r"[A-Za-z0-9_.+/-]+", tok) or tok.startswith("/"):
        return None
    leaf = tok.rstrip("/").rsplit("/", 1)[-1]
    ext = leaf.rsplit(".", 1)[-1].lower() if "." in leaf else ""
    if "/" in tok or ext in KNOWN_EXT or leaf == ".gitmodules":
        return prefix, tok
    return None


def check_paths(text, repo, clones, r):
    r.section("B. paths named in backticks")
    names = set(git(repo, "ls-files", "--cached", "--others", "--exclude-standard").stdout.splitlines())
    leaves = {n.rsplit("/", 1)[-1] for n in names}
    dirs = {"/".join(n.split("/")[:k]) for n in names for k in range(1, n.count("/") + 1)}
    mentions, declared = [], set()
    for ln_no, line in enumerate(text.splitlines(), 1):
        for part in re.split(r";|(?<!\\)\|", line):
            is_new = bool(re.search(r"\(\s*(?:all\s+)?new\b", part))
            for span in re.findall(r"`([^`\n]+)`", part):
                c = classify(span)
                if c:
                    mentions.append((ln_no, c[0], c[1], span))
                    if is_new:
                        declared.add(c[1].rstrip("/"))
    declared_leaves = {d.rsplit("/", 1)[-1] for d in declared}
    miss, new_ok, skipped, other = [], 0, 0, 0
    for ln_no, prefix, tok, span in mentions:
        if tok in PROJECT_DOCS or tok in EXTERNAL or tok.startswith(OWNERS):
            other += 1
            continue
        if not prefix and (tok == "template/" or tok.startswith("template/")):
            prefix, tok = "template", tok[len("template/"):]          # the future submodule
        if prefix in NO_CLONE_PREFIXES or (prefix and prefix not in clones):
            skipped += 1
            continue
        if prefix:
            found = os.path.exists(os.path.join(clones[prefix], tok.rstrip("/")))
        elif "/" in tok:
            found = tok.rstrip("/") in names or tok.rstrip("/") in dirs
        else:
            found = tok in names or tok in leaves
        if found:
            continue
        if tok.rstrip("/") in declared or tok.rsplit("/", 1)[-1] in declared_leaves:
            new_ok += 1
        else:
            miss.append("line %d: %s" % (ln_no, span))
    r.ok(not miss, "%d path references checked: %d declared (new) and not yet there, %d in clones not available, "
         "%d project docs, owner/repo names or external files; missing: %s"
         % (len(mentions), new_ok, skipped, other, miss or "none"))
    return declared


# --------------------------------------------------------------------------- C
def check_baseline(text, repo, rev, r):
    r.section("C. facts about the baseline commit %s" % rev)
    r.ok(git(repo, "rev-parse", "--verify", rev + "^{commit}", check=False).returncode == 0
         and is_ancestor(repo, rev), "baseline %s exists and is an ancestor of HEAD" % rev)

    def show(rel):
        return git(repo, "show", "%s:%s" % (rev, rel)).stdout

    subj = git(repo, "log", "--format=%h %s", "-n", "3", rev).stdout.splitlines()
    r.ok(subj[0].endswith("Add RTG hardware blitter (#307)") and any("6ad3f7a Release 20261205" in s for s in subj)
         and any("7f34ec6 Clean core-local Quartus compiler warnings (#306)" in s for s in subj),
         "baseline history: #307 blitter on top of the 20261205 release and #306 (as the roadmap says)")
    r.ok(is_ancestor(repo, "7a138eb") and git(repo, "merge-base", "--is-ancestor", "7a138eb", rev,
                                               check=False).returncode == 0,
         "7a138eb (the commit the memory-map doc reviewed) is an ancestor of the baseline")
    chain = [git(repo, "rev-parse", "--short", rev + sfx, check=False).stdout.strip() for sfx in ("^", "^^", "^^^")]
    r.ok(chain == ["6ad3f7a", "7f34ec6", "7a138eb"]
         and git(repo, "rev-parse", "--verify", "-q", rev + "^2", check=False).returncode != 0
         and git(repo, "rev-list", "--count", "7a138eb.." + rev).stdout.strip() == "3"
         and "three commits newer" in text,
         "history: the baseline's linear ancestors are 6ad3f7a, 7f34ec6, 7a138eb and it is three commits newer than 7a138eb")
    sb = show("rtl/minimig_sram_bridge.v")
    r.ok("output [22:1] address" in sb and "{4'b111_1, address_in[18]}" in sb and "5'b111_11" in sb,
         "rtl/minimig_sram_bridge.v: 22-bit word address (8 MB window) and the Kickstart banks at address[22:18] = 1111x")
    pll = show("rtl/pll/pll_0002.v")

    def pint(name):
        return int(re.search(r"\.%s\((\d+)\)" % name, pll).group(1))

    m_cnt = pint("m_cnt_hi_div") + pint("m_cnt_lo_div")
    c0 = pint("c_cnt_hi_div0") + pint("c_cnt_lo_div0")
    c1 = pint("c_cnt_hi_div1") + pint("c_cnt_lo_div1")
    k_pal = int(re.search(r'\.pll_fractional_division\("(\d+)"\)', pll).group(1))
    kk = re.search(r"cfg_data <= ntsc_r \? (\d+) : (\d+);", show("Minimig.sv"))
    k_ntsc, k_pal2 = int(kk.group(1)), int(kk.group(2))

    def fpll(k, c):
        return 50.0 * (m_cnt + k / 2.0 ** 32) / c

    r.ok(m_cnt == 9 and (c0, c1) == (4, 16) and k_pal == k_pal2 == 343817200 and k_ntsc == 702807747
         and "n_cnt_bypass_en(\"true\")" in pll.replace(" ", "") and pint("pll_vco_div") == 2
         and abs(fpll(k_pal, c0) - 113.500640) < 1e-6 and abs(fpll(k_pal, c1) - 28.375160) < 1e-6
         and abs(fpll(k_ntsc, c1) - 28.636364) / 28.636364 < 1e-6
         and abs(fpll(k_pal, 1) - 454.002559) < 1e-6 and "28.636360" in text and "454.002559" in text,
         "DE10 PLL: M = 9, C0 = 4, C1 = 16, vco_div 2 give 113.500640 / 28.375160 MHz (PAL) and 28.636360 MHz (NTSC), as Step 2 and B.2 say")
    mn = show("Minimig.sv")
    cs = re.search(r"localparam CONF_STR = \{(.*?)\n\};", mn, re.S).group(1)
    items = re.findall(r'"([^"]*)"', cs)
    r.ok(sorted({i[0] for i in items if i}) == ["-", "I", "J", "M", "V", "j"]
         and "UART115200:230400,MIDI" in cs
         and ".status_menumask({mister_floppy_status, mt32_cfg, mt32_available})" in mn
         and "assign VGA_SCALER   = FB_EN;" in mn,
         "Minimig.sv: CONF_STR has only name/UART, joystick, separator, info and version lines (no H/h flags, no memory, "
         "video or SNAC entries); status_menumask carries floppy and MT32-pi bits; VGA_SCALER = FB_EN (D6, Step 10)")
    cw = show("rtl/cpu_wrapper.v")
    r.ok(".fastramcfg   (memcfg[6:4]" in mn and ".rtg_base     (FB_BASE" in mn
         and "ac_memcard  <= (cpucfg[1] & ~ec020) ? fastramcfg : fastramcfg[2] ? 3'd3 : {1'b0, fastramcfg[1:0]};" in cw
         and "//256MB chunk" in cw and "//128MB chunk" in cw
         and "ac_memcard <= {ac_memcard[0], ac_memcard[0], 1'b0};" in cw
         and "t_memory_config" in show("rtl/userio.v") and "assign memcfg = {memory_config[7],memory_config[5:0]};" in show("rtl/minimig.v"),
         "Step 8: fastramcfg = memcfg[6:4] decodes as code 4 = 256 MB, 5 = 256 + 128 MB, 6 = 128 MB; memcfg comes from userio (HPS); FB_BASE comes from rtg_base")
    r.ok("assign USER_OUT = |snac_port ? 7'h7F" in mn and mn.count("|snac_port ? 7'h7F : USER_IN") == 2
         and "assign {SD_SCK, SD_MOSI, SD_CS} = 'Z;" in mn and ".sd_cs        (SDRAM_nCS       )" in mn
         and "sdram_sz" not in mn and "sdram_sz <= io_din" in show("sys/hps_io.sv"),
         "Step 10: SNAC/user-port logic and SD/SDRAM ports as described; the core does not read hps_io's sdram_sz")
    cited = [("Minimig.sv", 21, "localparam CONF_STR = {"), ("Minimig.sv", 41, "};"),
             ("Minimig.sv", 79, ".status_menumask("), ("Minimig.sv", 157, "assign VGA_SCALER   = FB_EN;"),
             ("Minimig.sv", 390, ".fastramcfg   (memcfg[6:4]"), ("Minimig.sv", 785, ".rtg_base     (FB_BASE"),
             ("Minimig.sv", 936, "assign USER_OUT = |snac_port"), ("Minimig.sv", 942, "wire [15:0] snac_joy"),
             ("Minimig.sv", 946, "wire [15:0] joy1_in"), ("Minimig.sv", 1119, "|snac_port ? 7'h7F : USER_IN"),
             ("Minimig.sv", 1419, "|snac_port ? 7'h7F : USER_IN"), ("sys/hps_io.sv", 582, "sdram_sz <= io_din")]
    bad = []
    for f, n, snip in cited:
        ls = show(f).splitlines()
        if not (n <= len(ls) and snip in ls[n - 1]):
            bad.append("%s:%d" % (f, n))
    r.ok(not bad and "`Minimig.sv:21-41`" in text,
         "the file:line citations added in the review fixes point at the quoted code%s" % (" (wrong: %s)" % ", ".join(bad) if bad else ""))
    cited2 = [("rtl/cpu_wrapper.v", 778, "128MB or 256MB"), ("rtl/cpu_wrapper.v", 853, "else if(ac_memcard[2]) begin"),
              ("rtl/cpu_wrapper.v", 858, "ac_memcard <= {ac_memcard[0], ac_memcard[0], 1'b0};"),
              ("rtl/cpu_wrapper.v", 863, "ac_memcard <= 0;"), ("rtl/userio.v", 508, "t_memory_config <= IO_DIN"),
              ("rtl/userio.v", 513, "{snac_af, snac_port, user_port_mode} = IO_DIN"),
              ("Minimig.sv", 1437, "last_userport_mode <="), ("Minimig.sv", 1438, "userport_change_reset <= 1"),
              ("Minimig.sv", 942, "wire [15:0] snac_joy = {10'd0, ~USER_IN[6]"),
              ("Minimig.sv", 1119, ".USER_IN      			(|snac_port ? 7'h7F : USER_IN)"),
              ("Minimig.sv", 1419, ".USER_IN(|snac_port ? 7'h7F : USER_IN)"), ("Minimig.sv", 949, "minimig minimig"),
              ("rtl/cpu_wrapper.v", 812, "ac_memcard  <= (cpucfg[1] & ~ec020) ? fastramcfg : fastramcfg[2] ? 3'd3")]
    bad2 = []
    for f, n, snip in cited2:
        ls = show(f).splitlines()
        if not (n <= len(ls) and snip in ls[n - 1]):
            bad2.append("%s:%d" % (f, n))
    uin = [i + 1 for i, l in enumerate(mn.splitlines()) if "USER_IN" in l]
    r.ok(not bad2 and uin == [942, 1119, 1419]
         and all(s in text for s in ("`:778` and `:853-863`", "`:508`", "`:513`", "`Minimig.sv:1437-1438`", "the SNAC joystick at `:942`", "for `minimig` at `:1119` and for `mt32pi` at `:1419`", "`:812`) act as")),
         "Steps 8 and 10 and D6: the Fast RAM card codes, the userio writes, the three USER_IN uses (lines %s) and the user-port reset are where the roadmap cites them%s"
         % (", ".join(map(str, uin)), " (wrong: %s)" % ", ".join(bad2) if bad2 else ""))
    q13 = show("Minimig_Q13.qsf")
    r.ok("SEED 1" in q13 and "PLACEMENT_EFFORT_MULTIPLIER 2.0" in q13 and "SEED 24" in show("Minimig.qsf")
         and "PLACEMENT_EFFORT_MULTIPLIER 8.0" in show("Minimig.qsf") and "Minimig_Q13.qsf" in text,
         "Minimig_Q13.qsf (SEED 1, effort 2.0) exists next to Minimig.qsf (SEED 24, effort 8.0) and the roadmap names it")
    r.ok(re.search(r"localparam \[28:0\] RTG_DDR_WORD_BASE = 29'h04e00000;", show("rtl/rtg_blit.v"))
         and "localparam DDR3_BASE = 29'h03FE0000;" in show("rtl/A2065/a2065_ddr3_mailbox.v")
         and "parameter [9:0] DS_BASE = 10'h09E" in show("rtl/drive_sounds.v")
         and "{3'b001, ra_next}" in show("rtl/ddram_ctrl.v"),
         "Step 8: the four DE10 DDR3 constants are a localparam, a localparam, a module parameter and a literal prefix, as described")
    q = show("Minimig.qsf")
    r.ok(re.search(r"-name TOP_LEVEL_ENTITY sys_top\s*$", q, re.M), "Minimig.qsf: TOP_LEVEL_ENTITY sys_top")
    r.ok('"17.0.2 Standard Edition"' in q, "Minimig.qsf: Quartus 17.0.2")
    r.ok("-name SEED 24" in q and "PLACEMENT_EFFORT_MULTIPLIER 8.0" in q, "Minimig.qsf: SEED 24, placement effort 8.0")
    r.ok('"MISTER_FB=1"' in q and '"MISTER_FB_PALETTE=1"' in q and "source sys/sys.tcl" in q,
         "Minimig.qsf: MISTER_FB macros and source sys/sys.tcl")
    sv = show("Minimig.sv")
    m = re.search(r"^pll pll\s*\((.*?)\);", sv, re.S | re.M)
    r.ok(m and set(re.findall(r"\.outclk_(\d+)", m.group(1))) == {"0", "1"}
         and ".outclk_0(clk_114)" in m.group(1) and ".outclk_1(clk_sys)" in m.group(1),
         "Minimig.sv: the PLL has exactly two outputs, clk_114 and clk_sys")
    r.ok(not re.search(r"\bLFB_|\bCLK_100M\b|\bclk_50m\b", sv), "Minimig.sv: no LFB_*, CLK_100M or clk_50m")
    r.ok("343817200" in sv and "702807747" in sv, "Minimig.sv: pll_cfg fractional constants (PAL 343817200, NTSC 702807747)")
    r.ok(re.search(r"assign\s+VGA_SCALER\s*=\s*FB_EN\s*;", sv) and re.search(r"\.rtg_base\s*\(\s*FB_BASE\s*\)", sv),
         "Minimig.sv: VGA_SCALER = FB_EN and the RTG block drives FB_BASE")
    arb = re.search(r"^chipdma_arb chipdma_arb\s*\((.*?)\n\);", sv, re.S | re.M)
    r.ok(arb and "arb_chip_addr" in arb.group(1) and "dma_ddr_addr" in arb.group(1) and "z3ram_base0" in arb.group(1),
         "Minimig.sv: chipdma_arb outputs arb_chip_* (to sdram_ctrl) and dma_ddr_* (to DDR3) and decodes Zorro RAM")
    sdc = show("Minimig.sdc")
    r.ok(sdc.count("emu|") == 52 and sum("emu|" in l for l in sdc.splitlines()) == 29 and "sys_top|" not in sdc,
         "Minimig.sdc: 52 `emu|` paths on 29 lines and no `sys_top|`")
    counts = [int(x) for x in re.findall(r"(\d+) `emu\\?\|` paths", text)]
    r.ok(counts and all(c == sdc.count("emu|") for c in counts),
         "roadmap text: the `emu|` path counts it quotes %s equal the file's %d" % (counts, sdc.count("emu|")))
    m = re.search(r"RTG_DDR_WORD_BASE = 29'h([0-9a-f]{8})`, byte `0x([0-9A-F]{8})`", text)
    r.ok(m and (int(m.group(1), 16) << 3) == int(m.group(2), 16) and "RTG_DDR_WORD_BASE = 29'h" + m.group(1) in show("rtl/rtg_blit.v"),
         "roadmap text: the RTG blitter's word base and its byte address agree and match rtl/rtg_blit.v")
    d = git(repo, "log", "-3", "--format=%ad", "--date=short", rev).stdout.split()
    r.ok("3 commits in 2 days" not in text or (datetime.date.fromisoformat(d[0]) - datetime.date.fromisoformat(d[-1])).days <= 1,
         "roadmap text: the three newest baseline commits span at most two days (%s .. %s)" % (d[-1], d[0]))
    pll = show("rtl/pll/pll_0002.v")
    r.ok('"113.500640 MHz"' in pll and '"28.375160 MHz"' in pll and '"50.0 MHz"' in pll,
         "rtl/pll/pll_0002.v: 50 MHz in, 113.500640 and 28.375160 MHz out")
    sc = show("rtl/sdram_ctrl.v")
    r.ok(re.search(r"^\s*9:\s*chipRD\s*<=", sc, re.M) and re.search(r"^\s*11:\s*begin\s*\n\s*chip48_1", sc, re.M)
         and re.search(r"^\s*13:\s*chip48_2", sc, re.M) and re.search(r"^\s*15:\s*chip48_3", sc, re.M)
         and re.search(r"if\(a_rd2\)\s*chipRD2", sc) and re.search(r"7,\s*9,\s*11,\s*13:\s*cache_fill\s*<=\s*1", sc),
         "rtl/sdram_ctrl.v: chip data captured in states 9/11/13/15, chipRD2 in 11, CPU line fills in 7/9/11/13")
    hdr = re.search(r"^module sdram_ctrl\s*\((.*?)\);", sc, re.S | re.M).group(1)
    ports = {}
    for ln in hdr.splitlines():
        pm = re.match(r"\s*(?:input|output|inout)\b\s*(?:reg\s+)?(\[[^\]]+\])?\s*(\w+)\s*,?\s*(?://.*)?$", ln)
        if pm and not pm.group(2).startswith("sd_"):
            ports[pm.group(2)] = (pm.group(1) or "").replace(" ", "")
    c1 = re.search(r"^### C\.1.*?\n(.*?)^###", text, re.S | re.M).group(1)
    mine = {}
    for span in re.findall(r"`([^`\n]+)`", c1):
        sm = re.fullmatch(r"(\w+)(\[[^\]]*\])?", span)
        if sm and not sm.group(1).startswith("sd_"):
            mine[sm.group(1)] = sm.group(2) or ""
    r.ok(ports and mine == ports, "Appendix C.1 lists exactly the non-SDRAM ports of sdram_ctrl with their widths (%d ports%s)"
         % (len(ports), "" if mine == ports else "; differences: %s" % sorted(set(mine.items()) ^ set(ports.items()))))
    r.ok("{3'b001, ra_next}" in show("rtl/ddram_ctrl.v"), "rtl/ddram_ctrl.v: DDR3 addresses are prefixed 3'b001")
    rt = show("rtl/sim/system/run_tests.sh")
    r.ok("ALL PASSED" in rt and "t_ar" in rt and "t_hrt" in rt and "for cpu in 0 3" in rt and "--ms 300" in rt,
         "rtl/sim/system/run_tests.sh: t_ar and t_hrt on CPU 0 and 3, 300 ms each, ends with ALL PASSED")
    rc, out = run_script("ddr_map_check.py", "--quiet", "--rev", rev, "--repo", repo)
    r.ok(rc == 0 and "OK: 0 failed check(s)" in out, "ddr_map_check.py --rev %s passes (DE10 constants, hazard table, proposed map)" % rev)


# --------------------------------------------------------------------------- D
def check_clones(clones, r, text):
    r.section("D. facts about the other repositories")

    def rd(name, rel):
        with open(os.path.join(clones[name], rel), encoding="utf-8", errors="replace") as f:
            return f.read()

    for name, pin in PINS.items():
        if name not in clones:
            r.skip("%s: clone not found on this machine" % name)
            continue
        d = clones[name]
        r.ok(is_ancestor(d, pin), "%s: pinned commit %s is in the clone's history" % (name, pin))
    if "template" in clones:
        t = rd("template", "Template_ch96.qsf")
        r.ok(re.search(r"TOP_LEVEL_ENTITY ch96_top", t), "template: Template_ch96.qsf top entity is ch96_top")
        r.ok(re.search(r"-name DEVICE 5CSEBA6U19I7\s*$", t, re.M), "template: Template_ch96.qsf device is 5CSEBA6U19I7 (no N suffix)")
        r.ok("SDC_FILE Template_ch96.sdc" in t and "sys_top.sdc" not in rd("template", "sys/sys.qip")
             and os.path.exists(os.path.join(clones["template"], "sys/sys_top.sdc")),
             "template: its qsf names Template_ch96.sdc, sys/sys.qip does not list sys_top.sdc, the file is still in the tree")
        ps = rd("template", "sys/psram/psram.sv")
        r.ok(all(s in ps for s in ("frame_go(RD2, 18,", "frame_go(RD2, 20,", "frame_go(WR2, 10,", "frame_go(WR2, 12,",
                                   "drain = 2 + cap_sel[2:1]", "drain = DRAIN;"))
             and "DRAIN(=5)" in ps and "1..3 cycles longer" in ps,
             "template: psram.sv frames (read 18/20, write 10/12 clocks), drain 5 or 2 + cap_sel/2, CE# held 1..3 cycles longer")
        rdx = re.search(r"function automatic integer rd_ext.*?endfunction", ps, re.S).group(0)
        ext = {}
        for m in re.finditer(r"3'd(\d), 3'd(\d):\s+rd_ext = (\d+);", rdx):
            ext[int(m.group(1))] = ext[int(m.group(2))] = int(m.group(3))
        dflt = int(re.search(r"default:\s+rd_ext = (\d+);", rdx).group(1))
        rd_ext = [ext.get(c, dflt) for c in range(8)]
        pl = ps.splitlines()
        f5, f7 = 5 * 28.375160, 7 * 28.375160
        # frame path: len + rd_ext + drain (drain 5 at LEAN 0, 2 + c/2 otherwise); early path at LEAN 2: fire depth 1 + c/2
        grow_ready0 = rd_ext[7] - rd_ext[0]
        grow_ready12 = (rd_ext[7] + (7 >> 1)) - (rd_ext[0] + (0 >> 1))
        grow_early = (1 + (7 >> 1)) - (1 + (0 >> 1))
        r.ok(rd_ext == [0, 0, 1, 1, 2, 2, 3, 3] and "function automatic integer rd_ext" in pl[259]
             and "default:    rd_ext = 3;" in pl[264]
             and "ce_m1   = len - 1 + (is_rd(op) ? rd_ext(cap_sel) : 0);" in pl[488] and "drain = DRAIN;" in pl[493]
             and "drain = 2 + cap_sel[2:1];" in pl[491]
             and "early byte result: qvalid pulses" in pl[73] and "output qvalid," in pl[76]
             and "every fire depth is one" in pl[117] and "stage shorter: 1 + c/2." in pl[118]
             and "dsel    <= (LEAN != 0) ? cap_sel[2:1] : 2'd3;" in pl[499]
             and "assign qvalid = cap_en_fire & (nidx == 2'd1) & ~fword & (fop == RD2);" in pl[515]
             and (grow_early, grow_ready0, grow_ready12) == (3, 3, 6)
             and round(3e3 / f5) == 21 and round(3e3 / f7) == 15 and round(1e3 / f5, 2) == 7.05 and round(1e3 / f7, 2) == 5.03
             and all(s_ in text for s_ in ("`psram.sv:260-266`", "`:489-494`", "`psram.sv:74-77`", "`psram.sv:117-119` and `:500`",
                                           "`cpc:rtl/ram_bridge.sv:86-91` and `:709-712`", "(21 ns at 5x, 15 ns at 7x)",
                                           "3 clocks later at `LEAN` 0 and 6 clocks later at `LEAN` 1 and 2",
                                           "(7.05 ns at 5x, 5.03 ns at 7x)", "`psram_latency.csv`"))
             and set(re.findall(r"psram_lat\w*\.csv", text)) == {"psram_latency.csv"},
             "template: psram.sv latency grows with cap_sel as Appendix B and Step 3 V2 say (rd_ext %s; ready +%d clocks at LEAN 0 and +%d at LEAN 1/2, early result +%d at LEAN 2, "
             "from cap_sel 0-1 to 6-7; 21 / 15 ns at 5x / 7x)" % (rd_ext, grow_ready0, grow_ready12, grow_early))
        r.ok(".USER_IO()" in rd("template", "sys/ch96_top.sv").splitlines()[134] and "`template:sys/ch96_top.sv:135`" in text,
             "template: ch96_top.sv leaves USER_IO unconnected at line 135, as Step 10 says")
        r.ok("1/8 of the VCO period" in rd("template", "sys/psram/psram_dps.sv")
             and re.search(r"\.pll_vco_div\(2\)", rd("template", "sys/pll_hdmi/pll_hdmi_0002.v")),
             "template: psram_dps.sv steps 1/8 of the VCO period; pll_hdmi_0002.v has pll_vco_div 2")
        p = rd("template", "sys/psram/psram.sv")
        r.ok(re.search(r"parameter integer DRAIN\s*=\s*5\b", p) and re.search(r"parameter integer LEAN\s*=\s*0\b", p),
             "template: psram.sv DRAIN = 5 and LEAN = 0 by default")
        r.ok("BOTH chips read clean" in rd("template", "sys/psram/psram_cal3.sv"),
             "template: psram_cal3 looks for the eye where both chips read clean")
        r.ok('psram_place "sys_top:sys_top|emu:emu|psram:psram1"' in rd("template", "sys/psram/psram_place.tcl"),
             "template: psram_place example path starts at sys_top:sys_top (root is ch96_top)")
        rm = rd("template", "sys/psram/README.md")
        r.ok("from 192 to 176 MHz" in rm and "<= 144 MHz" in rm and "1.2-1.3 ns" in rm and "4 x Fvco / Fout" in rm
             and "`pp`, `pn`, `ce_q`, `sio_q` or `oe_q`" in rm,
             "template: PSRAM README numbers quoted in the roadmap (192/176 MHz, 144 MHz, 1.2-1.3 ns, S formula, register names)")
        rd_ = rd("template", "Readme.md")
        r.ok("raetro/quartus:17.0" in rd_ and "negative setup slack" in rd_, "template: Readme names raetro/quartus:17.0 and the slack gate")
        wf = rd("template", ".github/workflows/ch96-core.yml")
        r.ok(all(re.search(r"^\s+%s:\s*$" % k, wf, re.M) for k in ("revision", "core", "upstream", "upstream_branch", "branch")),
             "template: reusable workflow has the inputs revision, core, branch, upstream, upstream_branch")
        r.ok(rd("template", "sys/hps_ch96.tcl").count("-entity sys_top") == 3, "template: hps_ch96.tcl has three -entity sys_top lines")
        r.ok("RAMBASE(32'h1E800000)" in rd("template", "sys/sys_top.v"), "template: sys_top.v scaler RAMBASE is 32'h1E800000")
        ep = rd("template", "sys/emu_ports.vh")
        r.ok("LFB_" not in ep and "CLK_100M" in ep and "PSRAM2_SCLK" in ep, "template: emu_ports.vh has no LFB_*, adds CLK_100M and the PSRAM ports")
    if "cpc" in clones:
        q = rd("cpc", "Amstrad_ch96.qsf")
        r.ok("TOP_LEVEL_ENTITY ch96_top" in q and 'MISTER_CHAMELEON96=1' in q and "template/sys/psram/psram.qip" in q,
             "cpc: Amstrad_ch96.qsf uses ch96_top, MISTER_CHAMELEON96=1 and template psram.qip")
        b = rd("cpc", "rtl/ram_bridge.sv")
        r.ok(re.search(r"parameter integer FAST_PATH\s*=\s*1\b", b) and re.search(r"parameter integer LEAN\s*=\s*2\b", b),
             "cpc: ram_bridge.sv FAST_PATH = 1, LEAN = 2")
        bl = b.splitlines()
        r.ok("FAST_PATH: (1) a host op" in bl[85] and "(2) a byte read's result goes to ram_dout" in bl[87]
             and "(controller qvalid)" in bl[88] and "parameter integer FAST_PATH" in bl[90]
             and "FAST_PATH != 0) & p1_qvalid" in bl[708] and "ram_dout <= p1_qbyte;" in bl[709],
             "cpc: ram_bridge.sv FAST_PATH takes a byte read's result from the controller's early qvalid (lines 86-91, 709-712)")
        w = rd("cpc", ".github/workflows/ch96.yaml")
        r.ok("revision: Amstrad_ch96" in w and "core: Amstrad" in w and "ch96-core.yml" in w, "cpc: workflow calls the template workflow with revision and core")
        s = rd("cpc", "Amstrad_ch96.sdc")
        r.ok("h2f_user1_clk" in s and "sampled at" in s and "128 MHz" in s, "cpc: SDC derives clocks from h2f_user1_clk, PSRAM side at 128 MHz")
        mc = re.findall(r"set_multicycle_path (-setup 2|-hold 1) -from \[get_clocks \{[^}]*counter\[0\][^}]*\}\] "
                        r"-to \[get_clocks \{[^}]*counter\[1\]", s)
        r.ok(sorted(mc) == ["-hold 1", "-setup 2"] and "cpuside memory strobes are level-held" in s
             and "set_false_path -to [get_registers {*ram_bridge|clk_det}]" in s,
             "cpc: SDC has setup-2/hold-1 multicycles from counter[0] to counter[1] for level-held CPU-side strobes and the clk_det false path")
    if "pcw" in clones:
        hits = []
        for dp, dn, fn in os.walk(clones["pcw"]):
            dn[:] = [x for x in dn if x != ".git"]
            for f in fn:
                path = os.path.join(dp, f)
                try:
                    if re.search(rb"psram", open(path, "rb").read(), re.I):
                        hits.append(os.path.relpath(path, clones["pcw"]))
                except OSError:
                    pass
        r.ok(hits and all(h.startswith("sys" + os.sep) for h in hits),
             "pcw: 'psram' appears only under sys/ (framework), not in the core RTL (%s)" % sorted(hits))
        r.ok(re.search(r"SDRAM_nCS\}\s*=\s*'Z", rd("pcw", "PCW.sv")), "pcw: PCW.sv ties the SDRAM pins to Z")
        r.ok("TOP_LEVEL_ENTITY ch96_top" in rd("pcw", "PCW_ch96.qsf"), "pcw: PCW_ch96.qsf top entity is ch96_top")
    if "ts2068" in clones:
        r.ok("TOP_LEVEL_ENTITY ch96_top" in rd("ts2068", "TS2068_ch96.qsf") and os.path.exists(os.path.join(clones["ts2068"], "TS2068.qsf")),
             "ts2068: TS2068_ch96.qsf (ch96_top) sits next to the DE10 TS2068.qsf")
        url = git(clones["ts2068"], "remote", "get-url", "origin").stdout.strip()
        r.ok("Maverick-Shark/TS2068_MiSTer" in url, "ts2068: origin is Maverick-Shark/TS2068_MiSTer")


# --------------------------------------------------------------------------- E
def num(s):
    return int(s.replace("+", ""))


def check_appendices(text, repo, rev, r):
    r.section("E. appendices against the helper scripts")
    rc, out = run_script("psram_budget.py", "--check")
    r.ok(rc == 0, "psram_budget.py --check passes (numbers quoted from the project doc)")
    rc, out = run_script("psram_budget.py")
    bare, sec2 = {}, None
    for ln in out.splitlines():
        m = re.match(r"### (CPU|Chipset|AGA)\b", ln)
        if m:
            sec2 = m.group(1)
        m = re.match(r"\| ideal \| (lockstep|single) \| (\d+) \|", ln)
        if m and sec2:
            bare[(sec2, m.group(1))] = int(m.group(2))
    r.ok(bare.get(("CPU", "lockstep")) == 16 and bare.get(("AGA", "lockstep")) == 22
         and bare.get(("CPU", "single")) == 18 and bare.get(("AGA", "single")) == 30
         and "so the bare frames are 16 and 22 clocks for the 16-bit and 64-bit reads in lockstep and 18 and 30 on one chip" in text,
         "Appendix B: the bare frame sizes quoted (16 and 22 in lockstep, 18 and 30 on one chip) are the script's ideal rows")
    sect, table = None, {}
    for ln in out.splitlines():
        m = re.match(r"### (CPU|Chipset|AGA)\b.* - data needed at ([\d.]+) ns", ln)
        if m:
            sect = m.group(1)
            table[("deadline", sect)] = round(float(m.group(2)))
            continue
        m = re.match(r"\| (ideal|lean|v3) \| (lockstep|single) \| \d+ \| " + r" \| ".join([r"(\d+) ns \(([+-]\d+)\)"] * 4) + r" \|", ln)
        if m and sect:
            g = m.groups()
            table[(sect, g[0], g[1])] = [(int(g[2 + 2 * k]), num(g[3 + 2 * k])) for k in range(4)]
    # B.1 rows
    rows = re.findall(r"^\| (CPU|Chipset|AGA) \d\d-bit [a-z]+, (lockstep|one chip), (ideal|lean|v3) \| (\d+) ns \| ([+-]?\d+) \| ([+-]?\d+) \| ([+-]?\d+) \|$",
                      text, re.M)
    good = bool(rows)
    for s, chips, ctl, dl, a, b, c in rows:
        t = table.get((s, ctl, "single" if chips == "one chip" else "lockstep"))
        good &= bool(t) and table[("deadline", s)] == int(dl) and [x[1] for x in t[:3]] == [num(a), num(b), num(c)]
    r.ok(good and len(rows) >= 6, "Appendix B.1: all %d margin rows equal the script's table (and the deadlines)" % len(rows))
    # B.2 rows
    plans = re.findall(r"^\| (\d) \| ([\d.]+) \| \d+ \| \d+ \| \d+ \| [\d.]+ \| \d+ \| \d+ \|$", out, re.M)
    sp = {tuple(x) for x in re.findall(r"^\| (\d) \| ([\d.]+) \| (\d+) \| (\d+) \| (\d+) \| [\d.]+ \| (\d+) \| (\d+) \|$", out, re.M)}
    mp = {(a, b, c, d, e, f, g) for a, b, c, d, e, f, g in re.findall(
        r"^\| (\d) \| ([\d.]+) \| (\d+) / (\d+) / (\d+) \| (\d+) ps \| (\d+) \|$", text, re.M)}
    r.ok(sp and mp == sp and plans, "Appendix B.2: the %d PLL plans equal the script's table" % len(sp))
    # prose numbers
    lean = {s: table[(s, "lean", "lockstep")] for s in ("CPU", "Chipset", "AGA")}
    m = re.search(r"\(0 ns\) and the CPU read misses by (\d+) ns; 6x gives \+(\d+) ns on the chipset read and \+(\d+) ns "
                  r"on the AGA fetch but still misses the CPU read by (\d+) ns", text)
    r.ok(m and lean["Chipset"][0][1] == 0 and [-lean["CPU"][0][1], lean["Chipset"][1][1], lean["AGA"][1][1], -lean["CPU"][1][1]]
         == [int(x) for x in m.groups()], "Appendix B reading paragraph: the lean-lockstep numbers match the script")
    m = re.search(r"misses the chipset read by (\d+) ns, and even an ideal one misses the CPU read by (\d+) ns", text)
    ideal_cpu = table[("CPU", "ideal", "lockstep")]
    r.ok(m and (-lean["Chipset"][3][1], -ideal_cpu[3][1]) == (int(m.group(1)), int(m.group(2))),
         "Appendix B: the CPC (128 MHz) misses quoted in the text match the script")
    mins = {}
    sect = None
    for ln in out.splitlines():
        h = re.match(r"### (CPU|Chipset|AGA)\b", ln)
        if h:
            sect = h.group(1)
        mm = re.match(r"\s+(ideal|lean|v3)\s+lockstep\s+\d+ clocks -> ([\d.]+) MHz", ln)
        if mm and sect:
            mins.setdefault(sect, []).append(int(float(mm.group(2)) + 0.5))
    m = re.search(r"CPU read \(106 ns\): (\d+) MHz ideal, (\d+) MHz lean, (\d+) MHz with the template default .*?"
                  r"chipset read \(141 ns\): (\d+), (\d+) and (\d+) MHz", text, re.S)
    r.ok(m and [int(x) for x in m.groups()] == mins.get("CPU", []) + mins.get("Chipset", []),
         "Appendix B: minimum-SCLK sentence equals the script's lockstep lines")
    m = re.search(r"lockstep read takes (\d+) ns at 5x", text)
    r.ok(m and int(m.group(1)) == table[("CPU", "ideal", "lockstep")][0][0], "Summary: bare two-chip lockstep read time at 5x equals the script's")
    # A: DDR map
    rc, out = run_script("ddr_map_check.py", "--quiet", "--rev", rev, "--repo", repo)
    de10 = re.findall(r"^\| ([^|]+?) \| (0x[0-9A-F]{8}) \| (0x[0-9A-F]{8}) \| ([^|]+?) \|$", out, re.M)
    mine = {(a.strip(), b.strip("` "), c.strip("` ")) for a, b, c in re.findall(
        r"^\| ([^|]+?) \| (`0x[0-9A-F]{8}`) \| (`0x[0-9A-F]{8}`) \| [^|]+ \|$", text, re.M)}
    r.ok(de10 and {(a, b, c) for a, b, c, _ in de10} == mine, "Appendix A: the %d DE10 rows (name, base, wrapped address) equal the script's" % len(de10))
    wraps = sum(1 for _, b, c, _ in de10 if b != c)
    linux_rows = [a.strip() for a, _, _, w in de10 if w.strip() == "LINUX memory"]
    words = {3: "three", 4: "four", 5: "five", 6: "six", 7: "seven"}
    summ = text.split("## 1.", 1)[0].lower()
    r.ok(wraps in words and len(linux_rows) in words
         and ("%s of the minimig ddr3 regions in appendix a wrap" % words[wraps]) in summ
         and ("%s of them (" % words[len(linux_rows)]) in summ
         and all(n.split(",")[0].lower() in summ for n in linux_rows),
         "Summary: %d DE10 regions wrap, %d of them land in Linux memory (%s), as the script's table shows"
         % (wraps, len(linux_rows), "; ".join(linux_rows)))
    new = re.findall(r"^\| ([^|]+?) \| (0x[0-9A-F]{8}-0x[0-9A-F]{8}) \| (\d+ (?:MiB|KiB)) \|", out, re.M)
    mine_new = {(a.strip(), b.strip("` "), c.strip()) for a, b, c in re.findall(
        r"^\| ([^|]+?) \| (`0x[0-9A-F]{8}-0x[0-9A-F]{8}`) \| (\d+ (?:MiB|KiB)) \|", text, re.M)}
    r.ok(new and set(new) == mine_new, "Appendix A: the %d proposed regions (name, range, size) equal the script's" % len(new))
    consts = re.findall(r"(RTG_DDR_WORD_BASE = 29'h[0-9a-f]+|DS_BASE = 10'h[0-9A-Fa-f]+|DDR3_BASE = 29'h[0-9A-F]+)", out)
    r.ok(len(consts) == 3 and all(c in text for c in consts), "Appendix A: the three new RTL constants %s are quoted as the script prints them" % consts)
    tot = re.search(r"Total mapped: ([\d.]+) MiB of the (\d+) MiB window", out)
    r.ok(tot and ("Total %s MiB of the %s MiB window" % tot.groups()) in text, "Appendix A: total mapped size equals the script's")


# ------------------------------------------------------------------------ main
def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--repo", default=os.path.normpath(os.path.join(HERE, "..", "..", "..")))
    ap.add_argument("--roadmap", default=None)
    ap.add_argument("--baseline", default=BASELINE)
    ap.add_argument("--clone", action="append", default=[], metavar="NAME=DIR", help="template, cpc, pcw or ts2068")
    ap.add_argument("--quiet", action="store_true", help="print only failures and the summary")
    a = ap.parse_args()
    repo = os.path.abspath(a.repo)
    road = a.roadmap or os.path.join(repo, "docs", "ch96", "ROADMAP.md")
    with open(road, encoding="utf-8") as f:
        text = f.read()
    clones = {}
    for name, cands in CLONE_DEFAULTS.items():
        for c in cands:
            c = c if os.path.isabs(c) else os.path.normpath(os.path.join(repo, c))
            if os.path.isdir(os.path.join(c, ".git")) or os.path.isfile(os.path.join(c, ".git")):
                clones[name] = c
                break
    for kv in a.clone:
        k, _, v = kv.partition("=")
        clones[k] = os.path.abspath(v)
    r = Res(a.quiet)
    check_structure(text, r)
    check_paths(text, repo, clones, r)
    check_baseline(text, repo, a.baseline, r)
    check_clones(clones, r, text)
    check_appendices(text, repo, a.baseline, r)
    print("\n%s: %d passed, %d failed, %d skipped (clones used: %s)"
          % ("FAIL" if r.failed else "OK", r.passed, r.failed, r.skipped, ", ".join(sorted(clones)) or "none"))
    return 1 if r.failed else 0


if __name__ == "__main__":
    sys.exit(main())
