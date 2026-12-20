# Reviewer prompt for Step 1, round 2 (independent re-check)

You did not write this change and you have not seen the first review. Repository: `/home/claude/minimig-aga_mister`,
branch `ch96`, baseline `7251946`. Step 1 is commit `9db3a27`; later commits `38e9185` (fixes after a first review)
and `5b1b36b` (stronger checks and CI) are under review as well: read `git diff 7251946` and the new files
(`Minimig_ch96.qsf/.qpf/.sdc`, `ch96/*`, `.github/workflows/ch96-build.yaml`, `docs/ch96/verify/check_ch96_project.py`,
`ci_check_map.py`, `ci_sta_report.tcl`). The Chameleon96 reference is the submodule `template/` (read-only). No Quartus,
simulator or Docker is available, so say "cannot verify without Quartus" where that is the honest answer.

The claim under review: with `MISTER_CHAMELEON96` defined, `sys_top` is a Chameleon96 top level that compiles with
Quartus 17.0, keeps the MiSTer framework (HPS link, `hps_io` config string and OSD, scaler, HDMI/I2S) alive and holds
the Amiga in reset; with the macro undefined the DE10 build is unchanged. Report only defects you can show (file:line,
why it is wrong, what makes it fail). Look at these, in this order:

1. **The framework path for the first hardware test.** Trace, in ch96-mode `Minimig.sv` and `sys/sys_top.v`, everything
   that has to keep working for "the Minimig menu appears over HDMI and the HPS application recognises the core":
   clocks and PLL lock, `hps_io` and its `HPS_BUS`, the config string, `io_wait`, `status`, the video/OSD path through
   `ascal`, `hdmi_osd` and the LCD pads, the I2C2 pads. Could holding `reset`/`reset_d` constant, forcing `io_wait` to
   0, gating `DDRAM_RD/WE` or tying the PSRAM pads idle stop any of it, hang the HPS loader, or let Quartus trim
   something that must stay? Could anything the stubs leave connected misbehave on the board (DDR3 access, a PSRAM pad
   driven while it should be idle, an output enabled by mistake)?
2. **Quartus project semantics.** Compare `Minimig_ch96.qsf`, `ch96/hps_ch96.tcl`, `ch96/sys_ch96.qip`,
   `Minimig_ch96.sdc` with the DE10 `Minimig.qsf`, `sys/sys.tcl`, `sys/sys.qip`, `sys/sys_top.sdc` and with
   `template/Template_ch96.qsf`, `template/sys/hps_ch96.tcl`. Is any assignment missing that the DE10 or template build
   gets from a file this project does not source? Are paths, `source` order, `info script` use, `-entity sys_top` HPS
   locations, SDC clock/pin/register patterns right when `sys_top` is the root entity and `MISTER_DISABLE_ALSA` is set?
3. **The CI workflow.** Read `.github/workflows/ch96-build.yaml` as a shell/YAML/Docker/Quartus-flow reviewer: quoting,
   `set -e` effects, the awk range, the `git worktree` volume paths, `fetch-depth`, artifact paths, whether
   `ci_check_map.py` would parse a real Quartus 17.0 `*.map.rpt` (use your knowledge of that report layout) and whether
   a wrong parse could pass silently.
4. **The checkers themselves.** `check_ch96_project.py` claims to prove macro-off equivalence, port/net consistency,
   no double drivers, template equality of pads and loan I/O. Try to find a realistic defect that it would NOT catch
   (a false pass), and a check that could fail on a correct tree (a false fail). Give the concrete edit.
5. **First-round fixes.** Confirm each is real: SDC names that match at the root; a single driver for `SDCD_SPDIF`;
   macro-off text still equal to the baseline; the DE10 baseline job compares with `7251946`.

Output: a numbered list of findings (severity high/medium/low, evidence) or the sentence "no defects found" and what
you checked. Do not edit files.
