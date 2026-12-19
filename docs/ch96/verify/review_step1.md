# Reviewer prompt for Step 1 (independent read of the diff)

You did not write this change. You see code and claims, not conclusions. Repository: `/home/claude/minimig-aga_mister`,
branch `ch96`. Baseline commit `7251946`. Template (Chameleon96 reference, read-only): `template/` (submodule at
`284e9a9`, also `/home/claude/teiram/template_mister_ch96`). Run `git diff 7251946 --stat` and read the diff and the new
files (`Minimig_ch96.qsf/.qpf/.sdc`, `ch96/*`, `.github/workflows/ch96-build.yaml`). No Quartus is available.

The claim under review: with `MISTER_CHAMELEON96` defined, `sys_top` is a Chameleon96 top level that compiles with
Quartus 17.0, keeps the MiSTer framework (HPS link, OSD, scaler, HDMI/I2S) alive and holds the Amiga in reset; with the
macro undefined the DE10 build is unchanged.

Report only defects you can show, each with file:line, why it is wrong and what input or state makes it fail. Check:

1. Verilog legality of ch96-mode `sys/sys_top.v` after expanding `ch96/*.vh`: names declared once, every net used is
   declared, no net driven from two places by accident, widths of all connections, `inout`/tri-state nets that became
   internal wires, the I2C2 pad drive, anything that Quartus 17.0 (not a newer tool) would reject.
2. `Minimig.sv` stubs: does holding `reset`/`reset_d` constant high break anything that must stay alive (hps_io,
   CONF_STR, `io_wait` handshake, ports of `emu` that are inputs without a driver, outputs left undriven)?
3. Template equivalence: compare ch96-mode `sys_top.v`, `sysmem.sv`, `emu_ports.vh`, `pll_hdmi_0002.v` with the template
   files. Is any Chameleon96 delta missing or wrong (pin names, loan I/O bit numbers, PSRAM bits, LED bits, `RAMBASE`,
   pixel clock settings)? Remember the fork is newer than the template in two places (registered audio outputs,
   `LFB_*`), which are intentionally not copied.
4. Project files: do `Minimig_ch96.qsf`, `.sdc`, `ch96/hps_ch96.tcl` and `ch96/sys_ch96.qip` resolve every path from the
   project directory, define the right clocks, avoid DE10-only assumptions, and keep the `-entity sys_top` HPS
   locations valid? Is `MISTER_DISABLE_ALSA` consistent with every use in `sys_top.v` and with the `.sdc`?
5. Macro-off equivalence: argue (do not just run the script) that the DE10 build text is unchanged.
6. CI workflow: would it run, and does it avoid publishing anything?
7. Claims in `docs/ch96/ROADMAP.md` Step 1 and Appendix C.2 that the code does not support.

Output: a numbered list of findings (severity high/medium/low) or the sentence "no defects found" with the list of what
you checked. Do not edit files.
