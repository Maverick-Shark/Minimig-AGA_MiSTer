# Verification kit for the Chameleon96 port

The checks behind the steps of [`../ROADMAP.md`](../ROADMAP.md). Results are rows in [`LOG.md`](LOG.md).

| File | What it does |
|---|---|
| `check_ch96_project.py` | V1: project settings, every referenced file exists, instance names used by the placement and timing files, DDR3 addresses below 512 MB, teiram's changes carried unmodified, `sys/` only gains lines, roadmap format. `python3 -I`, needs the full git history and `git submodule update --init` |
| `ci_check_map.py` | V2: top-level entity and `emu` instance in the Quartus map report (`--selftest` runs without Quartus) |
| `review_step0.md`, `review_step1*.md` | Instructions used for the independent reviews of Steps 0 and 1 |

The simulations of Step 2 V2 are teiram's, in `rtl/ch96/sim`; the workflow `.github/workflows/ch96-build.yaml`
runs them with the Quartus builds.

A pass means what the check says and no more: nothing here runs on the board.
