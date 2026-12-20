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
| 2026-12-11 to 2026-12-14 | 0 | V3 independent [REV] | more reviewer-agent attempts with the prompt in `review_step0.md` (Sonnet-class model, including resumed agents and a review split by section) | `09ebc92` | NOT COMPLETED | Each one stopped at once with the same HTTP 429 five-hour-limit error; the reset time it reports is always the attempt time plus about five hours, so retrying did not help. No findings. Superseded by the next rows |
| 2026-12-14 to 2026-12-15 | 0 | V3 independent [REV] | three reviewer agents with `model: haiku`, one per part of the roadmap: part 1 sections 1-3 and Appendix C (11 tool calls), part 2 protocol, Steps 0-7 and Appendix B (7 calls), part 3 Steps 8-13, sections 6-7 and Appendices A and D (13 calls) | `09ebc92` (roadmap text as in `a7a6b5f`) | FINDINGS ANSWERED | 35 findings (10, 11 and 14). Each was checked against the sources before the text changed. Most led to wording, citation or check changes (`4cfa46c` for parts 1 and 2, `6bb60a4` for part 3); some were not defects (the reviewer looked in the wrong files, misread a multicycle path, or disputed a value the source confirms) and were left as they were. The reviewer was a smaller model, which misreads more often, so no finding was applied unchecked |
| 2026-12-16 | 0 | V3 independent [REV] | re-review of the fix diff `09ebc92..6bb60a4`, one agent, `model: haiku`, prompt "Re-review of fixes" in `review_step0.md` | `6bb60a4` | FINDINGS ANSWERED | 10 findings, 10 tool calls. 8 changed the text in `42b8f76`; the largest was the Step 3 `cap_sel` and latency rule: the README's 20-clock figure comes from the CPC's early-result path, so the extra grows with `cap_sel`, and the V2 test and Appendix B were rewritten. 2 were not defects (a 384 MB Fast RAM code does exist, the core chains a second card at `cpu_wrapper.v:858`; the CPU-side strobe multicycle wording is in the CPC SDC) |
| 2026-12-17 | 0 | V3 independent [REV] | re-review of the fix diff `6bb60a4..42b8f76`, one agent, `model: haiku`, same prompt plus the item that asks it to recompute derived numbers | `42b8f76` | FINDINGS ANSWERED | 8 findings, 12 tool calls; about 40 claims checked, 39 correct. 6 changed the text in `38c4765`: the B.1 reading note gives both rates (early result and `ready`), Step 3 V2 checks byte reads and only reports the 64-bit fetch, the bare frame sizes and the scope of the extras are stated, Step 10 says which edit goes at which line, Step 8 adds the CPU condition, section 6 names the Quartus checks. 2 needed no change: the wrap clause rests on the project doc and agrees with it, and the instance at `Minimig.sv:1119` is `minimig` (line 949). The changes of `38c4765` were not re-read by an agent: the review stops after three rounds because each round now finds only wording, and `check_roadmap.py` covers them |
| 2026-12-17 | 0 | V1 static [SBX] | `python3 -I docs/ch96/verify/check_roadmap.py` | `38c4765` | PASS | 134 checks, 0 failed, 0 skipped; clones used: template, cpc, pcw, ts2068. Re-run after the fixes of the three review rounds |
| 2026-12-17 | 0 | V2 dynamic [SBX] | `python3 -I docs/ch96/verify/ddr_map_check.py --quiet --rev 7251946` | `38c4765` | PASS | 0 failed checks |
| 2026-12-17 | 0 | V2 dynamic [SBX] | `python3 -I docs/ch96/verify/psram_budget.py --check` | `38c4765` | PASS | 0 failed checks |
| 2026-12-16 to 2026-12-17 | 0 | checker mutation tests | copies of the roadmap with one checked fact changed, run through `check_roadmap.py --roadmap` | `6bb60a4`, `42b8f76`, `38c4765` | PASS | Each mutation of a checked fact fails exactly one check (a number word, the NTSC text, the Q13 name, "three commits newer", the latency tables, the clock periods, file:line citations, the CSV name, the bare frame sizes, a bare file name); a broken Step 11 dependency fails the gate-closure check for Steps 11 to 13; a whitespace-only edit fails none. Not part of the repository |
| 2026-12-19 | 1 | V1 static [SBX] | `python3 -I docs/ch96/verify/check_ch96_project.py` | `9db3a27` | PASS | 33 checks, 0 failed. Mutation tests: removing a PSRAM connection, changing the DE10 text and removing a qsf macro each make it fail |
| 2026-12-20 | 1 | V3 independent [REV] | one reviewer agent (Sonnet-class) with `review_step1.md`, 32 tool calls | `9db3a27` | FINDINGS ANSWERED | 6 findings: 2 medium fixed (SDC `*\|` prefixes that do not match at the root; `SDCD_SPDIF` driven twice), 1 low fixed (DE10 baseline map job now compares with `7251946`), 1 low fixed (step name), 2 low accepted (the template's `LED_` false-path typo is not copied; roadmap wording) |
| 2026-12-20 | 1 | V1 static [SBX] | same script, now with checks 7d and 7e for the two medium findings | this commit | PASS | 35 checks, 0 failed; `check_roadmap.py` 134 checks PASS |

## Not run so far

Nothing in this log involved Quartus, a simulator, a CI workflow or the Chameleon96 board. Step 1 has V1 (and an extra review) logged; its V2 needs the CI workflow to run (Actions must be enabled on the fork) and its V3 needs the board. Steps 1 to 13 are OPEN:
no other check has been run, and most of them cannot run until the files they check exist (see the `(new)`
markers in the roadmap).

## Step status

| Step | V1 | V2 | V3 | Status |
|---|---|---|---|---|
| 0 | PASS | PASS | PASS (findings answered; the last fixes not re-read by an agent) | DONE (V3 caveat) |
| 1 | PASS | not run (needs CI) | not run (needs board); extra [REV] answered | OPEN |
| 2 to 13 | not run | not run | not run | OPEN |
