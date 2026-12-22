# Verification kit for the Chameleon96 (`ch96`) port

Scripts that back the three-part verification (V1 static, V2 dynamic, V3 independent) of the steps in
[`../ROADMAP.md`](../ROADMAP.md). Pure Python 3 and `git`; no simulator, Quartus or board needed.
Run them from the repository root with `python3 -I` so that nothing is imported from the current directory.

| Script | What it checks | Used by |
|---|---|---|
| `check_roadmap.py` | The roadmap itself: step structure, V1/V2/V3 tags, `Depends on` order, gates and ids, table shape; every `path` in backticks exists or is declared `(new)`; facts about the baseline commit `7251946` (read with `git show`, so later commits do not change the answer); facts about the template, the CPC, PCW and TS2068 clones when they are present; every number in the appendices against the two scripts below | Step 0 V1 |
| `ddr_map_check.py` | DDR3 base constants hard-coded in the RTL against the DE10 table; where each DE10 address lands on a 512 MiB controller (26-bit word address); the proposed `ch96` map (window, alignment, overlap, wrap) and the replacement constants. `--rev REV` reads the RTL from a git revision | Step 0 V2, Step 8 V1 |
| `psram_budget.py` | PSRAM read and write frame times against the three Amiga chip-bus deadlines for 5x, 6x and 7x `clk_sys`, three controller-overhead scenarios, minimum SCLK, single-PLL plans. `--check` asserts the numbers quoted from the project doc; `--ntsc` switches the clock | Step 0 V2, Step 3 V1 |
| `review_step0.md` | Not a script: the instructions for the Step 0 V3 reviewer (read-only, no conclusions handed over), how the review was split and run, and the prompt for a re-review of the fixes, so that the independent review can be repeated | Step 0 V3 |

```
python3 -I docs/ch96/verify/check_roadmap.py          # all sections, prints PASS/FAIL/SKIP per check
python3 -I docs/ch96/verify/check_roadmap.py --quiet  # failures and the summary only
python3 -I docs/ch96/verify/ddr_map_check.py --rev 7251946
python3 -I docs/ch96/verify/psram_budget.py --check
```

`check_roadmap.py` looks for the other repositories in the places listed in `CLONE_DEFAULTS` and skips the checks of
any clone it does not find (`--clone template=DIR` points it elsewhere). Each skipped check is counted in the summary.

## What a pass means, and what it does not

- **It means** the roadmap is internally consistent, names files and numbers that exist in the sources it was written
  from, and quotes the same timing and address numbers that the two scripts compute.
- **It does not mean** the design works. Nothing in this kit compiles, simulates or runs hardware. The steps that
  need Quartus, a simulator or the board (tags `[QRT]`, `[SIM]`, `[CI]`, `[HW]` in the roadmap) stay open until a
  result is logged in `LOG.md`.
- The three chip-bus deadlines (106, 141 and 211 ns) come from the project doc `claude/minimig-de10-vs-chameleon96.md`.
  `psram_budget.py` reproduces its arithmetic but does not derive the deadlines from the RTL; that is `deadlines.py`
  in Step 3 (risk K12).
- The checker was tried against deliberately broken copies of the roadmap (wrong margin, wrong PLL plan, wrong constant,
  missing label, wrong V1 tag, dependency on a later step, wrong path, wrong port list, broken table row, wrong gate);
  each one failed as it should.

## Evidence policy

- Every V result is a row in `LOG.md`: date, step, check, command or job, **commit it ran on**, result, notes.
- A step is DONE only when V1, V2 and V3 all show PASS, each on a commit that contains the step's changes.
- A failed check blocks the step. After a fix that touches the step's files, the three checks run again.
- The log is committed after the commit it describes, so the hash in a row is a commit that already exists.
- Checks for later steps are added as `check_*.py` files named in the roadmap, with the step that introduces them.

## Step 1

- `check_ch96_project.py` (V1 [SBX]): `python3 -I docs/ch96/verify/check_ch96_project.py`. Macro-off equivalence with the DE10 baseline, project files, port/net/instance consistency, the scaler `RAMBASE`, a net lint of the ch96-mode `sys_top` (undeclared, duplicate, width, double driver, net read without a driver; calibrated on the DE10 text), pad wiring, loan I/O map and constants against `template:sys/ch96_top.sv`, file closure, drift against the template, SDC and workflow checks. Needs `git submodule update --init` for the template checks.
- `ci_check_map.py` (V2 [QRT], runs in CI on the Quartus map report; `--selftest` runs here on 13 synthetic fragments: indented and full-path names, table of contents and decoy tables, CRLF, nested or second-root `emu:emu`) and `ci_sta_report.tcl` (report-only SDC collection counts).
- `review_step1.md`: prompt for the independent reviewer (V3 [REV], extra to the board test).
- `review_step1_round2.md`: prompt for the second review round after the first fixes (what the reviewer must check again, and what was already answered).
