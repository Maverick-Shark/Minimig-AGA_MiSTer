# Step 0, V3: independent review of the roadmap

The third check of Step 0 is a reader who did not write `../ROADMAP.md` and is not told what the author concluded.
This file holds the instructions given to such a reader, so the review can be repeated by another person or by a fresh
agent session. Adapt the clone paths to your machine; keep the rest.

**How to run it**

1. Check out the commit under review and the clones named below (template, CPC, PCW, TS2068; the baseline is
   `7251946` in this repository).
2. Give the reviewer only the text below. Do not give them `verify/LOG.md` or any earlier review.
3. Record the outcome in `LOG.md` (commit reviewed, who or what reviewed, findings fixed or logged).

**Budget note.** The first two attempts with an agent reviewer (2026-12-09 and 2026-12-10, commit `8c1f261`) were
stopped by the account's five-hour usage limit after about 30 tool calls and produced no findings. Later attempts with
the same kind of agent (2026-12-11 to 2026-12-14) failed the same way at once, so retrying does not help. What worked:

- split the review by roadmap heading and run the parts one at a time, so that each part returns a complete report
  (part 1: sections 1 to 3 and Appendix C; part 2: the protocol, Steps 0 to 7 and Appendix B; part 3: Steps 8 to 13,
  sections 6 and 7, Appendices A and D);
- use a smaller model for the reviewer agent (`model: haiku`); each part took 7 to 13 tool calls.

A smaller model misreads more often. Every finding it returns has to be checked against the source before the roadmap
is changed (several findings of the first round were not defects), and the log says which model reviewed.

---

You are an independent technical reviewer. Do NOT edit, create or delete any file in the repositories (scratch files
under /tmp only). Read code and run read-only commands (git show, grep, python3 -I for small calculations). Work
efficiently: read the roadmap once, then spot-check the claims that matter most, and write your report before you run
out of budget (a partial report is much better than none).

Document under review: `docs/ch96/ROADMAP.md`. It is a plan for porting the Minimig-AGA MiSTer core from the
DE10-Nano to the Chameleon96 board, which has no SDRAM and instead two APS6404L PSRAM chips plus 512 MB of HPS DDR3.

Local clones to check it against:

- The core being ported: this repository. The roadmap's baseline is commit `7251946`; read files at that commit with
  `git show 7251946:<path>`.
- Chameleon96 framework template (PSRAM stack, pin scripts, CI workflow): `Template_MiSTer_ch96` at `284e9a9`.
- Amstrad CPC core for Chameleon96 (the roadmap calls it the reference PSRAM integration): `Amstrad_MiSTer_ch96` at `5c80b58`.
- Amstrad PCW core for Chameleon96 (the user believed it uses PSRAM): `Amstrad-PCW_MiSTer_ch96` at `3138e4f`.
- An earlier Chameleon96 port by the same user: `TS2068_MiSTer`, branch `ch96`, at `1adf39e`.

Four project documents are quoted in the roadmap (`DDR_MAP.md`, `DOCUMENTACION_microSD.md`,
`claude/minimig-de10-vs-chameleon96.md`, `claude/minimig-aga-memory-map.md`). They live in a claude.ai Project, not in
the repositories. If you can read them, check the claims that cite them; otherwise mark those claims "unverifiable here".

Your job:

1. Find statements in the roadmap that are WRONG, UNSUPPORTED or INTERNALLY INCONSISTENT. Focus on factual claims
   about existing code, files, constants, clocks, addresses, tools and repositories (sections 2 and 3, the appendices,
   and every "Changes" bullet that names existing files or behaviour). Check each against the sources above rather than
   trusting the roadmap or the helper scripts in `docs/ch96/verify/`. Spot-check the arithmetic of the PSRAM timing
   model (read frame = 2 command + 6 address + 6 wait + data clocks, 2 clocks per data byte per chip) and the DDR3
   word-address arithmetic (byte = word * 8; a 512 MiB controller keeps 26 word-address bits).
2. For each of Steps 1 to 13, say in one line whether its V1, V2 and V3 could actually FAIL if the step's goal were not
   met, or whether any is vacuous, circular or impossible to run as described.
3. Name anything important the plan overlooks for a port of this kind (something in the framework, the core or the
   board that would block the plan), but only with evidence from the sources.

Report format (plain text, most severe first, at most 25 findings): for each finding give the roadmap line or section;
the claim; your evidence (file:line or command output); the severity (WRONG / UNSUPPORTED / INCONSISTENT / OVERSIGHT);
and a one-line suggested fix. Then short lists for items 2 and 3. End with a count of the claims you checked and found
correct. Be specific and terse; no praise, no restating the roadmap.

---

## Re-review of fixes

Run this after the findings of a first review have been fixed, so that the edits themselves get a second reader. Give the
reviewer only the text below and the two commit ids; do not give them the first review's report or `verify/LOG.md`. Set
`<old>` to the commit that was reviewed and `<new>` to the commit with the fixes (in the 2026-12 run: `09ebc92` and
`6bb60a4`).

You are an independent technical reviewer. Do NOT edit, create or delete any file in the repositories (scratch files
under /tmp only). Read code and run read-only commands (git show, git diff, grep, python3 -I for small calculations). Use
at most about 30 tool calls, and write your report before you run out of budget (a partial report is much better than none).

`docs/ch96/ROADMAP.md` is a plan for porting the Minimig-AGA MiSTer core from the DE10-Nano to the Chameleon96 board,
which has no SDRAM and instead two APS6404L PSRAM chips plus 512 MB of HPS DDR3. It was edited after an earlier review.
You review the EDITS only: run `git diff <old> <new> -- docs/ch96/ROADMAP.md` in this repository and read the file at
`<new>` for context. The core's baseline is commit `7251946` (read files at that commit with `git show 7251946:<path>`).

Local clones to check it against: the Chameleon96 template `Template_MiSTer_ch96` at `284e9a9`; the Amstrad CPC core
`Amstrad_MiSTer_ch96` at `5c80b58`; the Amstrad PCW core `Amstrad-PCW_MiSTer_ch96` at `3138e4f`; the TS2068 core,
branch `ch96`, at `1adf39e`. Four project documents quoted in the roadmap live in a claude.ai Project, not in the
repositories; mark claims that rest only on them "unverifiable here".

Your job:

1. For every added or changed line that makes a factual claim about existing code, files, line numbers, constants,
   clocks, addresses, tools or repositories, check it against the sources. Print every cited `file:line` and confirm
   that the line says what the roadmap says it does. Do not trust the roadmap or the scripts in `docs/ch96/verify/`.
2. Where a changed line states a derived number (a clock count, a delay in ns, a table, a growth between two settings),
   recompute it yourself from the RTL or the arithmetic, cycle by cycle where needed, instead of accepting it. Say which
   parts of a derivation you could not reproduce. (This item was added for the 2026-12-17 run, after a derived table in
   an earlier fix turned out to describe the wrong signal.)
3. For each edit, check that the rest of the document still agrees with it: a number, name or dependency changed in one
   place but not in another (summary, section 6, step tables, appendices, decisions, risks), or a step whose V1, V2 or V3
   no longer matches its Changes.
4. Say whether the new or changed wording could still mislead a reader: a claim stronger than its evidence, or a "must"
   that no source requires.

Report format (plain text, most severe first, at most 15 findings): for each finding give the roadmap line or heading;
the claim; your evidence (file:line or command output); the severity (WRONG / UNSUPPORTED / INCONSISTENT / OVERSIGHT);
and a one-line suggested fix. End with a count of the claims you checked and found correct. Be specific and terse; no
praise, no restating the roadmap.
