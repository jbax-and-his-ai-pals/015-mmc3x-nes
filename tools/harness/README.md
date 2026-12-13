# Measurement harness (M0)

Runs against the **stock** Mesen snapshot in `emu-stock\` (never `mesen2\`). Needs the ROMs in `roms\` (`mm2.nes`, `z2.nes`).

| File | Purpose |
|---|---|
| `baseline.lua` | One CSV row per video frame: lag, NMI count and cycles, sprites per scanline from OAM, lines over 8, sprites dropped, sprite-0 line, game-specific "wanted" counts. Game is auto-detected from code bytes. |
| `run.bat <mm2\|z2> <out.csv> [frames] [state.mss] [input.txt]` | Headless run of `baseline.lua` (Mesen `--testRunner`, Lua I/O enabled for that run only; settings are not saved). |
| `run-baseline.bat` | 60 s run on every `savestates\mm2_*.mss` / `z2_*.mss`, fixed input `input_run60.txt`, then `summarize.py`. |
| `summarize.py` | One-line stats per CSV. |
| `mkstate.lua`, `shot.lua`, `raw2png.py` | Make a savestate or screenshots from scripted input at a frame (used to find the stages blind). |
| `mm2_to_metalman.txt`, `z2_start.txt`, `title_walk.txt` | Example input scripts (`<frame> <buttons joined by +>`, `-` = release). `mm2_to_metalman.txt` reaches Metal Man's stage from power-on. |

Savestate names the baseline expects (make them in `emu-stock\Mesen.exe`, save slot via Shift+F1..F8, then copy the `.mss` from `Documents\Mesen2\SaveStates\` into `savestates\`):
`mm2_metalman.mss`, `mm2_wily1_dragon.mss`, `z2_parapa_corridor.mss`, `z2_town_entry.mss` (state taken on the overworld just before stepping onto the town).

## Definitions
- **Sample point:** `endFrame` (scanline 240). OAM there is what the PPU drew that frame (MM2 DMAs in NMI; Z2 DMAs at the top of NMI).
- **Sprites per scanline:** sprites with Y < $EF cover lines Y+1..Y+h (h = 8, or 16 if `PPUCTRL` bit 5 is set at the sample; mid-frame size changes are not modelled). A sprite is "dropped" on a line if more than 8 sprites in OAM order cover it. Columns: `max_per_line`, `lines_over8`, `dropped_line_slots` (sum over lines of count-8), `dropped_sprites` (distinct sprites dropped on at least one line).
- **MM2 lag:** an NMI entering at `$CFF0` while `$1D` is nonzero, counted only in frames where `_sprites` (`$CC77`) ran (the gameplay main loop). `water_wait` marks frames where `_nmi_wait_water`'s spin (`$C0ED`) ran; they are not lag.
- **Z2 lag:** a video frame with no entry to `$C07B`. Classify with `ctx_0100` (`$C0` gameplay, `$40` area-load, `$80` title).
- **Objects wanted:** MM2 `objs_active` = slots `$0420+i` with `&$80`; `objs_visible` = those without `$20`; `sprites_drawn` = `$06/4` at `$CCE5`; `draw_max` = `_draw_max` (`$CEF7`) ran (the 64-sprite stop). Z2 `enemies` = `$B6+i` nonzero, `projectiles` = `$87+i` nonzero, plus Link.
- **`s0_line`:** scanline of the first `$2002` read that sees bit 6 set during the visible frame (reads in vblank are ignored because they see the previous frame's flag). Includes a few cycles of the game's polling loop.
- **`nmi_cycles`:** CPU cycles from NMI entry to its `RTI` (MM2 `$CFF0`→`$D0D6`, Z2 `$C07B`→`$C1B5`), summed over NMIs in the frame.

## Validation status (2026-11-01)
Validated on MM2 Metal Man (scripted from power-on, and via savestate round-trip). Z2 columns validated only on the title and name-entry screens ($0100 = $80, 1 NMI/frame); gameplay, lag classification and `s0_line` need a real Z2 savestate.
Savestates can only be loaded or created inside a CPU exec callback, so the scripts do it at the first NMI entry.
