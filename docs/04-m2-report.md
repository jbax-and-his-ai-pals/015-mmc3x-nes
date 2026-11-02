# M2 report: mapper and test ROM

*Written 2026-11-01. Covers phases [A] and [B] of [spec v0.2](spec-v0.2.md). Committed in both repos (see the end of this report).*

## Outcome

- **Mapper:** `Mmc6x` (NES 2.0 mapper 3840) is built into our Mesen2 fork.
- **Oracle:** every test screen matches the oracle frame for frame. The one exception is the palette-policy visual screen, which is not compared by design (see below).
- **Other checks:**
  - mid-frame save states round-trip
  - the connector-rule check passes, and runs on every Mesen build
  - behavior checks A–G pass: STATUS bits, suppression, line cap, soft reset, ID read
- **One command** reruns everything (about 10 seconds):

```bash
python tools/oracle/run-oracle.py
```

| Check | Result |
|---|---|
| 6 oracle-compared screens, plus 2 variants of screen 0, × 16 frames | all match |
| Save-state round trip (save at line 100, load at line 178) | pass |
| Behavior checks A–G | all pass |
| Connector rule (`tools/check-connector.py`, run by `tools/build-mesen.bat`) | pass |
| Planted bugs the checks should catch (`tools/oracle/mutations.py`) | 11 of 11 caught |

## What was built

### Mapper: `mesen2/Core/NES/Mappers/Homebrew/Mmc6x.h`

On branch `mmc6x` in `mesen2/`. It is a header-only `class Mmc6x : public MMC1`, so no project files changed. It is registered in `MapperFactory.cpp` as `case 3840`.

- **MMC1 core.** Unchanged. `WriteRegister` passes $8000+ through to `MMC1::WriteRegister`.
- **CPU-bus snoop.** Read and write handlers on $2000–$3FFF (decoded by `addr & 7`) and a write handler on $4014. They are registered in `OnAfterResetPowerOn`, record what spec §3 lists, and forward to the PPU's `ReadRam`/`WriteRam`. `PeekRam` is forwarded with no side effects.
- **NMI vector snoop.** A read register at $FFFA. It sets STATUS.vblank, clears per-frame suppression, and latches the debug counters.
- **Fetch tracking.** This follows Rainbow's convention:
  - three identical nametable reads mark a line start
  - a 3-CPU-cycle idle counter in `ProcessCpuClock`
  - `n` counts nametable (not attribute) fetches
  - `k = (n + 1) mod 42`
  - only `n` = 1–32 and 41–42 are touched; `n` = 33–40 and 43–44 pass through
  - OAMADDR is zeroed at `n` = 33
- **Line rescue.** Line L's buffer is built at `n` = 33 of line L−1 from the OAM shadow, the extended OAM page and the current CHR banking. Pattern addressing, flips and 8×16 handling match the PPU, with the 32-entry cap. The buffer is merged into both BG pattern planes using fine X at each fetch.
- **Palette policy.**
  - Attribute override: the highest-priority owner in the slice wins.
  - PALREMAP is applied per composited pixel.
- **Registers and other blocks.**
  - No-draw window
  - ID, CTRL and STATUS (read-to-clear only on real reads)
  - Debug counters $50F0–$50F3
  - Extended OAM at $5100–$51FF
- **Debugging and save states.** `GetMapperStateEntries()` exposes the registers, the snooped state, the debug counters and per-line drop counts. `Serialize` covers every field.
- **IRQ.** Not built. The mapper never asserts /IRQ.

### Test ROM: `testrom/`

- `main.s`: ca65, NES 2.0 header for mapper 3840, 16 KB PRG, 8 KB CHR.
- `mmc6.inc`: register names, CTRL/STATUS bits and macros.
- `mkchr.py`: generates the CHR.
- Build with `tools\build-testrom.bat`, which writes `out\mmc6test.nes` plus a `.dbg` file for Mesen's debugger.
- **Controls:** Right and Left change screens, Select toggles oracle mode.
- **Lua mailbox:** `$10` screen, `$11` mode, `$12` request. `$1D` is the ROM's own ID check, a real read of $5000. `$1E` is STATUS as the NMI reads it each frame, also a real read.
- **Mode bits:**
  - bit 0: oracle (CTRL master off)
  - bits 1–2: the extended-OAM oracle passes
  - bit 3: the NMI skips `$2003 = 0` before the DMA and leaves OAMADDR = 4 after it. Only correct OAMADDR zeroing during rendering keeps the shadow in step.
  - bit 4: `$2001 = $1A`, which hides sprites in the left 8 pixels

| # | Screen | CTRL | Notes |
|---|---|---|---|
| 0 | 24 sprites on a line | $03 | 3 groups. Sprites at X 0–12 and 240–255, overlaps, all flips, behind-BG sprites. The dropped set changes line by line in group C. |
| 1 | Fine X swept 0–7 | $03 | Scroll moves 1 px per frame, so fine X cycles 0–7. The dropped sprites also move 1 px per frame. |
| 2 | 8×16 sprites | $03 | Even tiles (table $0000) and odd tiles ($1000), V-flip across 16 rows, drops that change per line. |
| 3 | Sprite-0 split + window | $03 | HUD split at line 24; window 40–199. Sprites straddle both window edges, and there are drops in the HUD. |
| 4 | Palette policy (visual, for D3) | $0B | Distinct palettes:<ul><li>palette 0: no override</li><li>palette 1: override to BG 2</li><li>palette 2: override to BG 3 plus remap</li><li>the split-sprite seam for all three</li></ul> |
| 5 | Same layout, one palette in all 8 slots | $0B | The oracle-checked copy of screen 4. |
| 6 | Extended OAM: 64 + 40 = 104 sprites | $07 | 8 extended entries share each band with 8 dropped OAM sprites, plus one band of extended entries only. |
| 7 | Line cap | $07 | 24 dropped + 16 extended = 40 > 32 on 8 lines. Checked by counters. |

### Oracle tooling: `tools/oracle/`

- **`run-oracle.py`** runs Mesen headless (`--testrunner`) three times with `oracle.lua`:
  - **comp:** CTRL bit 0 set, sprite limit on
  - **oracle:** CTRL bit 0 cleared, `--nes.removeSpriteLimit=true --nes.adaptiveSpriteLimit=false`. `AdaptiveSpriteLimit` is the option the UI labels "Automatically re-enable sprite limit…".
  - **stock:** CTRL bit 0 cleared, limit on

  It then runs `savestate.lua` and `behavior.lua`, compares raw frames pixel for pixel, and writes `out/oracle/report.md` and diff PNGs.
- **Deliberate split from the task wording.** The task describes "a Lua script that compares frames". Here the Lua captures the frames and Python compares them. Mesen's Lua API can't change the sprite-limit setting, so the compositor and oracle frames have to come from separate Mesen runs.
- **Expected image per screen:**
  - Screens 0, 1, 2 and 5 use the oracle frame.
  - Screen 3 uses the oracle frame on lines 40–199 and the stock frame outside them. That tests that the window really turns compositing off.
  - Screen 6 can't come from the PPU alone, because the PPU can't draw extended OAM. The expected frame merges three oracle captures:
    - A = OAM sprites
    - B = the extended entries loaded into real OAM
    - C = no sprites

    Expected = A where A ≠ C, else B. The screen keeps OAM and extended sprites from overlapping, so this merge is exact.
- **Non-vacuity guard.** Each compared screen's expected image must differ from the stock frame; otherwise the run fails. The current differences are 435–1,860 px.
- **Planted bugs** (`mutations.py`). The script plants one bug at a time in `Mmc6x.h`, rebuilds, reruns the full check, and restores the source. At the end it rebuilds the clean mapper and checks that it passes again. Results:

  | Planted bug | Caught by |
  |---|---|
  | fine X ignored | screens 1 and 3 |
  | H-flip inverted | every compared screen |
  | buffer built at line start instead of `n` = 33 | screens 0, 1 and 6, and both screen-0 variants (sprites at X < 16) |
  | 8×16 V-flip over 8 rows | screen 2 |
  | behind bit ignored | screens 0–3 and both screen-0 variants |
  | OAMADDR not zeroed at `n` = 33 | screen 0, mode bit 3 |
  | sprite left-8 mask ignored | screen 0, mode bit 4 |
  | STATUS never cleared by reads | behavior check D |
  | line buffer not saved | save-state test |
  | line and `n` not saved | save-state test |
  | fine X not saved | save-state test |

  "Line buffer not saved" first slipped through. A longer NMI handler had moved the save point from scanline 99 to 100, and frame F was compared only from the line *after* the save. A lost buffer only affects the rest of the save line, so the bug went unseen. The test now also compares the save line from the save dot onward (plus a 16-pixel margin for tiles fetched before the save), and catches it.

- **`screenshots.py`** makes the images below from the captures.

## Results

| Screen | Expected from | Frames | Result |
|---|---|---|---|
| 0 24 sprites on a line | oracle | 16 | match |
| 1 fine X sweep | oracle | 16 | match |
| 2 8×16 sprites | oracle | 16 | match |
| 3 sprite-0 split + window | oracle in window, stock outside | 16 | match |
| 4 palette policy (visual) | not compared (distinct palettes) | 16 | visual |
| 5 palette policy (oracle copy) | oracle | 16 | match |
| 6 extended OAM, 104 sprites | oracle A/B/C merge | 16 | match |
| 7 line cap | counters (behavior E) | 16 | pass |
| 0, mode bit 3: OAMADDR left at 4 after DMA, no `$2003` write before it | oracle | 16 | match |
| 0, mode bit 4: sprites hidden in the left 8 px (`$2001 = $1A`) | oracle | 16 | match |

**Save-state round trip.**

1. On screen 1, a state is saved mid-frame at scanline 100 (dot 18), a line with dropped sprites.
2. Three frames are recorded.
3. A few frames later, at scanline 178, the state is loaded and the same frames are recorded again.

Frame F (lines 100–239), F+1 and F+2 match. Loading at a different scanline makes any unserialized counter visible.

**Behavior checks** (`behavior.lua`). Injected CPU writes go through the mapper's snoop handler, just as a game's write would.

| Check | Result |
|---|---|
| A. Baseline | 288 rows, max drop 16, no cap |
| B. `$2004` write while rendering | STATUS bit 4 set; compositing stops for the rest of that frame (144 rows); the next frame is normal |
| C. Rendering off and on mid-frame (no NMI) | Compositing stops after that point (128 rows = only the lines before it); the next frame is normal |
| D. STATUS reads | The NMI's real read returns bit 7 set and clears it; peeks afterwards show it clear and change nothing |
| E. Line cap | 8 cap lines, 256 rows, max drop 24, STATUS bit 5 |
| F. Soft reset | Hooks survive; compositor works again |
| G. ID register | A real CPU read returns $4D (the ROM's own check) |

**Connector rule.** `tools/check-connector.py` fails the build if any `GetPpu()` in the `Mmc6x` files isn't immediately `->ReadRam(`, `->WriteRam(` or `->PeekRam(`. It also fails on `GetCpu`, the PPU's dot/scanline/frame getters, `GetMasterClock`, or PPU-internal member names. `tools/build-mesen.bat` runs it before MSBuild.

## Screenshots

**24 sprites on a line** (screen 0). Left: stock Mesen, 8 sprites per line. Right: compositor on.

![24 sprites, stock vs compositor](m2/s0-24-sprites.png)

**104 sprites** (screen 6: 64 OAM + 40 extended OAM). Left: stock. Right: compositor with extended OAM.

![104 sprites, stock vs compositor](m2/s6-104-sprites.png)

**Palette policy, for D3** (screen 4). Left: the oracle run, which shows the true sprite colors. Right: the compositor.

![palette policy](m2/s4-palette-policy.png)

What the D3 screen shows:

- **No override (palette 0, top row).** Composited sprites take the colors of whichever BG palette is under them, so the same sprite changes color every 32 px. The background stays correct.
- **Override (palette 1).** Sprites keep their colors, but only because BG palette 2 was set to match sprite palette 1. Every BG pixel in an overridden 8-px slice switches to palette 2 (the clash). On this sparse background the clash is easy to miss; on a busy game background it won't be.
- **Override + remap (palette 2).** This is the realistic case, where no BG palette matches. Sprites are recolored into the nearest BG palette's shades.
- **Seam (bottom row).**
  - Each "M" is dropped on its top 4 rows and drawn by the PPU on its bottom 4.
  - Palette 0: the seam is obvious, with composited rows in BG colors.
  - Palette 1 (override to a matching BG palette): no seam.
  - Palette 2: the seam is visible as a color shift.
  - This is input for D5 (whole-sprite mode). Seams vanish only when the game can spare a BG palette that matches the sprite palette.

D3 is still your call. The screen suggests the override is only worth it when a BG palette can be dedicated to match a sprite palette.

## Spec ambiguities and proposed edits

I resolved each of these in code. None needs a decision now, but each needs a line in the spec.

1. **Hardware sprite behind BG vs. a composited sprite (§4.3, known limitations).** A composited pixel becomes a BG pixel. So a hardware sprite with the behind bit set, overlapping it, is hidden by it. The oracle instead shows the hardware sprite, because it wins the PPU's sprite multiplexer and the real BG there is transparent. This can't be fixed from the connector. The test screens keep hardware behind-BG sprites away from dropped ones.
   - *Proposed text:* "A hardware sprite with priority behind BG is hidden by composited pixels. On real hardware with no sprite limit, it would be in front of them."
2. **Attribute override and the left-8 mask (§5).** The override decision ignores pixels that the sprite left-8 mask would hide ($2001 bit 2 clear, `x < 8`). Otherwise a sprite invisible in the left column would still recolor that slice.
   - *Proposed text:* "…has a composite owner with override enabled **and is not hidden by the sprite left-8 mask**…"
3. **One line buffer, not two (§11).** Buffer L is last used at `n` = 32 of line L, and buffer L+1 is built at `n` = 33 of line L. So one buffer, tagged with its line number, is enough. `Serialize` saves it and the tag.
   - *Proposed text for §11:* "the line buffer and the line it belongs to".
4. **`$2007` reads (§3.1).** These are excluded from fetch tracking entirely: no counting, no idle refresh, no merging. This uses the derivable clause, since the cart sees the `$2007` access.
   - *Proposed text:* add this to the "Known uses" list in §1.
5. **NMI detection (§3).** Only the $FFFA read is hooked. Hooking $FFFB too would latch the per-frame debug counters twice.
   - *Proposed text:* "Read $FFFA" instead of "$FFFA/$FFFB".
6. **Debug counters (§10).**
   - Per-line drop counts and DBG_MAX_DROP are computed whenever the line number is known and OAM is trusted, **even with CTRL bit 0 clear**. That's useful for measuring a stock game.
   - DBG_ROWS and DBG_CAP_LINES count only lines actually composited.
   - DBG_ROWS counts entries kept in C(L), even ones whose pixels end up covered.
   - *Proposed text:* define these in §10.
7. **Soft reset (§2).** The 72-pin connector has no reset line, so the cart can't see a soft reset. All registers, including CTRL, keep their values. Only power-on clears them. (The IRQ isn't built, so "off at reset" holds trivially.)
   - *Proposed text:* add a sentence to §2.
8. **CTRL bit 4 (whole-sprite mode).** It's masked off, because the block isn't built. Writes to $500C–$500E are ignored, and $5200–$52FF isn't mapped.
9. **Extended OAM power-on.** All entries read $FF, so they're hidden. The spec doesn't say. Real hardware would be random, so a game must clear the page.
   - *Proposed text:* "power-on contents undefined; write Y = $FF to hide".
10. **Nametable vs. attribute fetch (§3.1).** Rainbow's convention is used: `(addr & $3FF) >= $3C0` means an attribute fetch. It misclassifies tile fetches when coarse Y scroll is 30 or 31, which happens only with unusual vertical scrolling. Neither target game does this, as far as the recon shows.
    - *Proposed text:* list it under known limitations. If a game ever needs it, classify by address relationship instead: an attribute fetch is the read at `attr_addr(previous NT address)`.
11. **Oracle method (§12).** Two cases need more than the single oracle run:
    - **Window screens:** lines outside the window must be compared against a *stock* run, because the oracle draws every sprite there.
    - **Extended OAM:** it has no PPU ground truth, so it needs the A/B/C merge above.
    - *Proposed text:* add both to §12.

## Infrastructure note: Mesen's shared home folder

- **What I found.** Mesen extracts its core DLL into its home folder at every start and loads it from there. Unless there's a `settings.json` next to the exe, that folder is `Documents\Mesen2`, your personal Mesen folder. Another session's stock Mesen (`emu-stock\`) shares it. While that copy ran, our fork silently loaded the stock core: mapper 3840 was missing and the test runner exited at once.
- **What I changed.** The oracle now runs from a private portable copy, `out/mesen-test/`, with its own `settings.json`.
- **What my early runs left behind** in `Documents\Mesen2`, before the portable copy existed:
  - They overwrote `MesenCore.dll`. Your own Mesen restores its core the next time it starts.
  - They added `Debugger\mmc6test.cdl`, a 24 KB code/data log for the test ROM. I left it there; it's safe to delete.
  - `mm2.cdl`, `z2.cdl` and `Saves\z2.sav` there come from other sessions.
- **Note for other sessions:** `side-session-notes/…/m2-mesen-home-folder.md`.

## Not done, and follow-ups

- **Not built, per the task:** [Opt] whole-sprite mode, the scanline IRQ, and all [Res] blocks.
- **Register viewer not viewed.** `GetMapperStateEntries()` was reviewed but never opened in Mesen's GUI register viewer (everything ran headless). Worth one look in the GUI.
- **No test for mid-line fine X changes.** It's a known limitation in the spec, and screen 3's split stays outside the window.
- **The attribute-override decision is checked only by eye** (screen 4). That includes the left-8 rule in proposed edit 2. The oracle screens use one palette in all 8 slots, so an attribute override can't change any pixel there. Screen 5 proves only that overriding doesn't disturb pattern data.
- **D3** (default palette policy) and **D5** (whole-sprite mode) are yours to decide, using the screen-4 image.
- **Commits.**
  - **`mesen2` repo, branch `mmc6x`, commit `8a9b74c8`:** new `Mmc6x.h`, and the factory line in `MapperFactory.cpp`. The `UTF8Util.h` change came from M0 and is left uncommitted.
  - **Outer repo, first commit on `master`:** `testrom/`, `tools/oracle/` (including `mutations.py`), `tools/check-connector.py`, `tools/build-testrom.bat`, the `tools/build-mesen.bat` check line, `.gitignore` entries, and this report with `docs/m2/`.
