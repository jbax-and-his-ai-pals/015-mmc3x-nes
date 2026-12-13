# Roadmap

*Written 2026-11-01. Based on the [sanity check](01-sanity-check.md).*

Each milestone ends with something you can run or look at. Sizes are rough: **S** is about one working session, **M** a few, **L** a week or more of sessions.

```
M0 Groundwork + baseline ──► M1 Spec v0.2 ──► M2 Mapper + test ROM ──► M3 Mega Man 2 ──► M4 Zelda II ──► M5 Video + write-up
                                                (built together)
```

## M0: Groundwork and baseline (M)

**Goal:** everything builds, and we know from measurement what's slow and what flickers.

- **Project repo.** `git init`, the folder layout below, and a `.gitignore` that keeps ROMs out.
- **Toolchain.** Install cc65 to `C:\tools\cc65` (where the 006 project expected it; it isn't there now).
- **Mesen2 from source.** Clone it and build stock Release x64 from the command line. This machine has VS 2026 Build Tools (MSVC 14.51), Windows SDK 10.0.26100 and the .NET 8 SDK (8.0.426). Mesen2's instructions name VS 2022, so the build may need its toolset retargeted or the v143 component installed.
- **ROMs (from you).**
  - Mega Man 2 (USA), SHA-1 `6B5B9235C3F630486ED8F07A133B044EAA2E22B2` (the disassembly's target).
  - Zelda II (USA): which revision the disassembly targets still has to be confirmed.
- **Disassemblies.** Clone both and confirm each builds byte-identical to your ROMs. If either doesn't match, fix that before anything else; every later patch depends on it. Known issues:
  - **Mega Man 2:** HEAD doesn't assemble; build commit `0bc6936`.
  - **Zelda II:** the reset stubs at `$BF70–$BFFF` in banks 0–6 are commented out (for example `prg4.asm:6685-6718`), and some `JSR $BF9D` operands differ as a result. Compare with those tails masked first, then restore the stubs.
- **Measurement harness.** A Mesen Lua script that records each frame to CSV:
  - whether it was a lag frame. This is defined per game from the disassembly ([notes](notes/)). "Input wasn't polled" doesn't work for either game.
    - **Mega Man 2:** an NMI that enters at `$CFF0` while `$1D` is nonzero. Count only during the gameplay loop, and count the water-stage extra waits separately.
    - **Zelda II:** a video frame with no entry to the NMI at `$C07B`. The whole game runs inside NMI, so an overrun loses the next NMI entirely. Split frames by `$0100`: `$C0` is gameplay, `$40` is area loading.
  - sprites per scanline, from OAM
  - sprites the PPU dropped
  - how many objects the game wanted to draw
- **Savestates at each stress location.** MM2 is easy (stage select, passwords). Zelda II palaces need you to play there, or a Lua RAM-poke warp script.
- **Baseline.** Run each savestate for 60 s with a fixed input script. Use Mesen's profiler to see where CPU time goes in the laggy scenes.
- **Check the facts the plan depends on.** The disassembly recon ([mm2-engine.md](notes/mm2-engine.md), [z2-engine.md](notes/z2-engine.md)) answered most of these from code. M0 confirms them in the real ROMs:
  - the recon addresses match the real ROMs (they came from scratch builds)
  - the Mecha Dragon's body is background, and its wings, head/tail, blocks and fireballs are sprites (Mesen's viewers)
  - the scanline where Zelda II's sprite-0 hit fires (this sets its no-draw window)
  - frame-by-frame timing of Zelda II's town/palace entry, including the main-thread decode

**Exit:** `docs/03-baseline.md` with numbers per location, both disassemblies byte-identical, and our Mesen build running.

## M1: Spec v0.2 (S)

- Write `docs/spec-v0.2.md` covering:
  - the connector rule
  - the register map
  - compositor rules: palette policy, per-slice limit, no-draw window
  - the copy engine, math unit and IRQ
  - the NES 2.0 header and private mapper number
- Use the M0 numbers to decide whether the math unit and copy engine earn their place, or wait.

**Exit:** you sign off on the spec.

## M2: Mapper and test ROM, built together (L)

The two are written together, one feature at a time: write a test screen, make it pass, move to the next.

**Mapper (C++, our Mesen2 fork)**

- New mapper class subclassing Mesen's `MMC1`, registered under the private mapper number.
- **Bus snooping:**
  - CPU writes to $2000, $2001, $2003, $2005 and $2006
  - CPU reads of $2002 (they reset the write toggle that decides which $2005 write carries fine X)
  - the $4014 write and the DMA reads after it
  - a fetch classifier (nametable, attribute, pattern)
  - scanline and tile counters, MMC5-style
  - V-blank inferred from the PPU bus going idle
- **Overflow rescue:** a model of the PPU's sprite evaluation, a line compositor, palette policy, and the no-draw window. Then try the whole-sprite option (the cart serves the OAM page) and keep whichever looks better.
- **Other blocks:** extended OAM page, copy engine, 1 KB CHR banking, math unit, status/IRQ.
- **Debugging:** save-state support (`Serialize`), and `GetMapperStateEntries()` so Mesen's register viewer shows the mapper.
- **Connector-rule audit:** check that the mapper never reads PPU internals.

**Test ROM (ca65) and `mmc6.inc` macros.** One screen per feature:

1. 24 sprites on one line (overflow rescue)
2. fine X scroll swept 0–7: composited sprites line up with real ones
3. 8×16 sprite mode
4. sprite-0 split with a HUD no-draw window
5. extended OAM page (100+ sprites)
6. palette policies side by side, including a sprite dropped on only some of its rows (the split-sprite seam)
7. copy engine with swap at V-blank
8. math unit

**Oracle test.** The same scene in Mesen with "remove sprite limit" turned on (and "auto re-enable sprite limit" turned off) is the ground truth. The oracle screens use one palette in all 8 slots, so attribute overrides can't change any color. A Lua script then compares frames pixel for pixel.

**Exit:** every test screen matches the oracle, and the first demo video exists (the homebrew stress screen).

## M3: Mega Man 2 retrofit (M)

- **Phase A, no logic changes.** New header and mapper init, then remove the rotation. Expected: no flicker, about the same lag.
  - **How the rotation works:** Mega Man 2 doesn't rotate individual sprites. It flips the whole draw order on alternate frames: even frames draw Mega Man, the boss, weapons, enemies, then the bars; odd frames reverse it.
  - **The patch:** NOP the `BNE` at `home/sprites.asm:13-15` and `:91-93` (time-stopper path) to force the even order. That keeps Mega Man and the boss first.
  - **Watch the energy bars.** They're last in the even order, so on crowded lines 25–80 they're the first sprites composited. Decide whether that looks acceptable or whether to move them earlier.
  - **Patch code goes in the fixed bank,** in the unused `$F2E3–$F8FF` (1,565 bytes).
- **Phase B.** Extended OAM page: when `_object_common` reaches the 64th sprite (`_draw_max`, `sprites.asm:394-398`), continue into the cart's page instead of stopping.
- **Phase C, only if M0 profiling found a target.** Move that hot spot to the cart, and measure lag again.
- **Capture:** Metal Man stage and the Wily 1 dragon (its wings and head/tail are 10–13-tile sprites), as stock vs. patched vs. Mesen's no-sprite-limit. Air Man's stage is a good priority test: every world sprite there is set to appear behind the background.

**Exit:** a `.bps` patch, the capture, and a metrics table.

## M4: Zelda II retrofit (M)

- **Phase A** as for Mega Man 2, plus 8×16 handling and the HUD no-draw window. Phase B isn't needed: Zelda II gives each object type a fixed OAM block, at most 55 sprites.
  - **The rotation:** `bank7_code21` (`$D5A7`) cycles which enemy and projectile slot gets which OAM block. Link and sprite 0 are always first.
- **Transitions:** most of the delay is the game pacing itself (two NMIs per group of columns). A faster transition is mainly a patch to the game's state machine; a cart copy engine only helps the decode and the nametable erases. Decide after M0's timing.
- **Capture:** palace combat, and transition timing.

**Exit:** a `.bps` patch, the capture, and a metrics table.

## M5: Video and write-up (S)

- Side-by-side recordings from the same savestate and input script.
- Any patch can change lag. Even removing the rotation saves cycles and can remove lag frames, so input movies may desync. Each clip starts from its own savestate, and short clips keep drift small.
- A write-up with the metrics tables, including the emulator-hack reference.

## Risks

| Risk | Effect | Mitigation |
|---|---|---|
| Palette clash looks bad | Weak video | Prototype in M2 first; per-game policy; choose scenes with friendly palettes |
| Lag isn't sprite-related | No "locked 60" | Measure in M0; promise flicker fixes only |
| A disassembly isn't byte-identical | Patches can't be trusted | Fix in M0, before any patching |
| Mesen2 doesn't build with VS 2026 tools | Delay | Retarget the toolset or install the v143 component |
| Mid-frame tricks (splits, direct $2004 writes) | Rescue predicts drops wrongly | Test ROM covers splits; compositing turns off for the rest of the frame if OAM is written while rendering |

## What I need from you

- Decisions D1–D4 from the [sanity check](01-sanity-check.md#decisions-needed).
- Your ROM files, placed in `roms/`.
- A go-ahead for M0: clone Mesen2 and both disassemblies, install cc65.
- Later: Zelda II savestates in the palaces, or an OK to write a warp script.

## Folder layout

```
015-mmc6-nes/
  docs/            spec, sanity check, roadmap, baseline report
  mesen2/          our Mesen2 fork (its own git repo, branch for the new mapper)
  testrom/         ca65 test ROMs and mmc6.inc
  retrofit/mm2/    disassembly plus our patch sources
  retrofit/z2/     same for Zelda II
  tools/           Lua measurement scripts, build scripts, patch maker
  roms/            your ROM dumps (ignored by git, never committed)
  out/             built ROMs and .bps patches (ROMs ignored by git)
```
