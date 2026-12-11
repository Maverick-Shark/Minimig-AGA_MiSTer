# Verification log

Definitions and rules: [`../ROADMAP.md`](../ROADMAP.md) section 4. A step is DONE only when its V1, V2 and V3 all show
PASS, each on a commit that contains the step's changes. Rows are appended, never rewritten; a failed or superseded
row stays. Each row names the commit the check ran on, and this file is committed after the commit it describes.

| Date | Step | Check | Command or job | Commit | Result | Notes |
|---|---|---|---|---|---|---|
| 2026-12-11 | 0 | V1 static [SBX] | `python3 -I docs/ch96/verify/check_roadmap.py` | `a7a6b5f` | PASS | 111 checks, 0 failed, 0 skipped; clones used: template, cpc, pcw, ts2068 |
| 2026-12-11 | 0 | V2 dynamic [SBX] | `python3 -I docs/ch96/verify/ddr_map_check.py --quiet --rev 7251946` | `a7a6b5f` | PASS | 0 failed checks (DE10 constants, wrap hazard table, proposed map) |
| 2026-12-11 | 0 | V2 dynamic [SBX] | `python3 -I docs/ch96/verify/psram_budget.py --check` | `a7a6b5f` | PASS | 0 failed checks (project-doc timing numbers reproduced) |
| 2026-12-09, 2026-12-10 | 0 | V3 independent [REV] | reviewer agent with the prompt in `review_step0.md` | `8c1f261` | NOT COMPLETED | Stopped by the account's five-hour usage limit (HTTP 429) after about 30 tool calls, both times; no findings were produced. Step 0 stays OPEN until a review finishes; see the budget note in `review_step0.md` |
| 2026-12-09 | 0 | checker self-test | 12 deliberately broken copies of the roadmap run through `check_roadmap.py` | `8c1f261` | PASS | 11 copies fail as intended (margin, PLL plan, constant, label, V1 tag, dependency, path, port list, table row, gate, count); the 12th changes a file that is still declared `(new)` and is meant to pass. Not part of the repository |

## Not run so far

Nothing in this log involved Quartus, a simulator, a CI workflow or the Chameleon96 board. Steps 1 to 13 are OPEN:
none of their checks has been run, and most of them cannot run until the files they check exist (see the `(new)`
markers in the roadmap).

## Step status

| Step | V1 | V2 | V3 | Status |
|---|---|---|---|---|
| 0 | PASS | PASS | not completed | OPEN |
| 1 to 13 | not run | not run | not run | OPEN |
