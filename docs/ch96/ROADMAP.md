# Minimig-AGA on Chameleon96 (`ch96`): port roadmap

Draft 1, 2026-12-08. Branch `ch96`, created from `MiSTer` at `7251946` ("Add RTG hardware blitter (#307)").
Fork: `Maverick-Shark/minimig-aga_mister`. Prepared with Claude Code.

## Summary

- **Goal:** run the Minimig-AGA MiSTer core on the Chameleon96. The board has no SDRAM; it has an add-on with two APS6404L PSRAM chips (8 MB + 8 MB) and 512 MB of HPS DDR3. The top 256 MiB of the DDR3 is reserved for the FPGA side, and 184 MiB of that are free for a core like Minimig.
- **Hardest problem:** Chip RAM. The Amiga chip bus has no wait signal, so PSRAM must answer inside a fixed slot of 141 ns. A bare two-chip lockstep read takes 113 ns at 5x `clk_sys` (28.4 MHz, so a 141.9 MHz PSRAM clock), but a realistic controller leaves no margin at 5x. The port probably depends on running the PSRAM above its rated clock (6x `clk_sys`, 170 MHz). This is decided at **Gate G1** (Step 3), before any large investment.
- **Safety problem:** the DE10 DDR3 addresses (`0x20000000` and up) do not exist on this board: from the FPGA they wrap modulo 512 MB, and `DDR_MAP.md` says accesses from the HPS application fault. Six of the Minimig DDR3 regions in Appendix A wrap (counting each Fast RAM variant separately); four of them (RTG video memory, drive sounds, shared folder buffer, Zorro III RAM of 128 MB) would write into Linux memory, and the 256 MB Zorro III variant would cover the whole reserved area. The A2065 region (`0x1FF00000`) does not wrap but lies on the scaler buffers. DDR3 is therefore switched off in the core until Step 8 (relocation plus a hardware address guard). The HPS application reads the shared-folder buffer on every loop once a core named `Minimig` loads, so it needs the address patch `docs/ch96/hps/0001-chameleon96-minimig-ddr3-addresses.patch` from Step 1 on (D7).
- **Structure:** 14 steps (0-13), four gates (G1-G4). Every step has a three-part verification: **V1** static (scripted), **V2** dynamic (simulation, Quartus, measurement), **V3** independent (hardware or a reviewer who did not write the change).
- **Done in this commit (Step 0):** the branch, this roadmap, and a verification kit (`docs/ch96/verify/`) that re-derives the key numbers and checks the roadmap against the sources. **No RTL was changed.** The authoring environment has no Quartus, no simulator and no board, so every step that needs them stays OPEN until a CI run or a hardware result is logged.
- **Two decisions I made for you** (change them if you disagree): top-level entity literally `sys_top` (D1), and the Chameleon96 build as a guarded mode of the existing `sys/` (D2). Both have a fallback.

## 1. Requirements and how they are read

| # | Your request | Reading used | Where |
|---|---|---|---|
| R1 | Port the Minimig MiSTer (DE10-Nano) core to Chameleon96 | Same core, new board build, DE10 build unchanged | Steps 1-13 |
| R2 | No SDRAM; PSRAM add-on with 2 x APS6404L (8 MB + 8 MB) | Replace the SDRAM side of the core with PSRAM | Steps 2-7 |
| R3 | Example core Amstrad-PCW "uses PSRAM too, check psram module" | The PCW core's own RTL has no PSRAM (`pcw:PCW.sv` ties SDRAM off). The shared PSRAM module is `template:sys/psram/`, integrated by the **Amstrad CPC** core (`cpc:rtl/ram_bridge.sv`). That is the reference used. | Steps 3-4 |
| R4 | Use the Chameleon96 template | `template/` (new) git submodule pinned at `284e9a9`: PSRAM stack, pin script, CI workflow | Steps 1, 4, 13 |
| R5 | Keep `sys_top` as top-level entity | `TOP_LEVEL_ENTITY sys_top` in `Minimig_ch96.qsf` (D1). `Minimig.sdc` is written against `emu\|...` paths, which only stay valid if `sys_top` is the root. | Step 1 |
| R6 | Keep the `sys` (DE10-Nano) modules | `sys/` stays in the tree and the DE10 build is unchanged; Chameleon96 differences sit behind `MISTER_CHAMELEON96` (D2) | Step 1 |
| R7 | New branch `ch96` in maverick-shark/minimig-aga_mister | Created from `MiSTer` @ `7251946` (pushed with this commit) | Step 0 |
| R8 | Create a roadmap | This file | Step 0 |
| R9 | Three-step verification for each step | V1/V2/V3, defined in section 4 | all |

"Chameleon69" in the request is read as Chameleon96 (the Project is named after the board).

## 2. Baseline facts

Everything here was re-read from the sources on 2026-12-07/08 unless marked "(project doc)". `docs/ch96/verify/check_roadmap.py` asserts the checkable ones.

### 2.1 Repositories and pins

| Short | Repo @ commit | Role |
|---|---|---|
| (this repo) | `Maverick-Shark/minimig-aga_mister` @ `7251946` | Source and target. Ancestors, newest first: `6ad3f7a` Release 20261205 (the baseline's parent), `7f34ec6` warnings cleanup (#306), `7a138eb` RTG framebuffer base (#304). |
| `template:` | `teiram/Template_MiSTer_ch96` @ `284e9a9` | Chameleon96 framework variant, PSRAM stack, pins, CI workflow |
| `cpc:` | `teiram/Amstrad_MiSTer_ch96` @ `5c80b58` | Reference PSRAM integration (`cpc:rtl/ram_bridge.sv`) |
| `pcw:` | `teiram/Amstrad-PCW_MiSTer_ch96` @ `3138e4f` | Named in the request; no PSRAM in its core RTL |
| `ts2068:` | `Maverick-Shark/TS2068_MiSTer`, branch `ch96` @ `1adf39e` | Your earlier port: `ts2068:TS2068_ch96.qsf` next to the DE10 `ts2068:TS2068.qsf`, one shared `ts2068:TS2068.sv`, top entity `ch96_top` |
| `main:` | `teiram/Main_MiSTer_ch96` (project doc: `fdfef05`) | HPS application. Not cloned in this session. |
| `dist:` | `shaeon/Distribution_MiSTer_ch96` (project doc: `8dd5437`) | SD image, `dist:sources.ini`, `update.sh` database |

The memory-map project doc `claude/minimig-aga-memory-map.md` reviewed `7a138eb`. The baseline `7251946` is three commits newer (`7f34ec6`, `6ad3f7a`, `7251946`). The newest one adds the RTG hardware blitter, which has its own hard-coded DDR3 base (`RTG_DDR_WORD_BASE = 29'h04e00000`, byte `0x27000000`) in `rtl/rtg_blit.v`. The doc did not cover that.

### 2.2 Chameleon96 facts the port depends on

| Fact | Source |
|---|---|
| FPGA `5CSEBA6U19I7N` (project doc; the Quartus device name in the qsf has no `N`), UFBGA-484; DE10-Nano uses `5CSEBA6U23I7` (`sys/sys.tcl`). Same 5CSEBA6 class; block RAM 5,570 Kbit on both. | `template:Template_ch96.qsf`, project doc |
| No FPGA oscillator: the 50 MHz reference comes from the HPS clock `h2f_user1_clk` | `cpc:Amstrad_ch96.sdc` |
| Video: RGB565 LCD bus into a TDA19988 HDMI bridge programmed over HPS I2C2; audio: I2S; no analog video | `template:sys/ch96_top.sv`, `template:sys/pins_ch96.tcl` |
| PSRAM add-on: two independent buses (own CLK, CE#, SIO0-3 each) wired through HPS loan I/O | `template:sys/ch96_top.sv` |
| DDR3 512 MB, 16-bit. The top 256 MiB (`0x10000000-0x1FFFFFFF`) is a `no-map` reservation; Linux owns `0x00000000-0x0FFFFFFF`. | project doc `DDR_MAP.md` |
| Layout of the reserved 256 MiB (`DDR_MAP.md`, section 24c): `0x10000000-0x1B800000` is the ao486 window and idle on every other core (184 MiB, the doc's "safe single block"); `0x1B800000-0x1BC00000` C64/PET disk shadow; `0x1BC00000-0x1C000000` ao486 slack; `0x1C000000-0x1D800000` core framebuffer of `MISTER_FB` arcade cores and base of `sdram_on_ddr`; `0x1D000000-0x1E7B8000` app/Linux framebuffer; `0x1E800000-0x20000000` scaler buffers, always live. Minimig stays inside the 184 MiB block. (`claude/minimig-de10-vs-chameleon96.md` quotes 208 MB below the framebuffers; the stricter figure is used.) | `DDR_MAP.md` |
| The FPGA reaches DDR3 through F2SDRAM ports whose address is a 64-bit **word** address; a 512 MiB controller keeps only 26 bits of it. Anything at byte `0x20000000` and above wraps onto the lower 512 MiB. | `DDR_MAP.md`, "Addressing contract" |
| Quartus 17.0.x is mandatory; CI uses `raetro/quartus:17.0` and refuses an RBF with negative setup slack | `template:Readme.md` |
| Releases are named `Minimig_<YYYYMMDD>_ch96.rbf`; the distribution ignores RBFs without `_ch96` | `DOCUMENTACION_microSD.md` |

Erratum for `DDR_MAP.md`: in the addressing contract, "bases >= 0x4000000 words (2 GiB of bytes)" should read 512 MiB (`0x4000000 x 8 = 0x20000000`). The rule itself is right.

### 2.3 Minimig memory architecture (what has to be replaced)

- `Minimig.sv` is the `emu` module. `sdram_ctrl ram1` runs on `clk_114` (113.5 MHz) and is slaved to the 7 MHz phase `c1`. `ddram_ctrl ram2` serves Fast RAM, RTG video memory and friends over DDR3. `chipdma_arb` merges the chipset bus with the Akiko/CDTV DMA, hands it to `sdram_ctrl` (`arb_chip_*`) and sends DMA aimed at Zorro RAM down the DDR3 path (`dma_ddr_*`).
- `rtl/sdram_ctrl.v` is a 16-state slot (`sdram_state`, 4 bits) restarted on each rising edge of `c1` (about 141 ns). The chipset has priority and has **no ready signal**: the request is taken in state 0, `chipRD` is captured in state 9, `chip48_1`, `chip48_2` and `chip48_3` in 11, 13 and 15 (the 64-bit AGA fetch), `chipRD2` in 11. CPU reads are served in free slots as 4-word cache-line fills (pulses in states 7, 9, 11, 13). Only the CPU port has a ready signal (`ramready`). The CPU cache `cpu_cache_new` lives inside `sdram_ctrl`.
- External-RAM window: 8 MB (Chip 2 MB at 0, HRTmon/Action Replay at 0x200000-0x2FFFFF, Slow RAM at 0x400000, extended ROM at 0x600000, Kickstart at 0x780000); at most 5.5 MB is real data. The decode is in `rtl/minimig_bankmapper.v` and `rtl/minimig_sram_bridge.v` (`address[22:18]` carries the bank); the layout table and the 5.5 MB figure are in the project doc `claude/minimig-aga-memory-map.md`. On Chameleon96 two PSRAM chips in lockstep hold it in 4 MB per chip (project doc).
- DDR3 users: `rtl/ddram_ctrl.v` (every address is prefixed `{3'b001, ra_next}`, i.e. byte `0x20000000+`), `rtl/rtg_blit.v` (`RTG_DDR_WORD_BASE`), `rtl/drive_sounds.v` (`DS_BASE = 10'h09E`), `rtl/A2065/a2065_ddr3_mailbox.v` (`DDR3_BASE = 29'h03FE0000`), and the scaler base in `sys/sys_top.v` (`RAMBASE 32'h20000000`; the Chameleon96 framework uses `32'h1E800000`).
- Clocks: one PLL `pll` (50 MHz reference, fractional) makes `clk_114` and `clk_sys` (28.375160 MHz PAL). PAL/NTSC switching writes only the fractional multiplier through `pll_cfg` (PAL 343817200, NTSC 702807747) and the resulting loss of lock resets the core.
- The Minimig `emu` does not use `LFB_*`, `CLK_100M` or `clk_50m` (checked by grep). It uses `MISTER_FB`/`MISTER_FB_PALETTE` (RTG framebuffer).
- Constraints: `Minimig.sdc` names the hierarchy from the root `sys_top` (52 `emu|` paths on 29 lines, no `sys_top|`). That only works while `sys_top` is the top-level entity (D1).
- Simulation: `rtl/sim/system/` (Verilator + GHDL full system with `sdram_model.sv` and `ddr3_model.sv`, `run_tests.sh` with `t_ar` and `t_hrt` on CPU 0 and 3), `rtl/sim/rtg_blit`, `rtl/sim/rtg_ddr`, `rtl/sim/sdram`, `rtl/sim/cache`, `rtl/sim/chipset`, `rtl/A2065/sim`.

### 2.4 The PSRAM stack (`template:sys/psram/`)

- `template:sys/psram/psram.sv`: one controller per chip. QPI mode, write `02h`, read `EBh`, read capture on both edges of a phase-stepped capture clock. A read result arrives about 5 clocks after the frame ends (`DRAIN`); `LEAN=2` plus the CPC `FAST_PATH` bridge brings a byte read from 26 to 20 clocks (bare frame: 16).
- `template:sys/psram/psram_cal3.sv`: finds the centre of the common capture eye of both chips. `template:sys/psram/psram_dps.sv`: drives the PLL dynamic phase shift ports. `template:sys/psram/psram_place.tcl` and `template:sys/psram/psram_place_check.tcl`: fixed placement of the pad registers and a post-flow check.
- The core needs: a PLL with C0 core clock, C1 `clk_ram` (guidance: at most 144 MHz), C2 `clk_cap` with dynamic phase shift; `scanclk` = the 50 MHz reference; `init = ~pll_locked`; core reset and loader wait held until `cal_done`.
- `template:sys/psram/README.md` reports that PSRAMTest ran at up to 192 MHz with a good placement of the pad registers, and at 176 MHz after one bad fit (common eye 0x18 against 0x14 steps): both above the 144 MHz guidance. The chip ratings are 144 MHz for APS6404L-SQN (1.8 V) and 133 MHz at 3.0 V (109 MHz at 3.3 V) for APS6404L-3SQR (project doc); check the marking on the module.
- Rules learned on the board (`template:sys/psram/README.md`): cold power-on and core reload leave the chips in different modes, so test both; any bridge self-check that takes the chips must hold the core in reset; keep the core's non-memory RTL identical to stock.

## 3. Decisions

| # | Decision | Default | Fallback | Closed at |
|---|---|---|---|---|
| D1 | Top-level entity | **Literal `sys_top`**: in `MISTER_CHAMELEON96` mode the `sys_top` module takes the Chameleon96 pad ports and the body of `template:sys/ch96_top.sv`; DE10-only ports become internal nets. `emu` stays directly under the root, so the 52 `emu\|` paths in `Minimig.sdc` and `psram_place` paths of the form `emu:emu\|psram:...` work without a prefix (the HPS location assignments `-entity sys_top` in `template:sys/hps_ch96.tcl` and `sys/sys.tcl` are entity-based and valid in both modes). No existing Chameleon96 core builds this way: `template:`, `cpc:`, `pcw:` and `ts2068:` all use `ch96_top`; it follows your request. | Template style (`ch96_top` wrapping an unchanged-by-us `sys_top`, as `cpc:`, `pcw:` and `ts2068:` do). Cost: SDC collections need a `*emu\|` or `sys_top\|` prefix. | Step 1 |
| D2 | How `sys/` and the template coexist | DE10 `sys/` stays; its Chameleon96 deltas (listed in Appendix C.2) are added behind `` `ifdef MISTER_CHAMELEON96 ``. The template is a submodule used for `template:sys/pins_ch96.tcl`, `template:sys/psram/` and the CI workflow only. A drift check compares our guarded blocks with the template files. | Mount the template as `sys/` (loses the DE10 build) | Step 1 |
| D3 | PSRAM topology and clock | Two chips in **lockstep** (chip 1 = high byte, chip 2 = low byte), SCLK = a multiple of `clk_sys` chosen from 5x (141.9 MHz), 6x (170.3 MHz), 7x (198.6 MHz) with measured data | One chip per access (too slow for Chip RAM); scope reductions F1-F4 (section 6) | **G1** (Step 3) |
| D4 | DDR3 map | Relocate into `0x10000000-0x1A00FFFF` (Appendix A); add a hardware address guard; Fast RAM = Zorro III 128 MB or Zorro II 8 MB (256/384 MB do not fit); translate the RTG base inside the core so the Amiga driver stays unchanged | Patch the Amiga RTG driver instead | Step 8 |
| D5 | PAL/NTSC and the PLL | One fractional `altera_pll` with outputs `clk_114`, `clk_sys`, `clk_ram`, `clk_cap` (dynamic phase shift) plus today's `pll_cfg` reconfiguration; a lock loss resets the core and re-runs PSRAM init and calibration | Two PLLs with a clock-domain crossing (+2-3 clocks of latency); integer-N PLL (PAL about -6 ppm, NTSC about -400 ppm) | Step 2 |
| D6 | Features absent on the board | Keep the config string identical to upstream. It has no analog-video, SD-card, SNAC or memory entries and no `H`/`h` hide flags (`Minimig.sv:21-41`: UART/MIDI mode, joystick button names, MT32-pi info lines, version), and `status_menumask` only carries `{mister_floppy_status, mt32_cfg, mt32_available}` to the HPS (`Minimig.sv:79`), so the core needs no new menu masking. The Minimig settings pages come from `main:`, which writes the settings over the IO bus into `rtl/userio.v` (`t_memory_config` at `:508`; `snac_af`, `snac_port` and `user_port_mode` at `:513`); the project doc places the Fast RAM menu in `main:`. So whether a page offers analog video, SD-card SPI, user-port/SNAC or SDRAM items is reviewed in Step 9. In ch96 mode the core ignores a SNAC setting and the user port (Step 10). HPS UART stays. A2065 keeps working through the DDR3 mailbox. | | Step 10 |
| D7 | Release | `releases/Minimig_<YYYYMMDD>_ch96.rbf` from the template's reusable workflow (`revision: Minimig_ch96`, `core: Minimig`, as `cpc:.github/workflows/ch96.yaml` does; optional inputs `branch`, `upstream`, `upstream_branch`); `[Minimig]` entry in `dist:sources.ini`; the core name in `CONF_STR` is `Minimig`, as upstream: `main:` draws the Minimig menu and runs its Minimig support (boot screen, Kickstart upload, drive sounds, shared folder, A2065) only for that name (`is_minimig()` in `main:support/minimig/minimig.cpp`). On this board that support needs the addresses of `docs/ch96/hps/0001-chameleon96-minimig-ddr3-addresses.patch`. The temporary name `Minimig_ch96` of an earlier Step 1 build lost the menu and was dropped | | Step 13 |
| D8 | Evidence | Every V result is logged in `docs/ch96/verify/LOG.md` with the commit it was run on. A step is DONE only with V1, V2 and V3 all PASS. | | all |

## 4. Verification protocol

Every step ends with three checks of different kinds. I read "three-step verification" this way (assumption A5); if you meant something else, only the text of section 4 and the V labels change.

| Check | Question | Typical tools | Run-on tag |
|---|---|---|---|
| **V1 static** | Do the files, names, constants and derived numbers say what the plan says? Deterministic, no simulator needed. It shows that plan and sources agree, not that a source is right; V2 and V3 carry that. | Python scripts in `docs/ch96/verify/`, `git`, grep | `[SBX]` |
| **V2 dynamic** | Does it behave? | Verilator/GHDL simulation `[SIM]`; Quartus 17.0.x compile, timing and fitter reports `[QRT]`; other CI runs (ARM build of the HPS application, release workflow) `[CI]`; a measurement on the board `[HW]` | `[SIM]` `[QRT]` `[CI]` `[HW]` |
| **V3 independent** | Does someone or something else, on different ground, get the same answer? | The Chameleon96 board `[HW]`; a reviewer who did not write the change and sees code and claims but not conclusions `[REV]` | `[HW]` `[REV]` |

Rules: no check may be skipped as "not applicable"; if the tool for a tag is not available, the step stays OPEN. A failed check blocks the step. After a fix, re-run all three checks if the fix touched the step's files. Results go into `docs/ch96/verify/LOG.md` (date, step, check, command or job, commit, result). Where each tag can run today:

| Tag | Available in the authoring session | Plan |
|---|---|---|
| `[SBX]` | Yes (Python 3.13, git) | runs anywhere |
| `[SIM]` | No (no Verilator, GHDL or iverilog installed) | CI job `sim` (new, first needed in Step 4) or a developer machine |
| `[QRT]` | No (no Quartus) | the template's reusable workflow with `raetro/quartus:17.0` |
| `[CI]` | No (GitHub Actions) | the repository workflows; the ARM cross-build of `main:` |
| `[HW]` | No | you, or another Chameleon96 owner |
| `[REV]` | Yes (a separate reviewer agent) | also a human reviewer for RTL steps |

## 5. Roadmap

Run-on tags: `[SBX]` sandbox, `[SIM]` simulator, `[QRT]` Quartus, `[CI]` other CI run, `[HW]` board, `[REV]` independent review. `(new)` after a path means the file does not exist yet.

| Step | Title | Status |
|---|---|---|
| 0 | Baseline, branch, roadmap, verification kit | DONE when LOG.md shows V1-V3 PASS |
| 1 | Chameleon96 project plumbing and `sys_top` build mode (framework only) | OPEN |
| 2 | Clock plan: single PLL with PSRAM clocks | OPEN |
| 3 | PSRAM feasibility spike, **Gate G1** | OPEN |
| 4 | Production lockstep PSRAM engine and calibration bridge | OPEN |
| 5 | `psram_ctrl`, a drop-in for `sdram_ctrl` | OPEN |
| 6 | Memory map in PSRAM, ROM and boot path, reset gating | OPEN |
| 7 | Full-system simulation on PSRAM, **Gate G2** | OPEN |
| 8 | DDR3 relocation and address guard | OPEN |
| 9 | `Main_MiSTer_ch96` coordination | OPEN |
| 10 | Video, audio and I/O on Chameleon96 | OPEN |
| 11 | Timing closure and resource budget, **Gate G3** | OPEN |
| 12 | Hardware bring-up ladder, **Gate G4** | OPEN |
| 13 | Release, distribution, maintenance | OPEN |

The status column is informational; `LOG.md` is authoritative.

### Step 0 — Baseline, branch, roadmap, verification kit

- **Goal:** a branch to work in, a plan every later step can be checked against, and scripts that keep the plan honest.
- **Changes:** branch `ch96`; `docs/ch96/ROADMAP.md`; `docs/ch96/verify/check_roadmap.py`, `ddr_map_check.py`, `psram_budget.py`, `README.md`, `LOG.md` (all new).
- **Depends on:** none.
- **Exit criteria:** V1-V3 PASS and logged; branch pushed.
- **V1 static [SBX]:** `python3 -I docs/ch96/verify/check_roadmap.py` passes: step blocks complete, every path exists (or is marked `(new)`), source facts match, other-repo facts match when the clones are present.
- **V2 dynamic [SBX]:** `ddr_map_check.py` and `psram_budget.py --check` pass: the hard-coded DDR3 constants equal the DE10 table, the proposed map is inside the free window without overlaps or wrap, and the timing numbers quoted from the project doc are reproduced from the frame model.
- **V3 independent [REV]:** a reviewer agent that did not write the roadmap checks its factual claims against the repositories and reports unsupported or wrong statements, using the prompt in `docs/ch96/verify/review_step0.md`; each finding is fixed or logged.

### Step 1 — Chameleon96 project plumbing and `sys_top` build mode (framework only)

- **Goal:** milestone M1: an RBF that loads on the board with the framework alive (HPS link, menu, OSD, scaler, HDMI, audio path). The Amiga is held in reset, memory is stubbed and DDR3 is switched off (quarantine).
- **Changes:** `Minimig_ch96.qpf`, `Minimig_ch96.qsf` (new): top entity `sys_top`, device `5CSEBA6U19I7`, macros `MISTER_CHAMELEON96=1` (the name the template and `cpc:Amstrad_ch96.qsf` use), `MISTER_FB`, `MISTER_FB_PALETTE` and `MISTER_DISABLE_ALSA=1` (the Chameleon96 convention of `ts2068:` and `pcw:`: no ALSA, so no `spi` atom and no `HPS_LOCATION` line for it), sources `template/sys/pins_ch96.tcl`, `ch96/hps_ch96.tcl` and `files.qip`; `Minimig_ch96.sdc` (new: the DE10 `sys/sys_top.sdc` with root-level names, the `h2f_user1_clk` clock of the template and without the ports and the `spi` clock the board does not have; under D1 `Minimig.sdc` is used unchanged through `files.qip`); `.gitmodules` and `template` (new, submodule at `284e9a9`); `ch96/hps_ch96.tcl` (new: the `uart` and `hdmi_i2c` `HPS_LOCATION` lines, the `build_id.tcl` pre-flow script and `ch96/sys_ch96.qip`); `ch96/sys_ch96.qip` (new: `sys/sys.qip` file list without `sys_top.sdc`; it picks `sys/pll_q<major>.qip`, so only Quartus 13 and 17 are covered, and the `template:sys/pll_q22.qip` that the template carries would have to be copied for a 22.x build, which the pinned 17.0 image does not need); `ch96/sys_top_ports.vh`, `ch96/sys_top_nets.vh`, `ch96/sys_top_fan.vh` (new: pad port list, replacement nets with the loan I/O, PSRAM and LED wiring of `template:sys/ch96_top.sv`, and the template's fan PWM); guarded Chameleon96 deltas in `sys/sys_top.v` (these three includes, the LED map, `clk_50m`, `RAMBASE`, OSD colour, the I2C2 pads, `CLK_100M` and the PSRAM ports of `emu`), `sys/emu_ports.vh`, `sys/sysmem.sv`, `sys/pll_hdmi/pll_hdmi_0002.v` (Appendix C.2); `Minimig.sv` under the macro holds the Amiga in reset (`ch96_hold`, replaced by the calibration status in Step 6), forces `io_wait` to 0 (the host memory-write path of `userio` raises `IO_WAIT` until a host bus cycle of the reset core completes, which Step 1 does not exercise, and a stuck wait would stall the HPS loader; writes that are not throttled can be overwritten inside `userio`, which is harmless while the core is held in reset), gates `DDRAM_RD`/`DDRAM_WE`, ties the PSRAM pads idle and, until Step 6, shows the clocks on the board LEDs (D5 blinks from `clk_sys`, D6 from the 50 MHz HPS clock, D7 is the core PLL lock); `Minimig_ch96.qsf` uses one processor (`quartus_sta` 17.1 crashed in its multi-threaded search on this design); `.github/workflows/ch96-build.yaml` (new: build-only; the release workflow of the template moves to Step 13 because it publishes an RBF on every success); `docs/ch96/hps/0001-chameleon96-minimig-ddr3-addresses.patch` (new: for `main:` at `fdfef05`; moves the shared-folder, drive-sound and A2065 addresses to those of Appendix A).
- **Depends on:** Step 0.
- **Exit criteria:** DE10 `Minimig.qsf` and `Minimig_Q13.qsf` (the second DE10 project, SEED 1, effort 2.0) unchanged and the `Minimig` build unchanged; `Minimig_ch96` builds an RBF; on the board D5 and D6 blink, D7 is lit and, with the patched HPS application, the OSD shows the Minimig menu.
- **V1 static [SBX]:** `python3 -I docs/ch96/verify/check_ch96_project.py` (new; it prints one PASS/FAIL line per check): the DE10 project files are unchanged and the guarded files only gained lines (nothing removed); with the macro off the guarded files preprocess to the baseline text; `Minimig_ch96.qsf` has the planned top entity, device and macros; the ch96 ports equal the pad names of `template:sys/pins_ch96.tcl`, every DE10 port is a ch96 port or an internal net, and every pad is driven by the same signal or slice, every loan I/O bit and every constant is the same as in the instance of `template:sys/ch96_top.sv`; the `emu` and `sysmem_lite` instances match the module ports and the scaler `RAMBASE` is `32'h1E800000`; a small net lint of the ch96-mode `sys_top` (no new undeclared name, duplicate declaration, width mismatch, double driver or net that is read without a driver, calibrated on the DE10 text); the file closure exists and no module name is defined twice; the core name is `Minimig`, the HPS patch carries the addresses of Appendix A and the three LEDs have the bring-up drivers; with the macro on, the guarded blocks equal the template's deltas except for an explicit allowance list (drift check); the SDC uses root-level names; the workflow's scripts exist and its YAML parses.
- **V2 dynamic [QRT]:** CI (`ch96-build.yaml`, job `build`) compiles `Minimig_ch96` (map, fit, assemble) with Quartus 17.0.x and then runs `docs/ch96/verify/ci_check_map.py` on the map report. Strict: 0 errors; the RBF exists; the top-level entity is `sys_top`; `emu:emu` is a direct child of `sys_top` in the hierarchy table. Report-only until Step 11: `docs/ch96/verify/ci_sta_report.tcl` prints how many registers the `emu|` SDC patterns match (the held-in-reset Amiga is trimmed, so only `emu|hps_io|*` is expected to match now) and the timing summary is printed. Job `de10-baseline-map` maps the DE10 project `Minimig` at the head and at the baseline commit `7251946` and requires an identical Analysis & Synthesis resource summary (the window is anchored on its heading and must hold a numeric usage row). Job `static` repeats V1 in CI, and the workflow runs its shell steps with `pipefail`. The parser of the map report is unit-tested here on synthetic report fragments only (`ci_check_map.py --selftest`, 13 cases: indented and full-path names, a table of contents entry and a decoy table before the real one, CRLF, `emu:emu` nested or under a second root, no table); the first CI run confirms the real layout.
- **V3 independent [HW]:** HW-0: with the patched HPS application installed, load the RBF from the menu; D5 and D6 blink and D7 is lit; the OSD appears over HDMI, shows the Minimig menu and navigates with keyboard or joystick; the application is still running a minute later (`ps` lists `MiSTer`). Before the board test, a reviewer agent that did not write the change reads the diff (`docs/ch96/verify/review_step1.md`) and its findings are answered; that review is logged as an extra row, it does not replace the board test.

### Step 2 — Clock plan: single PLL with PSRAM clocks

- **Goal:** one PLL that delivers `clk_114`, `clk_sys`, `clk_ram` and a phase-steppable `clk_cap`, keeps PAL/NTSC switching, and resets the core cleanly on lock loss.
- **Changes:** `rtl/pll_ch96.qip`, `rtl/pll_ch96.v`, `rtl/pll_ch96/pll_ch96_0002.v` (fractional, reconfigurable `altera_pll`, four outputs) with the counter values for R = 5, 6 and 7 in `rtl/ch96_pll_plan.vh`; `rtl/ch96_pll_ctrl.sv` (PAL/NTSC reconfiguration and single `clk_cap` phase steps through `pll_cfg`: the phase steps go through its register 6, so the PLL needs no phase-shift ports; same request/done handshake as `template:sys/psram/psram_dps.sv`); `rtl/ch96_diag.sv` (bring-up screen with the measured clocks, a phase sweep and switch/lock-loss counters, shown while the Amiga is held in reset); `Minimig.sv` instantiates them under `ifdef` (the DE10 `pll` is untouched); `Minimig_ch96.sdc` cuts the path into the phase detector only (the clock groups already cover the new outputs; the capture constraints come with Step 3).
- **Depends on:** Step 1.
- **Exit criteria:** frequencies as planned (Appendix B.2); PAL/NTSC toggling re-locks; the spike question in section 6 (K3) is answered.
- **V1 static [SBX]:** `docs/ch96/verify/check_pll_plan.py` (new): for each ratio recomputes the outputs from `50 MHz x (M + K/2^32) / C` (N counter bypassed, `pll_vco_div` 1) and asserts clk_sys within 1 ppm of 28.375160 MHz (PAL) and 315/11 MHz (NTSC) and of the DE10 PLL (M = 9, K = 343817200 / 702807747; the latter gives 28.636360 MHz), `clk_114` = 4x, `clk_ram` = R x, VCO in range, consistent counter and phase settings, and the same VCO and counters as the table of `psram_budget.py`.
- **V2 dynamic [QRT]:** CI compiles all three ratios with Quartus 17.0.2 (fractional mode, reconfiguration and phase steps together) and reports the PLL placement, the clocks and the clock uncertainty TimeQuest derives for each VCO (the 50 MHz reference is an HPS clock, not an oscillator; its jitter shows up only indirectly, as eye width in Step 3); a Verilator testbench (`rtl/sim/ch96_pll/`, CI job `sim`) checks the PAL/NTSC register writes over 20 switches, the phase sweep, the frequency meters and the video raster against a model of `pll_cfg` (the DE10 system simulation model is left as it is).
- **V3 independent [HW]:** the bring-up screen shows `clk_sys`, `clk_114`, `clk_ram` and `clk_cap` counted against the 50 MHz reference over 1 s; 20 PAL/NTSC toggles in the OSD each add one to the switch and lock-loss counters and the frequencies follow (the Amiga stays in reset in this build).

### Step 3 — PSRAM feasibility spike (Gate G1)

- **Goal:** answer "can PSRAM serve Chip RAM?" with measured data before building the controller.
- **Changes:** `docs/ch96/verify/psram_budget.py` (exists); `rtl/sim/psram_lat/` (new: latency testbench using `template:sys/psram/sim/aps6404l_model.sv`, writing `docs/ch96/verify/psram_latency.csv`, new); a PSRAM test revision `Minimig_ch96_psramtest` (new) with macro `CH96_PSRAM_SPIKE`: two template `psram` instances in lockstep, `psram_cal3`, a pattern/address/random memory tester and a hex overlay, with the Amiga held in reset.
- **Depends on:** Step 2.
- **Gate G1 criteria**, evaluated at each candidate SCLK (5x, 6x, 7x):
  1. calibration passes with a common eye of at least 0.25 T on at least 20 cold power-ups and 20 core reloads;
  2. a 24 h memory test shows zero errors (walking ones, address-in-address, random);
  3. the budget with the **measured** controller overhead leaves at least +10 ns on the chipset 16-bit read and +20 ns on the AGA 64-bit fetch, and the CPU-port read either meets 106 ns or the early-start mitigation of section 6 (F2) is shown feasible;
  4. after a 30 min thermal soak the eye is still at least 0.2 T; the chip marking (SQN or 3SQR) and ambient temperature are recorded.
  One fit that put the capture flops 15+ columns away from the loan I/O lowered the template's PSRAMTest from 192 to 176 MHz (`template:sys/psram/README.md`, "Placement of the pad-facing registers"), so the eye is measured again on the production build (Step 4 V3) and on every released RBF (Step 12, HW-1).
  If no SCLK passes, the decision goes to you with options F1-F4 (section 6).
- **V1 static [SBX]:** `psram_budget.py --check` passes; the table in Appendix B is regenerated from the script and committed; `docs/ch96/verify/deadlines.py` (new) re-derives the three deadlines (106, 141 and 211 ns) from `rtl/sdram_ctrl.v` (request state, capture states 9/11/13/15, the 16-state slot at `clk_114`) and from the CPU bus wrapper and reports any difference from the project doc, which is where the numbers come from today; the criteria above are encoded in `docs/ch96/verify/check_g1.py` (new), which evaluates a measurements file (with the calibrated `cap_sel` of each SCLK) together with `psram_latency.csv` and prints PASS or FAIL per criterion.
- **V2 dynamic [SIM]:** the latency testbench measures clocks from request to valid data for byte reads (the 16-bit lockstep read: one byte per chip), word reads (the 16-bit read on one chip) and 16-bit writes, for every `cap_sel` from 0 to 7, with the template engine's defaults (`LEAN` 0: the budget's `v3` case, extra 10), with the CPC's settings (`LEAN` 2 and `FAST_PATH` 1, which takes a byte read from the early `qvalid`: the `lean` case, extra 4) and at `LEAN` 1 (reported only), and writes the table to `psram_latency.csv`; the 64-bit fetch is measured as the template engine can issue it (two word frames per chip) and only reported, because the budget's 64-bit rows assume one longer frame that only the production engine of Step 4 would have. The test fails if the measured byte-read latency is not non-decreasing in `cap_sel` (Appendix B says why it grows), or if the byte-read extra at `cap_sel` 0 or 1 is larger than the one the budget uses for its case (10 and 4). The README does not say at which `cap_sel` it measured its 26 and 20 clocks, so the table of Appendix B is not assumed to hold at any other: criterion 3 of G1 takes the measured extra at the `cap_sel` that calibration selects at each SCLK (V3). The `ideal` case (extra 0) is the bare frame, a bound the template engine cannot reach (its own read frame is already 2 clocks longer than the bare one), so it is reported, not checked. The testbench also measures the shortest period between two reads in consecutive slots (CE# recovery), data integrity over random traffic, and the reload case with `START_QPI=1`.
- **V3 independent [HW]:** run the PSRAM test revision on the board at each candidate SCLK and record eye width, the calibrated `cap_sel`, errors, temperature and chip marking in `docs/ch96/verify/g1_measurements.csv` (new). A second person or board repeats at least the 6x run if available.

### Step 4 — Production lockstep PSRAM engine and calibration bridge

- **Goal:** the PSRAM side of the memory system: two chips driven in lockstep with calibration, init, reload handling and error counters.
- **Changes:** `rtl/psram/psram_lockstep.sv` (new: reuses two template `psram` instances if G1 allows, otherwise a new minimal-latency engine); `rtl/psram/psram_bridge.sv` (new: calibration owns the ports while busy, retry on a failed sweep, `cal_done`, self-check counters); `Minimig_ch96.qsf` adds `QIP_FILE template/sys/psram/psram.qip` (in the `_ch96.qsf` only, so the DE10 build never sees it) and sources `files_ch96.qip` (new, plain Tcl: sources `template/sys/psram/psram_place.tcl` and calls `psram_place` with the full hierarchical instance paths; with `sys_top` as root they start at `emu:emu\|`, not at `sys_top:sys_top\|` as in the template's example); the pinned LABs come from one good fit in PSRAMTest, so they are re-derived if they collide with the Minimig placement.
- **Depends on:** Step 3 (G1 passed).
- **Exit criteria:** engine passes its testbench and the 24 h memory test on the board.
- **V1 static [SBX]:** `docs/ch96/verify/check_psram_paths.py` (new): instance paths in `files_ch96.qip` match instance names in the RTL; the register names the placement script pins (`pp`, `pn`, `ce_q`, `sio_q`, `oe_q`) still exist in `template:sys/psram/psram.sv`; no duplicate module names; `CHIPS=2`.
- **V2 dynamic [SIM]:** `rtl/sim/psram_engine/tb_lockstep_engine.sv` (new): one million random byte/word/64-bit reads and byte-masked writes against a scoreboard with chip pad delays; cold start (SPI path) and reload (`START_QPI=1`); a failed first sweep triggers a retry; reset in the middle of a frame.
- **V3 independent [HW]:** the Step 3 memory test with the production engine: 24 h, zero errors, 20 cold starts and 20 reloads all calibrate; `template:sys/psram/psram_place_check.tcl` prints per-chip read-capture skew (the template documents about 1.2-1.3 ns when pinned) and passes.

### Step 5 — `psram_ctrl`, a drop-in for `sdram_ctrl`

- **Goal:** replace the SDRAM pin side of `rtl/sdram_ctrl.v` while keeping its contract to the rest of the core: chipset priority and fixed capture instants, CPU read cache with snooping, write buffer with forwarding, `ramready`.
- **Changes:** `rtl/psram_ctrl.sv` (new, same chip and CPU ports as `sdram_ctrl`, Appendix C.1; keeps `cpu_cache_new`); `Minimig.sv` instantiates it as `ram1` under the macro; `Minimig_ch96.sdc` re-derives the multicycle exceptions that assumed `clk_114 : clk_sys = 4 : 1`.
- **Depends on:** Step 4.
- **Exit criteria:** deadline assertions hold over a long randomized run; trace equivalence with the SDRAM controller.
- **V1 static [SBX]:** `docs/ch96/verify/check_ctrl_ports.py` (new): port names, widths and directions on the chip and CPU sides equal `sdram_ctrl`; the slot table in the file header equals the `psram_budget.py` output for the chosen ratio; every SDC exception that mentions `emu|ram1|*` has a written justification.
- **V2 dynamic [SIM]:** (a) assertions that every chip read is valid before the instants where `sdram_ctrl` captured (states 9, 11, 13, 15 converted to ns) over 10 million randomized slots with CPU writes forwarded; (b) a forwarding test modelled on `rtl/sim/sdram/tb_sdram_fwd.sv`; (c) `rtl/sim/cache/tb_cache_snoop.sv` passes unchanged; (d) trace equivalence: identical stimulus into `sdram_ctrl` + `sdram_model.sv` and into `psram_ctrl` + PSRAM model gives identical sequences of `chipRD`, `chip48`, `chipRD2`, `cpuRD`, `ramready` at the sampling instants; (e) bus occupancy: no two PSRAM frames overlap and CE# stays high for at least the recovery time measured in Step 3, for reads, writes (a 16-bit write is a 10-clock frame in lockstep) and CPU line fills, in every slot pattern of the randomized run.
- **V3 independent [REV]:** a reviewer who did not write `psram_ctrl.sv` audits it against the behavioural contract of `sdram_ctrl.v` with a checklist in `docs/ch96/verify/review_psram_ctrl.md` (new): chip priority, write-buffer semantics, forwarding window, cache snoop, reset and `init_done`, no dependency on SDRAM refresh.

### Step 6 — Memory map in PSRAM, ROM and boot path, reset gating

- **Goal:** the 8 MB external-RAM window lives in the PSRAM pair; ROM upload works; the core waits for calibration.
- **Changes:** `Minimig.sv` replaces the Step 1 stubs by the calibration status: `cal_done` releases `reset`, and the minimig `IO_WAIT` output (the loader-wait of `hps_io`, forced to 0 in Step 1) is restored and held high until `cal_done`; the 8 MB window to PSRAM word-address function (4 M words, high byte on chip 1, low byte on chip 2); the decoders in `rtl/memory_router.v`, `rtl/minimig_bankmapper.v` and `rtl/chipdma_arb.v` stay as they are; diagnostic status bits (calibration state, error counters) on the OSD info line; the Amiga's own LEDs are restored; the DDR3 gate gets its own constant, so that releasing the reset does not open DDR3 (Step 8 does); `docs/ch96/memory_map.md` (new).
- **Precondition [HW]:** the HPS application on the SD card carries the address patch of Step 1.
- **Depends on:** Steps 1, 5.
- **Exit criteria:** ROM upload and readback pass in simulation; Kickstart boots to the insert-disk screen on the board.
- **V1 static [SBX]:** `docs/ch96/verify/check_psram_map.py` (new): a Python model of the decoders swept over Amiga addresses for Chip 0.5/1/2 MB, Slow 0-1.5 MB, 256/512 KB Kickstart, extended ROM, Action Replay, HRTmon; asserts one PSRAM word per distinct byte, all inside the 8 MB window, and that the upload addresses (`0x780000`, `0x7C0000`, `0x600000`, `0x280000`, `0x210000`) land on the expected rows. The same address list drives the readback of V2, so an error in the model or in the RTL shows up as a mismatch there.
- **V2 dynamic [SIM]:** CPU-halted write of a 512 KB image and chip-bus readback compare, with the readback also visiting every address of the `check_psram_map.py` list; the core stays in reset and `io_wait` stays high until `cal_done`; a mid-run PLL lock loss re-runs calibration and the core restarts.
- **V3 independent [HW]:** HW-2: upload a Kickstart through the HPS application without a hang, reach the insert-disk screen, and read the Chip RAM size from a system-information tool.

### Step 7 — Full-system simulation on PSRAM (Gate G2)

- **Goal:** the whole core, with the real CPUs, on the PSRAM model produces the same results as on the SDRAM model.
- **Changes:** `rtl/sim/system/psram_model.sv` (new, two `aps6404l_model` instances behind the pad interface); `rtl/sim/system/build.sh` option `PSRAM=1`; a CI job `sim` (new) that installs Verilator and GHDL and runs the tests.
- **Depends on:** Steps 5, 6.
- **Exit criteria (G2):** all tests pass on both backends; chip-bus traces equal.
- **V1 static [SBX]:** `docs/ch96/verify/check_sim_manifest.py` (new): the test list in `rtl/sim/system/run_tests.sh` equals the baseline plus the new tests; `tb_top.sv` instantiates both PSRAM chips; no test has been disabled.
- **V2 dynamic [SIM]:** `run_tests.sh` prints ALL PASSED on SDRAM and on PSRAM. Today it runs `t_ar` (Action Replay) and `t_hrt` (HRTmon) on CPU 0 (fx68k) and CPU 3 (TG68K), 300 ms of simulated time each. Two tests are added: `rtl/sim/system/asm/t_bpl.s` (new: AGA 64-bit bitplane fetch of a known pattern from Chip RAM) and `rtl/sim/system/asm/t_chipmem.s` (new: Chip and Slow RAM fill and verify by CPU and blitter). `tb_top.sv` gets a trace option that logs every chip-bus read (time, address, data), and `rtl/sim/system/trace_cmp.py` (new) compares the SDRAM and PSRAM logs: same addresses, same data. A boot to the insert-disk screen needs a Kickstart ROM, which cannot be put in CI; it is the manual check in Step 6 V3.
- **V3 independent [REV]:** the CI `sim` job on a clean checkout and a re-run by a reviewer produce the same results; a waveform review of the first 100 us (init, calibration, first accesses).

### Step 8 — DDR3 relocation and address guard

- **Goal:** every DDR3 access of the core lands in the free window; nothing can reach Linux memory.
- **Changes:** `rtl/ddr_map.vh` (new, the only place with DDR3 bases; `` `ifdef MISTER_CHAMELEON96 `` selects the ch96 or the DE10 values); `rtl/ddram_ctrl.v` (region decode and the literal `{3'b001, ra_next}` prefix), `rtl/rtg_blit.v` (`localparam RTG_DDR_WORD_BASE`), `rtl/drive_sounds.v` (default of the parameter `DS_BASE`), `rtl/A2065/a2065_ddr3_mailbox.v` (`localparam DDR3_BASE`); a window guard in `ddram_ctrl` that blocks any address outside the map, returns ready, and sets a sticky error bit; in `Minimig.sv` the RTG framebuffer base (`FB_BASE`, driven from `rtg_base` at line 785 of the baseline) is translated so the Amiga driver stays unchanged, and `fastramcfg` (`memcfg[6:4]`, line 390) is clamped so that the 256 MB and 384 MB Zorro III codes (4 and 5 in `rtl/cpu_wrapper.v`: code 4 is one 256 MB card, code 5 a 256 MB card followed by a 128 MB card, `:778` and `:853-863`; code 6 is one 128 MB card; a 68000 or EC020 turns any of them into 8 MB of Zorro II, `:812`) act as the 128 MB code (6): a setting saved on a DE10 cannot configure memory that does not exist (the menu entries themselves are in `main:`, Step 9; `rtl/userio.v` receives the setting from the HPS). DDR3 quarantine from Step 1 is lifted here.
- **Depends on:** Step 1 (simulation part), Step 6 (hardware part).
- **Precondition [HW]:** before the first DDR3 access from this core on the board, `cat /proc/iomem` shows the `no-map` reservation at `0x10000000-0x1FFFFFFF` (the project doc points at a comment "Linux capped at 464MB" in `main:video.cpp` that would say otherwise). Met on 2026-12-25 on the board: `/proc/iomem` lists System RAM as `00000000-0fffffff` only, so Linux does not use the top 256 MiB.
- **Exit criteria:** simulations pass with the new map and the guard; Linux survives a full Fast RAM and RTG exercise on the board.
- **V1 static [SBX]:** `ddr_map_check.py` extended: no DE10 constant remains in the RTL (`{3'b001, ra_next}`, `29'h04e00000`, `10'h09E`, `29'h03FE0000`), `ddr_map.vh` is the only definition, the guard is instantiated, and the printed new constants equal the ones in the source.
- **V2 dynamic [SIM]:** `rtl/sim/rtg_ddr`, `rtl/sim/rtg_blit`, `rtl/A2065/sim` and the system tests pass with the new map; `ddr3_model.sv` gets window assertions (any access outside fails the test); a negative test forces a bad address and shows it blocked and flagged; a configuration test sets `fastramcfg` to 4 and 5 and shows the same board as code 6.
- **V3 independent [HW]:** an Amiga-side memory test over all Fast RAM and RTG video memory, drive sounds and the shared folder; afterwards Linux is healthy (`dmesg` clean, `md5sum` of a 64 MB file in `/tmp` equal before and after, `/proc/iomem` shows the reservation as documented).

### Step 9 — `Main_MiSTer_ch96` coordination

- **Goal:** the HPS application agrees with the core on every DDR3 address and menu.
- **Changes (in `main:`, not in this repo):** shared-folder, drive-sound and A2065 addresses (the Step 1 patch `docs/ch96/hps/0001-chameleon96-minimig-ddr3-addresses.patch`, here moved into a branch of `main:`); the Fast RAM menu (add 128 MB Zorro III, remove 256/384 MB); any SDRAM-presence or size check that the Minimig support code depends on (the board never reports SDRAM; `hps_io` forwards a size word on command `0x31`, `sys/hps_io.sv:582`, which the core does not read at the baseline); every Minimig settings page, for items that refer to absent hardware (analog video, SD-card SPI, user port and SNAC, SDRAM): the core's config string has none (D6), the pages come from `main:`; the RTG driver base if D4 falls back to patching the driver.
- **Depends on:** Step 8.
- **Exit criteria:** a pull request or branch in `main:` (your fork or teiram's) builds and works with the Step 8 RBF.
- **V1 static [SBX]:** a script greps the `main:` tree for every DE10 base (`0x27000000`, `0x27800000`, `0x27FF4000`, `0x1FF00000`, `0x28000000`, `0x30000000`) and lists each hit with file and line; the expected result after the change is none or a compile-time conditional.
- **V2 dynamic [CI]:** the ARM cross-build of the `main:` branch passes; the diff is limited to constants and menu entries.
- **V3 independent [HW]:** shared-folder listing works; floppy drive sounds play; the Fast RAM menu offers only valid sizes; the A2065 setup opens with a USB Ethernet adapter; no settings page offers analog video, SD-card SPI or SNAC, or the entry is documented as inactive.

### Step 10 — Video, audio and I/O on Chameleon96

- **Goal:** everything the user sees, hears and touches works through the framework, and the core's own menu points at no hardware the board lacks (the HPS application's pages are reviewed in Step 9).
- **Changes:** no change to the config string (D6). `Minimig.sv` is changed so that in ch96 mode it takes nothing from a user port: `snac_port` is forced to 0 and `USER_IN` is replaced by the inactive value `7'h7F` at its three uses (the raw read for the SNAC joystick at `:942`, and the `|snac_port ? 7'h7F : USER_IN` selections for `minimig` at `:1119` and for `mt32pi` at `:1419`), because the template's `ch96_top` leaves `USER_IO` unconnected (`template:sys/ch96_top.sv:135`), so the framework does not define what `USER_IN` reads; `USER_OUT` is unused. A user-port or SNAC setting saved on a DE10 therefore changes nothing on the board (the core still resets when it changes, `Minimig.sv:1437-1438`); the `SDRAM_*` and `SD_*` ports of `emu` stay tied off as in Step 1; `status_menumask` stays as at the baseline (`Minimig.sv:79`); confirm `VGA_SCALER = FB_EN` (`Minimig.sv:157`) and the RTG framebuffer path with the relocated base; the 74.25 MHz pixel-clock framework variant; audio through the I2S path.
- **Depends on:** Steps 1, 8.
- **Exit criteria:** PAL and NTSC, scandoubler and scaler modes, RTG at 8/16/24/32 bpp, Paula audio, CD audio and drive sounds all work on the board.
- **V1 static [SBX]:** `docs/ch96/verify/check_conf_str.py` (new): the `CONF_STR` of `Minimig.sv` equals the baseline's and still has no `H`/`h` flags or entries for absent hardware (D6); `status_menumask` is driven as at the baseline; in ch96 mode `snac_port` is forced to 0 and `USER_IN` appears only as the constant `7'h7F`; the other ports of absent hardware (`SDRAM_*`, `SD_*`, `USER_OUT`) appear only in tie-offs or guarded blocks.
- **V2 dynamic [QRT]:** timing reports for the video and audio clock domains are clean; the pixel clock and audio clocks appear as planned in `report_clocks`.
- **V3 independent [HW]:** HDMI picture and mode switching in PAL and NTSC; RTG screen modes; audio from Paula, CD-DA and drive sounds; USB keyboard, mouse and joystick.

### Step 11 — Timing closure and resource budget (Gate G3)

- **Goal:** a build that meets timing in all Quartus models and fits with margin.
- **Changes:** `Minimig_ch96.sdc` completed (the `emu|` exceptions of `Minimig.sdc`; the PSRAM rules of `template:sys/psram/README.md` item 6: a false path from the capture clock `clk_cap`, and a setup-2/hold-1 multicycle from the core clock to `clk_ram` only if the bridge uses level-held strobes, as `cpc:Amstrad_ch96.sdc` does from its C0 clock to its C1 clock for its CPU-side memory strobes, plus a false path to the calibration clock detector as in the CPC); placement script hook; fitter seeds (the DE10 project `Minimig.qsf` already needs `SEED 24` and `PLACEMENT_EFFORT_MULTIPLIER 8.0`; `Minimig_Q13.qsf` uses 1 and 2.0).
- **Depends on:** Steps 7 (G2), 8, 10 (and through them 5 and 6).
- **Exit criteria (G3):** no negative slack in any clock at the slow models; resource use below the proposed budget (ALMs 85 %, M10K 80 %: my proposal, not a template rule); three seeds all clean.
- **V1 static [SBX]:** `docs/ch96/verify/check_sdc.py` (new): every collection in both SDC files resolves in the CI log (non-empty), every exception has a comment, and the resource table parsed from the Quartus report is under the budget.
- **V2 dynamic [QRT]:** full CI compile; the template workflow refuses to publish an RBF with negative setup slack; the timing summary is archived; three seeds.
- **V3 independent [HW]:** the timing-clean RBF repeats rungs HW-2 and HW-3 (Step 12) on silicon.

### Step 12 — Hardware bring-up ladder (Gate G4)

- **Goal:** the core works on the board, repeatably, for people other than the author.
- **Rungs:** HW-0 framework alive (Step 1); HW-1 PSRAM calibration (common eye, cold power-ups and reloads) and 24 h memory test (Steps 3-4), repeated on every released RBF; HW-2 Kickstart reaches the insert-disk screen; HW-3 ADF boot with sound, keyboard and mouse; HW-4 AGA title or demo for 30 min without glitches (64-bit fetch); HW-5 Fast RAM, RTG (P96), hard-disk image, optional CD32/CDTV; HW-6 soak: 8 h stress, 20 cold boots, 20 resets, PAL/NTSC toggles.
- **Depends on:** Steps 6, 8, 10, 11.
- **Exit criteria (G4):** all rungs pass twice and are reproduced by a second person.
- **V1 static [SBX]:** `docs/ch96/verify/check_log.py` (new): `LOG.md` has a row per rung with the RBF's sha256, the commit and the date, and none is missing.
- **V2 dynamic [HW]:** every rung repeated after a cold power-off with a different SD card or RBF seed.
- **V3 independent [HW]:** a second board owner reproduces HW-2 to HW-4 with the released RBF and logs the results.

### Step 13 — Release, distribution, maintenance

- **Goal:** users install it with `update.sh`; maintainers can keep it current.
- **Changes:** `.github/workflows/ch96.yaml` (new: calls `teiram/Template_MiSTer_ch96/.github/workflows/ch96-core.yml@master` with `revision: Minimig_ch96`, `core: Minimig`, `branch: ch96`; it commits and publishes the RBF, so it is added only here; Step 1 has the build-only `ch96-build.yaml`); `releases/Minimig_<YYYYMMDD>_ch96.rbf` through the CI; `[Minimig]` entry in `dist:sources.ini` (`repo = Maverick-Shark/Minimig-AGA_MiSTer`, `branch = ch96`); README section for the port; a documented upstream procedure (merge `MiSTer` into `ch96`, or rebase; open question 5; hot spots: `Minimig.sv`, `sys/`, `rtl/ddram_ctrl.v`, `rtl/rtg_blit.v`); template bump policy.
- **Depends on:** Step 12.
- **Exit criteria:** a clean install picks up the core; the CI workflow works (manual and push triggers; nightly only from the default branch); a dry-run merge is clean outside the documented hot spots.
- **V1 static [SBX]:** a script checks the RBF name against the pattern the distribution's `dist:tools/build_db.py` accepts, the `dist:sources.ini` stanza syntax, the workflow YAML and the README links.
- **V2 dynamic [CI]:** the workflow runs end to end (submodule bump, build, timing gate, RBF commit) and the DE10 project `Minimig` still builds.
- **V3 independent [HW]:** install through the distribution's installer on a clean SD card, run `update.sh`, find Minimig in `_Computer`, boot it; a dry-run merge of the latest upstream `MiSTer` is reviewed.

## 6. Gates, critical path and risks

| Gate | After | Question | If it fails |
|---|---|---|---|
| G1 | Step 3 | Can PSRAM meet the Amiga chip-bus deadlines at a calibratable clock? | Decide among F1-F4 |
| G2 | Step 7 | Does the whole core on PSRAM behave exactly like on SDRAM in simulation? | Fix before any hardware time is spent on Steps 11-12 |
| G3 | Step 11 | Does it meet timing and fit? | Reduce features, seeds, floorplanning |
| G4 | Step 12 | Does it work on real boards for other people? | Back to the failing step |

Critical path: 0, 1, 2, 3 (G1), 4, 5, 6, 7 (G2), 11 (G3), 12 (G4), 13. Steps 8, 9 and 10 form their own chain (9 and 10 follow 8). Their static, simulation and CI checks can run beside Steps 2-7 once Step 1 is done; their Quartus and hardware checks (Step 10 V2, the V3 of each, and the precondition of Step 8) need a full build that boots from PSRAM and wait for Step 6, so the chain closes only after Step 6; it joins at Step 11.

Fallbacks if G1 fails (to be chosen by you, not by me):

- **F1** run PSRAM faster (7x, 198.6 MHz, far above the template's 144 MHz guidance and the chip ratings in section 2.4), accepting a smaller eye and a thermal limit; this needs your yes to D3;
- **F2** start CPU reads early (the CPU bus bridge grants the CPU about 70 ns before its slot, project doc): this would relax the 106 ns CPU deadline; it needs a simulation against the real CPU wrapper timing;
- **F3** predictive prefetch for sequential DMA streams (bitplane, copper, audio) into BRAM line buffers; a large design change;
- **F4** reduced profile: at most 256 KB Chip RAM in block RAM (about 417 KB of block RAM is free) with ROM and other RAM in PSRAM through the CPU port, which has a ready signal; OCS-class only.

| Risk | Likelihood / impact | Mitigation | Step |
|---|---|---|---|
| K1 PSRAM too slow for Chip RAM | high / high | G1 first; F1-F4 | 3 |
| K2 PSRAM above its rated clock is fragile (temperature, chip lot) | high / medium | eye margin and thermal criteria; record chip marking | 3, 12 |
| K3 Fractional PLL + dynamic phase shift + reconfiguration may not be allowed together in Quartus 17.0.2. Intel's AN 661 describes fractional-PLL reconfiguration for 28 nm devices, and the template's phase-shift step is 1/8 of the VCO period. | answered in Step 2 | Quartus 17.0.2 builds the fractional, reconfigurable PLL for R = 5, 6 and 7 with the planned counters and meets timing; phase steps go through register 6 of the reconfiguration IP (logical counter index, as for Quartus 13.1 and later). That the steps move `clk_cap` on the chip is Step 2 V3. | 2 |
| K4 DE10 DDR3 addresses wrap into Linux memory | certain until Step 8 / high | DDR3 quarantine from Step 1, hardware guard in Step 8 | 1, 8 |
| K5 Timing closure (the DE10 build already needs seed 24 and effort 8.0) | medium / high | multiple seeds, placement script, SDC review | 11 |
| K6 Guarded `sys/` drifts from the template (nightly bumps) | medium / medium | drift check script, pinned submodule, gated bumps | 1, 13 |
| K7 No Quartus, simulator or board in the authoring session | certain / medium | CI jobs `sim` and `ch96`; steps stay OPEN until logged | all |
| K8 Upstream moves fast (3 commits in 2 days, one touching the DDR3 path) | high / medium | upstream policy (open question 5); re-run the Step 8 checks after each upstream merge | 13 |
| K9 `main:` divergences | medium / medium | Step 9 script and review | 9 |
| K10 PSRAM mode left over from a previous core | medium / medium | cold and reload tests (template rule) | 4, 12 |
| K11 Kickstart ROMs cannot be redistributed | certain / low | tests use an open replacement or your local ROM | 7 |
| K12 The chip-bus deadlines (106, 141 and 211 ns) are taken from the project doc and were not re-derived from the RTL in this session | medium / high | `docs/ch96/verify/deadlines.py` (new) in Step 3 V1; measured margins at G1 | 3 |

## 7. Assumptions and open questions

Assumptions made without asking (A1-A6): A1 "Chameleon69" means Chameleon96. A2 The PSRAM reference core is the Amstrad CPC one, not PCW. A3 D1 literal reading (see below). A4 The DE10 build must keep working. A5 "Three-step verification" means V1/V2/V3 as defined in section 4. A6 Nobody checks in during the session, so decisions are taken with a default and a fallback.

Open questions (none blocks Step 1):

1. **D1:** do you want the literal `sys_top` top (default; more work, keeps `Minimig.sdc`) or the template's `ch96_top` as in your TS2068 port (less work, SDC prefixes)?
2. **D3:** may the PSRAM run above its rated clock if the data supports it?
3. **D4:** is Fast RAM limited to Zorro III 128 MB or Zorro II 8 MB acceptable? Do you want Zorro II RAM in PSRAM (the upper half of each chip is free) rather than DDR3 (assessment in Appendix A.2)?
4. **Hardware:** who runs the `[HW]` checks, and is there a second board for V3?
5. **Upstream policy:** merge or rebase `MiSTer` into `ch96`? The template's reusable workflow merges an `upstream` branch nightly (a conflict stops the run), which fits a merge policy. GitHub runs scheduled workflows only from the default branch, so a `ch96` branch needs push or manual triggers, or a different default branch, for nightly builds.

## Appendix A: DDR3 map

Generated by `python3 -I docs/ch96/verify/ddr_map_check.py`.

**DE10 bases on a 512 MiB controller (26-bit word address):**

| Region | DE10 byte base | Controller sees | Lands in |
|---|---|---|---|
| A2065 board RAM + mailbox | `0x1FF00000` | `0x1FF00000` | scaler buffers (always live) |
| RTG video memory | `0x27000000` | `0x07000000` | Linux memory |
| Drive sounds | `0x27800000` | `0x07800000` | Linux memory |
| Shared folder buffer | `0x27FF4000` | `0x07FF4000` | Linux memory |
| Zorro III RAM, 128 MB | `0x28000000` | `0x08000000` | Linux memory |
| Zorro II Fast RAM (8 MiB) | `0x30000000` | `0x10000000` | free window (by accident) |
| Zorro III RAM, 256 MB | `0x30000000` | `0x10000000` | the whole 256 MiB reservation: C64/ao486 areas, framebuffers and scaler buffers |

**Proposed ch96 map (inside `0x10000000-0x1B7FFFFF`):**

| Region | Byte range | Size | New RTL constant |
|---|---|---|---|
| Zorro III RAM, 128 MB | `0x10000000-0x17FFFFFF` | 128 MiB | (decoder, Step 8) |
| Zorro II Fast RAM (8 MiB) | `0x18000000-0x187FFFFF` | 8 MiB | (decoder, Step 8) |
| RTG video memory | `0x19000000-0x197FFFFF` | 8 MiB | `RTG_DDR_WORD_BASE = 29'h03200000` |
| Drive sounds | `0x19800000-0x19BFFFFF` | 4 MiB | `DS_BASE = 10'h066` |
| Shared folder buffer | `0x19FF4000-0x19FF5FFF` | 8 KiB | (decoder, Step 8) |
| A2065 board RAM + mailbox | `0x1A000000-0x1A00FFFF` | 64 KiB | `DDR3_BASE = 29'h03400000` |

Total 148.07 MiB of the 184 MiB window.

### A.1 Which part of Minimig lives above 512 MB

| Item | DE10 address | Used by | Chameleon96 | What changes |
|---|---|---|---|---|
| Scaler buffers (framework) | `0x20000000` | `sys/sys_top.v` | `0x1E800000` | done in Step 1 |
| Menu framebuffer (framework) | `0x22000000` | `main:video.cpp` | `0x1D000000` | done in the ch96 application |
| RTG video memory, 8 MB | `0x27000000` | `rtl/ddram_ctrl.v` (decode in `rtl/memory_router.v`), `rtl/rtg_blit.v`, the scaler through `FB_BASE`, the Amiga driver (`extra/rtg_driver/MiSTer.card.asm`, `FB_BASE EQU $27000000`) | `0x19000000` | Step 8: core constants; translate `FB_BASE` so the driver stays unchanged |
| Floppy drive sounds, 4 MB | `0x27800000` | `rtl/drive_sounds.v`, `main:` | `0x19800000` | `main:` patch; core in Step 8 |
| Shared folder buffer, 8 KB | `0x27FF4000` | `rtl/ddram_ctrl.v` (Amiga `$DD4000`), `main:` (read on every loop) | `0x19FF4000` | `main:` patch; core in Step 8 |
| Zorro III Fast RAM, 128 MB | `0x28000000` | `rtl/ddram_ctrl.v` | `0x10000000` | Step 8 |
| Zorro II Fast RAM, 8 MB | `0x30000000` | `rtl/ddram_ctrl.v` | `0x18000000`, or PSRAM (A.2) | Step 8 |
| Zorro III Fast RAM, 256 and 384 MB | `0x30000000` | `rtl/ddram_ctrl.v` | does not fit | Step 8 clamps the setting |

Below 512 MB Minimig has one DDR3 item of its own, the A2065 mailbox (`0x1FF00000`, `rtl/A2065/a2065_ddr3_mailbox.v` and `main:`). It is the only one moved without being forced to: it lies in the scaler window that `DDR_MAP.md` says never to use. The scaler frames of this core end far below it, so keeping the address is possible. Chip, Slow, Kickstart, extended ROM and Action Replay are not in DDR3 (SDRAM on DE10, PSRAM here).

### A.2 Fast RAM in PSRAM: assessment

- **Capacity: it fits exactly.** The pair holds 16 MB: the 8 MB external-RAM window (at most 5.5 MB of real data) plus 8 MB of Zorro II Fast RAM. That is the AGA set-up the upstream README recommends (68EC020, 2 MB Chip, 8 MB Fast); its ECS set-up uses no Fast RAM. Zorro III (128 MB) stays in DDR3.
- **Speed (model of Appendix B, lean case, lockstep), against the 141 ns slot:**

| PSRAM clock | 16-bit read | 2-word read | 4-word line fill |
|---|---|---|---|
| 5x (141.9 MHz) | 141 ns | 155 ns | 183 ns |
| 6x (170.3 MHz) | 117 ns | 129 ns | 153 ns |
| 7x (198.6 MHz) | 101 ns | 111 ns | 131 ns |

  At 5x and 6x a cache-line fill needs two free slots (about 282 ns). HPS DDR3 takes about 200 ns for a single read (`DDR_MAP.md`), and `rtl/ddram_ctrl.v` prefetches.
- **Contention:** Fast RAM in PSRAM waits behind chipset DMA. On a real Amiga, and in the DE10 build (DDR3), it never does.
- **Work:** send Zorro II hits to `psram_ctrl` instead of `ddram_ctrl`, including the DMA path to Fast RAM in `rtl/chipdma_arb.v`; widen its address to 16 MB; keep the frames of a line fill inside free slots.
- **Recommendation:** Fast RAM in DDR3 first (Step 8, constants only, same behaviour as DE10). Add PSRAM Fast RAM as a build option after Step 7, once G1 has measured the real latency.

## Appendix B: PSRAM timing budget

Generated by `python3 -I docs/ch96/verify/psram_budget.py` (PAL; `--ntsc` for NTSC). Model: read frame = 2 command + 6 address + 6 wait + data clocks, data = 2 clocks per byte per chip, so the bare frames are 16 and 22 clocks for the 16-bit and 64-bit reads in lockstep and 18 and 30 on one chip; `ideal` adds 0 clocks, `lean` adds 4 (the CPC fast path: byte read 20 clocks against a bare frame of 16), `v3` adds 10 (the template default: 26 clocks). Deadlines are from the project doc and are re-derived in Step 3. The extras were measured on byte reads and are applied to every frame size, and the template engine's frames carry at most a word per chip, so the 64-bit rows also assume one longer frame from the production engine (Step 4): every row is a model until Step 3 measures it.

The extras are the template README's byte-read figures (26 clocks by default, 20 with `LEAN=2` and the CPC's `FAST_PATH` bridge) minus the bare 16-clock byte frame, so they include the bridge's own registers. In `template:sys/psram/psram.sv` the engine's read frame is already 2 clocks longer than the bare one (18 clocks for a byte, 20 for a word; its write frames are bare: 10 and 12), the result drain is a fixed 5 clocks at `LEAN` 0 and `2 + cap_sel/2` otherwise, and CE# stays low 1-3 clocks longer for `cap_sel` >= 2, so the real extra moves with the calibrated capture phase; Step 3 measures it. The README does not say at which `cap_sel` its 26 and 20 clocks were measured, and in `template:sys/psram/psram.sv` the latency depends on it twice. The frame, and with it `ready`, lasts `len + rd_ext + drain` clocks, with `rd_ext` 0, 0, 1, 1, 2, 2, 3, 3 for `cap_sel` 0 to 7 (`psram.sv:260-266`) and the drain as above (`:489-494`). The early byte result (`qvalid`, `psram.sv:74-77`), which the CPC's `FAST_PATH` takes instead of waiting for `ready` (`cpc:rtl/ram_bridge.sv:86-91` and `:709-712`), fires `1 + cap_sel/2` clocks after the capture enable at `LEAN` 2 (`psram.sv:117-119` and `:500`), one clock later for every second `cap_sel` step. From `cap_sel` 0-1 to 6-7 the early result therefore arrives 3 clocks later (21 ns at 5x, 15 ns at 7x), and `ready` arrives 3 clocks later at `LEAN` 0 and 6 clocks later at `LEAN` 1 and 2. The `lean` and `v3` extras above are the README's; they hold at the `cap_sel` it was measured at, and Step 3 measures them for every `cap_sel`. Not modelled here: the CE# high time between two frames (the engine only ever lengthens it as `cap_sel` grows) and writes. A 16-bit write returns no data; in lockstep it is a 10-clock frame (2 command + 6 address + 2 data, 70 ns at 5x; the project doc's single-chip figure is 12 clocks, 85 ns), so the question for it is bus occupancy, not a deadline (Step 5 V2 (e)).

### B.1 Margin in ns (positive = data is early enough)

| Case | Deadline | SCLK 5x (141.9 MHz) | 6x (170.3 MHz) | 7x (198.6 MHz) |
|---|---|---|---|---|
| CPU 16-bit read, lockstep, ideal | 106 ns | -7 | +12 | +25 |
| CPU 16-bit read, lockstep, lean | 106 ns | -35 | -11 | +5 |
| Chipset 16-bit read, lockstep, ideal | 141 ns | +28 | +47 | +60 |
| Chipset 16-bit read, lockstep, lean | 141 ns | 0 | +24 | +40 |
| Chipset 16-bit read, one chip, lean | 141 ns | -14 | +12 | +30 |
| AGA 64-bit fetch, lockstep, ideal | 211 ns | +56 | +82 | +100 |
| AGA 64-bit fetch, lockstep, lean | 211 ns | +28 | +58 | +80 |
| AGA 64-bit fetch, one chip, lean | 211 ns | -29 | +11 | +40 |

Reading (lean, lockstep): at 5x there is no margin on the chipset read (0 ns) and the CPU read misses by 35 ns; 6x gives +24 ns on the chipset read and +58 ns on the AGA fetch but still misses the CPU read by 11 ns, which an early start (F2) would have to cover; 7x (198.6 MHz) meets all three, but it is above the 192 MHz the template reached on PSRAMTest. The `lean` rows use the README's 20 clocks, whose `cap_sel` is not stated, and treat every read as an early-result read. A higher calibrated `cap_sel` costs an early result one clock (7.05 ns at 5x, 5.03 ns at 7x) per two steps of `cap_sel`, and a read that waits for `ready` two clocks per two steps at `LEAN` 1 and 2 (`rd_ext` and the drain both grow), so every `lean` margin shrinks by that much.

The CPC core, the only proven integration, runs its PSRAM at 128 MHz. At that clock a lean lockstep controller misses the chipset read by 15 ns, and even an ideal one misses the CPU read by 19 ns (the script prints this column).

Minimum SCLK for a lockstep read, from the script: CPU read (106 ns): 151 MHz ideal, 189 MHz lean, 245 MHz with the template default (`v3`); chipset read (141 ns): 114, 142 and 184 MHz.

### B.2 Single-PLL plans (PAL; VCO range 600-1434 MHz assumed for the -I7 grade, to be confirmed in Step 2)

| R = SCLK / clk_sys | VCO (MHz) | C_sys / C_114 / C_ram | DPS step | Steps per `clk_ram` period |
|---|---|---|---|---|
| 5 | 1135.01 | 40 / 10 / 8 | 110 ps | 64 |
| 6 | 681.00 | 24 / 6 / 4 | 184 ps | 32 |
| 6 | 1021.51 | 36 / 9 / 6 | 122 ps | 48 |
| 6 | 1362.01 | 48 / 12 / 8 | 92 ps | 64 |
| 7 | 794.50 | 28 / 7 / 4 | 157 ps | 32 |

The VCO column is C_sys x clk_sys, the oscillator frequency that the DPS step (1/8 of its period, `template:sys/psram/psram_dps.sv`) and the VCO range refer to. In the generated IP the C counters can be half of the C values listed here when `pll_vco_div` is 2: the DE10 PLL (`rtl/pll/pll_0002.v`) has M = 9 (`m_cnt_hi_div` 5 + `m_cnt_lo_div` 4), C0 = 4, C1 = 16 (2 + 2 and 8 + 8), `pll_vco_div` = 2 and `pll_output_clk_frequency` 454.002559 MHz, half of the 908.005 MHz (32 x clk_sys) that this table's convention calls the VCO, and the template's `pll_hdmi_0002.v` also has `pll_vco_div` = 2. Step 2 V1 reads both fields.

## Appendix C: Integration points

### C.1 Ports of `rtl/sdram_ctrl.v` that `psram_ctrl` must keep

System: `sysclk`, `c_7m`, `reset_n`, `cache_rst`, `cache_inhibit`, `cpu_cache_ctrl[3:0]`, `dcache_sw_en`. Chip side: `chipAddr[24:1]`, `chipL`, `chipU`, `chipRW`, `chipDMA`, `chipWR[15:0]`, `chipRD[15:0]`, `chip48[47:0]`, `chip32`, `chipWR2[15:0]`, `chipRD2[15:0]`. CPU side: `cpuAddr[24:1]`, `cpuCS`, `cpustate[1:0]`, `cpuL`, `cpuU`, `cpuWR[15:0]`, `cpuRD[15:0]`, `ramready`. The SDRAM pins (`sd_*`) are replaced by the PSRAM pad interface.

### C.2 Chameleon96 deltas of the framework (template versus the fork's `sys/`)

| File | Delta |
|---|---|
| `sys/sys_top.v` | `clk_50m` output from the HPS clock; PSRAM and PSRAM2 ports; fan PWM and the Chameleon LED mapping; scaler `RAMBASE 32'h1E800000`; OSD colour parameter; `CLK_100M` into `emu`; in D1 mode also the pad ports and the body of `template:sys/ch96_top.sv` (here in `ch96/*.vh`). The template is older than the fork in two places and those are not copied: the fork keeps the registered audio outputs and the `LFB_*` ports |
| `sys/emu_ports.vh` | `CLK_100M` and the PSRAM ports added (`LFB_*` stays) |
| `sys/sysmem.sv` | `clk_50m` / `h2f_user1_clk` |
| `sys/pll_hdmi/pll_hdmi_0002.v` | pixel clock 74.25 MHz instead of 148.5 MHz (counter settings change with it) |
| `sys/sys.qip` | `sys_top.sdc` is not included in the Chameleon96 build (`ch96/sys_ch96.qip`, `Minimig_ch96.sdc`) |
| `sys/sys.tcl` | not used by the Chameleon96 build; `ch96/hps_ch96.tcl` has the `uart` and `hdmi_i2c` locations only (`MISTER_DISABLE_ALSA=1` removes the `spi` atom, as in `ts2068:` and `pcw:`; `template:sys/hps_ch96.tcl` still places it) |
| `sys/arcade_video.v`, `sys/hps_io.sv` | differences exist but are not needed by Minimig (arcade DDR3 base; a template-version lag in `hps_io`) |

## Appendix D: Sources

- Repositories as in section 2.1; `template:Readme.md`, `template:sys/psram/README.md`, `template:sys/ch96_top.sv`, `cpc:Amstrad_ch96.qsf`, `cpc:Amstrad_ch96.sdc`, `ts2068:TS2068_ch96.qsf`.
- Project docs: `DDR_MAP.md`, `DOCUMENTACION_microSD.md`, `claude/minimig-de10-vs-chameleon96.md`, `claude/minimig-aga-memory-map.md`.
- Intel, AN 661 "Implementing Fractional PLL Reconfiguration with Altera PLL and Altera PLL Reconfig IP Cores": https://www.intel.com/content/www/us/en/docs/programmable/683640/current/design-considerations.html
- APS6404L datasheets (rated clocks): see the project doc `claude/minimig-de10-vs-chameleon96.md`.
