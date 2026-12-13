# Baseline (M0)

*Status 2026-11-01: harness built and validated on MM2; per-location numbers are waiting on savestates (see below). Nothing below is measured yet except the self-test.*

Harness: `tools/harness/` (see its README for definitions). Emulator: stock snapshot `emu-stock/` (MesenCore.dll SHA-1 `db2b8e508f0645d5bd1f4d97df7a46f4ed6f2596`). ROMs: `roms/mm2.nes`, `roms/z2.nes` (byte-checked in `03-setup-notes.md`).

## Recon addresses against the real ROMs
- MM2 `$CFF0` NMI entry `48 08 8A 48 98 48 A5 1D F0 03` and `$C08E` spin `A5 1D F0 FC`: **match**.
- MM2 NMI `RTI` found at `$D0D6` (bytes `28 68 40`, PLP/PLA/RTI), used for NMI duration.
- Z2 `$C07B` `08 2C 00 01 10 DF`: **match** (PHP / BIT $0100 / BPL).

## Harness self-test (not a baseline)
Scripted from power-on to Metal Man's stage, then a savestate round-trip: 300-3600 frame runs complete in seconds, MM2 columns populate (gameplay flag, active/visible objects, sprites drawn, NMI cycles about 2.8-3.3k avg, 7k max). Early stage, walking right: no lag, max 6-8 sprites per line, no 64-sprite stop. This says nothing about the stress scenes.

## What the baseline needs from you
Savestates made in `emu-stock\Mesen.exe` (File > Open `roms\mm2.nes` / `roms\z2.nes`; play to the spot; Shift+F1 saves slot 1; the `.mss` lands in `Documents\Mesen2\SaveStates\`). Copy to `savestates\` with these names:

| File | Spot |
|---|---|
| `mm2_metalman.mss` | Metal Man stage with Moles and conveyors on screen (stage select, or a password) |
| `mm2_wily1_dragon.mss` | Wily 1, just before or at the Mecha Dragon |
| `z2_parapa_corridor.mss` | Parapa Palace corridor with Iron Knuckles near |
| `z2_town_entry.mss` | Overworld, one step before entering a town |

Then `tools\harness\run-baseline.bat` runs 60 s with the fixed input (`input_run60.txt`) on each and writes `out\harness\*.csv` plus `summary.txt`.

## Per-location numbers
*(pending)*

## Still to do after savestates
- Profiler view of laggy scenes. Mesen's profiler is a GUI window; the harness gives NMI cycles and lag counts instead. Ask if you want the GUI profiler screenshots.
- Z2 sprite-0 line per scene (`s0_line` column), Z2 town-entry phase timing (`mode_0736`, `v073D`, `v0740`, `v0722`, `ctx_0100`, `v0726` per frame, lag by `$C07B` count).
- Facts to check from the roadmap: MM2 rotation routine and 64-sprite stop (`draw_max`), dragon background vs sprites (Mesen viewers), Z2 transition decoding vs `$2007` writes vs fade.
