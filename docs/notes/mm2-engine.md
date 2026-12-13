# Mega Man 2 engine notes

*Read-only analysis of [lsmmega/mm2](https://github.com/lsmmega/mm2), written 2026-11-01 for the M0 harness and the M3 retrofit.*

**Provenance, read this first**

- Source: commit `0bc6936` ("add weapons trajectory"), the last commit that assembles. HEAD `d771f1d` doesn't (see `docs/03-setup-notes.md`). The only file that differs between the two is `home/object_on_screen.asm`, so every `file:line` below holds for both.
- **All CPU addresses come from a scratch build (ca65 + ld65 with `-g`, symbols read from the `.dbgfile`), not from a ROM.** There was no ROM to compare against, and the graphics were converted with the project's stand-in `bmp2nes.py`. Code and table addresses don't depend on the graphics, but nothing here has been byte-verified against `Megaman II (U) [!].nes`. Re-check the key addresses against the real ROM in M0 (the NMI entry bytes and the wait-loop bytes are given so a Lua script can assert them).
- Bank notation: PRG is 16 × 16 KB. Bank `$0F` ("HOME") is fixed at `$C000-$FFFF`. The other banks map at `$8000-$BFFF`. PRG file offset (no iNES header) = `bank*0x4000 + (addr - base)`.
- Tags: **[V]** = verified in code (I read the cited lines or bytes). **[I]** = inferred.

---

## 1. Frame structure

### NMI handler

`nmi` is at **`$CFF0`** (HOME), `home/nmi.asm:1`. The vector table is `home/vectors.asm` (`.WORD nmi, reset, irq`). **[V]**

**The handler is guarded.** It does its PPU work only if the main loop is already waiting. **[V]**

| Step | `home/nmi.asm` lines | What |
|---|---|---|
| 1 | 2-5 | Push A, P, X, Y. |
| 2 | 6-8 | `LDA znmi_wait ($1D)`. If nonzero, `JMP @no` (the "lag" branch, below). |
| 3 | 11-14 | `$2000`: clear NMI-enable and nametable bits, store to `zppu_ctrl` ($F7). |
| 4 | 15-18 | `$2001`: clear BG and sprite enable. **Rendering is switched off for the whole PPU update.** |
| 5 | 19-23 | Read `$2002`. `$2003 = 0`. `$4014 = $02` (**OAM DMA from `$0200`**). |
| 6 | 24-26 | If `zscreen_update_flag` ($1B): `_screen_update` (`home/screen.asm:1`, nametable column or row writes through `$2006`/`$2007`). |
| 7 | 29 | `_palette_update` (`home/palette.asm:1`): always writes all 32 palette bytes to `$3F00`. |
| 8 | 30-32 | If `zobject_tiles_update_size` ($47): `_object_tiles_update` (`home/object_tiles.asm:1`), a `$2006` address plus a `$2007` byte run (boss tiles, Mecha Dragon background tiles). |
| 9 | 35-37 | If `zdraw_other_flag` ($51): `_draw_other` (`home/draw_other.asm:1`), small nametable patches such as lasers, doors and Pico-Pico, written with `$2000` bit 2 set. |
| 10 | 40-70 | Read `$2002`, then write `$2005` twice. X scroll = `zscreen_xcoord` ($1F) minus `zmecha_dragon_xcoord` ($B8). Y scroll = `zscreen_ycoord` ($22) minus `zmecha_dragon_ycoord` ($B6). |
| 11 | 71-74 | `$2001` = mask | BG, sprites, both left columns enabled. **Rendering is back on.** |
| 12 | 75-84 | `$2000` = `zppu_ctrl` | NMI-enable | `(zscreen_id ^ dragon-screen) & 1` | `zopening_nametable`. |
| 13 | 85-86 | `STA znmi_wait` (writes the nonzero ctrl value) and `INC znmi_frame` ($1C). |
| 14 | 88-128 | `@no` label (reached from step 2 when lagging, otherwise falls through): audio. If `zbankswitch_status` ($68) is set, only bump `zdelay_track_queue`. Otherwise switch to the audio bank with five MMC1 writes, `JSR _nmi_audio_processing` (`$8000`, bank `$0C`), drain `ztrack_queue`, then `_bankswitch` back to `zcurrent_bankswitch`. Then `zrandom` is updated. |
| 15 | 130-134 | Pop registers, `RTI`. |

Cycle estimate, **[I]** from instruction timing: the `$2000` write lands about cycle 41 after NMI entry, the `$2001` write about cycle 53, and the `$4014` write about cycle 69, so DMA runs roughly cycles 69-582 of the ~2273-cycle vblank.

### Controller reads happen in the main loop, not in NMI

`_joy` (`home/joy.asm:1`, `$D0D7`) is called only from the `_nmi_wait_*` routines, right after the spin loop exits (`home/nmi_wait.asm:13`, `:37`). It strobes `$4016`, reads both pads, and builds `zjoy1_pressed` ($23) and `zjoy1_pressed_bits` ($27), the newly-pressed bits. **[V]**

So on a lag frame (NMI skipped the work) the pad is still read once per main-loop iteration, and the read happens later than the NMI that would have preceded it. "Input wasn't polled" is therefore not a lag signal here, as the roadmap suspected.

### The main loop and its wait-for-NMI

Gameplay loop: `engine/main.asm:210-248` (`@mainloop`). **[V]**

1. `_appearing_block`, `_run_megaman` (bank `$0E`, `$84EE`), `_run_weapons_trajectory` (`$DCD0`), `_find_objects` (`$D658`), `_run_bosses_ai`, `_run_enemies_ai`, `_sprites` (`$CC77`, `engine/main.asm:228`), and `_check_scroll` if scrolling.
2. In water stages (`zwater` $FB set) it calls `_nmi_wait_water` first, once per 4 frames or so (`main.asm:233-244`).
3. `JSR _nmi_wait_0e` (`main.asm:247`), then `JMP @mainloop`.

The wait routine is `home/nmi_wait.asm:1-23`. **[V]**

```
_nmi_wait_0e ($C07F):  save pad state, JSR _background_palette,
                       LDA #0 / STA znmi_wait
@loop  $C08E: LDA znmi_wait ($1D)      ; bytes A5 1D
       $C090: BEQ @loop                ; bytes F0 FC
       $C092: JSR _joy ...             ; falls out here once NMI sets $1D nonzero
```

The loop bytes at `$C08E` are `A5 1D F0 FC`. I checked them in the scratch ROM.

Other wait routines, **[V]** by byte match: `_nmi_wait_0d` (`$C0AB`, spin at `$C0BA`) is used by menus and screen loaders in bank `$0D`. `_nmi_wait_water` (`$C0D7`, spin at `$C0ED`) is the extra wait in water stages.

### Lag-frame definition for the harness

**A lag frame is an NMI that enters at `$CFF0` while `$001D` is nonzero.** **[V]** (`nmi.asm:6-8`.) That means the main loop hasn't yet cleared `znmi_wait`, so the NMI skips steps 3-13 (no OAM DMA, no palette, no scroll, no `znmi_frame` increment) and does only audio.

- A Lua exec callback on `$CFF0` that reads `$1D` is enough. Equivalent check: `$1C` (`znmi_frame`) didn't change across that NMI.
- Consequences to record in the harness: `znmi_frame` increments only on non-lag NMIs, so the sprite-rotation parity flips once per logic frame, not per video frame (see section 2). **OAM DMA happens only on non-lag frames, so the PPU keeps showing the previous frame's OAM on a lag frame, and a cart that snoops DMA sees no new table.** The cart must keep using the last snooped table. Both **[V]**.
- Caveats:
  - `$1D` is also forced nonzero during stage init (`main.asm:160`) and in the non-gameplay loops. Gate the counter to the `@mainloop` iterations (`main.asm:210-248`).
  - `_nmi_wait_water` deliberately inserts an extra wait with no game logic. Count those frames separately from true overruns.

---

## 2. OAM pipeline

**Shadow buffer.** `$0200-$02FF` (`ram/ram.asm:157-161`, `oam_hi_addr = 2`, `aoam_y/tiles/attributes/x`). Written only by CPU stores. `$4014` gets `$02` at `home/nmi.asm:22-23` (`$4014` appears nowhere else). `$2003` is written once, to 0 (`nmi.asm:21`). `$2004` is never used. **[V]**

**Clear.** `_init_sprites` (`home/init_sprites.asm`, `$CC6C`) fills all 256 bytes with `$F8`. It is called at the top of `_sprites` (`home/sprites.asm:2-3`) every logic frame, so unused entries are `Y=$F8, tile=$F8, attr=$F8, x=$F8`. **[V]**

**The drawing routine.** `_sprites`, `home/sprites.asm:1`, `$CC77` in HOME (fixed bank; it bank-switches to `$0A` for the sprite tables and back to `$0E`). **[V]**

- `_draw_megaman_with_animation` (`$CDE7`) walks objects `0-$0F`. `_draw_enemies_with_animation` (`$CEF9`) walks objects `$10-$1F`. Both tail-call into `_object_common` (`$CE69`, `sprites.asm:318`), which copies one metasprite into the buffer.
- `_draw_bar` (`$CF5D`, `sprites.asm:484`) draws the energy bars.
- `z06` ($06) is the running OAM byte offset. `z0C`/`z0D` bracket the world sprites for the Air Man behind-background pass.
- A `_time_stopper_flag_set` variant (`$CD05`, `sprites.asm:90`) exists. It has the same order structure.

### Draw order (the key fact for M3)

`_sprites` tests `znmi_frame` bit 0 and uses one of two orders. **[V]** (`sprites.asm:13-15`, `:43-64`)

| `znmi_frame & 1` | Order in OAM (low index first) |
|---|---|
| 0 | object 0 (Mega Man), 1 (boss), `$02-$0F` (weapons and other player-side objects), then `$10-$1F` (enemies and items), then the HP/weapon/boss bars |
| 1 | the bars, then `$1F` down to `$10`, then `$0F` down to `$00` (Mega Man **last**) |

That alternation **is** the flicker rotation. There is no per-sprite rotation. **The player is at a low OAM index only on even frames. On odd frames Mega Man and the boss are the highest-index, lowest-priority sprites.** For M3 Phase A (rotation removed) force the even order.

- Patch sites, **[V]** in the scratch ROM: `$CC8E: A5 1C 29 01 D0 2C` (`LDA $1C / AND #1 / BNE @invert`), and the same pattern in the time-stopper path at `$CD05: A5 1C 29 01 D0 49`. NOPing the `BNE` (`$CC92`, `$CD09`) forces the even order. Re-find them in the source (`home/sprites.asm:13-15` and `:91-93`) rather than trusting the offsets, since they move with any change above them.
- A third match of the same byte pattern at `$E5F8` is in `home/check_weapon_enemies_collision.asm:7`, a parity test for collision, not a draw-order test. Leave it alone. **[V]**
- In the even order the bars come last, so when the buffer is tight they are the first thing dropped (see below).

### Metasprite writers

| What | Where |
|---|---|
| Object type to frameset to sprite list | `oam_megaman_frameset_pointers_lo/hi` (HOME `$F900/$FA00`), `oam_enemies_frameset_pointers_lo/hi` (HOME `$F980/$FA80`). A frameset's byte `[+2 + upper_timer]` is the sprite-list id. |
| Sprite list to tiles | `oam_sprites_lo/hi_pointers` (bank `$0A`, `$8000/$8200`, indexed by id for objects 0-1), `oam_enemies_sprites_lo/hi_pointers` (bank `$0A`, `$8100/$8300`). A list starts with its tile count and an `oamcoord` index. Then come `(tile, attr)` pairs. |
| Tile offsets | `oamcoord_lo/hi_pointers` (bank `$0A`, `$8400/$8500`), `oamcoord_table` (`$8600`, used for the horizontal flip). Each entry is `(dy, dx)` pairs. |
| Data files | `sprites/pointers/*.asm`, `sprites/oam_frameset.asm`, `sprites/oam_sprites.asm`, `sprites/oamcoord.asm`. |

PRG offsets for a Lua reader (no header): HOME tables = `0x3C000 + (addr - 0xC000)`. Bank `$0A` tables = `0x28000 + (addr - 0x8000)`. **[V]** addresses, from the debug file.

### Full-buffer handling

`_object_common` advances `z06` by 4 per placed tile. When it wraps to 0 (the 64th sprite was stored), it branches to `_draw_max` (`sprites.asm:394-398`, `$CEF7`), which returns carry set. Every caller does `BCS @max` and jumps straight to `_draw_sprites_done` (`$CCE5`). **[V]**

- **The whole draw pass stops at 64 sprites.** Remaining objects, and on even frames the bars, are not drawn that frame.
- Tiles that are off-screen (`@object_hidden`, `sprites.asm:387-390`) get `Y=$F8` but do **not** advance `z06`, so they cost no OAM slot. The Y stored in the slot is then overwritten by the next tile. **[V]**
- Invisible objects (flag `$20`) and objects whose frameset byte is 0 are skipped (`sprites.asm:456-469`, `:450-452`). The latter also clears the object (`LSR aobject_flag,X`).

### HUD bars (count these in "wanted")

Each bar is 7 sprites in a vertical stack. **[V]** (`sprites.asm:484-585`)

| Bar | X | Palette | When |
|---|---|---|---|
| HP | `$18` | 1 | always |
| Weapon energy | `$10` | 0 | when a weapon other than the buster is selected |
| Boss HP | `$28` | 3 (1 for Wily 1 and Wily 6) | when `zboss_ai_pointer` ($B1) is nonzero |

The tile Y values run `$18, $20, ... $48`, so the bars cover roughly scanlines 25-80. Up to 21 sprites, and 2-3 per scanline on those lines. On even frames they are last in OAM. **[V]**

### Sprite size and pattern tables

Sprites are **8×8**, sprite pattern table at `$0000`, background at `$1000`. **[V]** Every `zppu_ctrl` assignment (`engine/main.asm:115-117`, `:156-159`; `home/nmi.asm:11-14`, `:75-84`; `engine/intro.asm:3`, `engine/stage_select.asm:3`, `engine/wily_castle.asm:3`, `home/bosses_defeated.asm:27`) is built from `background_table_right` (`$10`) and `nmi_enable` (`$80`) plus nametable bits. `sprite_table_right` (`$08`) is defined but I found no use of it, and `$20` (8×16) is not defined as a constant at all. In-game `$2000` is therefore `$90` or `$91` (plus `zopening_nametable` bits on the title and intro screens).

Mirroring is switched at runtime with `_mmc1_control`: `nametable_horizontal` (= MMC1 value 2, i.e. vertical mirroring, used for side-scrolling stages) in `engine/main.asm:28`, and `nametable_vertical` (= 3, horizontal mirroring) in `engine/intro.asm:8` and `engine/wily_castle.asm:8`. The names describe the scroll direction, not the mirroring. **[V]** values, **[I]** reading of the names. `header.asm` says `mapper = 1`, 256 KB PRG, no CHR-ROM (so 8 KB CHR-RAM), no battery.

### Other OAM writers (not gameplay)

`engine/draw_intro_oam.asm`, `ending_oam.asm`, `game_over.asm`, `get_weapon.asm`, `init_miscellaneous_sprites.asm`, `init_password_oam.asm`, `load_*_oam.asm`, `menu.asm`, `password.asm`, `stage_select*.asm`, `title_megaman_oam.asm`, `wily_castle.asm`. They all write `aoam_*`. The OAM DMA is still the single one in `nmi.asm`. **[V]** by `grep aoam_`.

---

## 3. Mid-frame tricks

All **[V]** unless marked.

- **Sprite-0 hit:** none. I scanned all 16 PRG banks of the scratch ROM for `AD/AE/AC/2C 02 20` (reads of `$2002`). The only hits are the two vblank spin loops in `_init` (bank `$0E`, `engine/main.asm:6-12`) and the two dummy reads in the NMI (`$D00F`, `$D034`). There is no `BIT $2002 / BVC` pattern. No sprite is placed as a hit marker.
- **Scroll writes:** `$2005` is written in exactly one place, `home/nmi.asm:58` and `:70`, once per frame. No mid-frame scroll writes. A grep for `$2005` writers in the ROM finds only those two stores.
- **`$2006`/`$2007`:** written inside NMI helpers (`_screen_update`, `_palette_update`, `_object_tiles_update`, `_draw_other`) while rendering is off. Bank `$0D` screen loaders (title, ending, password) also write `$2006` outside NMI, with rendering off. **[I]** that rendering is always off then, since I checked the callers only by name.
- **`$2000` mid-frame:** `_draw_other` toggles bit 2 (`draw_vertical`) inside NMI (`draw_other.asm:2-4`, `:25-27`). Nothing else.
- **`$2003`/`$2004`:** `$2003 = 0` once per NMI (`nmi.asm:20-21`); `$2004` unused.
- **IRQ:** the IRQ vector points to `irq:`, which is `SEI` then falls through into `reset` (`home/reset.asm`). There is no `CLI` anywhere in the source. MMC1 has no IRQ source. So the mapper's IRQ line must be **off at power-on** for this game: an IRQ would reset it.
- **NMI overrun is not a visible glitch source in MM2**, because the NMI keeps rendering off during its PPU work and only turns it back on at the end (steps 4 and 11). If the update ran past vblank the top of the screen would be blank. **[I]**

---

## 4. Object table (for the Lua "wanted" counter)

32 slots; each field is a 32-byte array (`ram/ram.asm:148-209`). **[V]**

| Field | Address |
|---|---|
| `aobject_pointer` (type id) | `$0400+slot` |
| `aobject_flag` | `$0420+slot` |
| `aobject_screen` | `$0440+slot` |
| `aobject_xcoord` / fraction | `$0460` / `$0480` |
| `aobject_ycoord` / fraction | `$04A0` / `$04C0` |
| `aobject_xcoord_speed` (+ fraction) | `$0600` / `$0620` |
| `aobject_ycoord_speed` (+ fraction) | `$0640` / `$0660` |
| `aobject_hp` | `$06C0` |
| `aenemies_index` (spawn id) / `aenemies_hit_flag` | `$0100` / `$0110` (16 each, slots `$10-$1F`) |

Flag bits (`constants/flags.asm:17-25`): bit 7 `objects_exist`, bit 6 `objects_right` (facing), bit 5 `objects_invisible`, bit 4 `objects_block`, bit 3 `can_recoil`, bit 2 gravity, bit 1 can-be-hit-by-bullet, bit 0 can-hit-Mega-Man.

| Slots | Contents | Basis |
|---|---|---|
| 0 | Mega Man | **[V]** `_is_megaman_object` tests `CPX #1` (`sprites.asm:279`). |
| 1 | Boss | **[V]** `engine/bosses_init.asm:3-6` (`aobject_flag + $01`). |
| `$02-$0F` | Mega Man's weapons (buster uses 2-4; `_use_mega_buster` loops X=4..2, `home/weapons.asm:24-33`), explosions (`_create_explosion` uses `$0D` down to `$02`, `create_explosion.asm:8`), Wily 5 teleport objects, and similar | **[V]** |
| `$10-$1F` | Enemies **and** pickup items (`_generate_enemies` and `_generate_items` both write slot `$10+X`, X 0-15, `home/find_objects.asm:174-247`) | **[V]** |

Wanted-object counts for the harness:

- "Objects the game wants" = slots with `flag & $80`, minus enemy-range slots with `flag & $20` (invisible, never drawn). Don't separately subtract slot 1 when `zboss_ai_pointer` is 0, because `_bosses_init` is what sets it.
- Frames where the game's draw succeeded: read `$06` (`z06`) at `_draw_sprites_done` (`$CCE5`). Sprites in OAM = `$06 / 4`. If `$CEF7` (`_draw_max`) executed in the same frame, the 64 limit was hit and `$06` is 0.
- A true "sprites wanted" figure needs the tables above. Walk slots with the exist flag set, look up the sprite list as described in section 2, and sum the tile counts. Off-screen pieces (computed screen X outside 0-255) don't count; `_object_common` doesn't advance for them.

On-screen position: `x = aobject_xcoord - zscreen_xcoord ($1F)`, `y = aobject_ycoord` (no vertical scroll in stages except the Wily 5 and Wily lab screens, **[I]**). `zscreen_id` ($20) is the current screen. All tile positions are `object + oamcoord offset`.

---

## 5. Free space

Regions tagged as unused by the disassembly (the file under `unused/` or `*/unused/` in the source; bytes are the original ROM's leftover contents, so do a reference check before overwriting any "mixed" one). I list **only** tagged regions. The `$FF` runs inside the stage banks `$00-$07` fall in mapset and tile data and are not free. **[V]** from the debug file.

| Bank | CPU range | Bytes | Source file | Contents |
|---|---|---|---|---|
| `$0F` (fixed) | `$F2E3-$F8FF` | **1565** | `home/unused/unused_3f2f3.asm` | all `$FF` |
| `$0F` | `$FF87-$FFDF` | 89 | `home/unused/unused_3ff97.asm` | all `$FF` |
| `$0F` | `$C29E-$C34D` | 176 | `home/unused/unused_3c2ae.asm` | old code |
| `$0F` | `$FFE7-$FFF9` | 19 | `home/unused/unused_3fff7.asm` | old data |
| `$0F` | `$C100-$C10A`, `$C386-$C392` | 11 + 13 | `unused_3c110.asm`, `unused_3c396.asm` | old code |
| `$0E` | `$BD24-$BFFF` | 732 | `unused/unused_3bd34.asm` | mixed |
| `$0A` | `$BB36-$BFFF` | 1226 | `sprites/unused/unused.asm` | mixed |
| `$0B` | `$AAAF-$ADFF` | 849 | `unused/unused_2eabf.asm` | all `$FF` |
| `$0B` | `$BF10-$BFFF` | 240 | `unused/unused_2ff20.asm` | mixed |
| `$09` | `$84B0-$85FF` | 336 | `unused/unused_244c0.asm` | all `$00` |
| `$09` | `$BE50-$BFFF` | 432 | `unused/unused_27e60.asm` | mixed |
| `$08` | `$BF00-$BFFF` | 256 | `unused/unused_23f10.asm` | mixed |
| `$0D` | `$BF77-$BFFF` | 137 | `unused/unused_37f87.asm` | mixed |
| `$0C` | `$BFD8-$BFFF` | 40 | `audio/unused/unused.asm` | mixed |

Best home for patch code and trampolines is the fixed bank: **`$F2E3-$F8FF`** (1565 B). It is always mapped, and the draw routine (`_sprites`) lives in the same bank, so a patched `_sprites` needs no bank switch to reach it. The extended-OAM patch in M3 Phase B fits easily.

Note that sprite tables live in bank `$0A` (switched in by `_sprites`), so any new code that reads them must run with `$0A` mapped. The `$0A` tail (1226 B) is the natural spot for table-reading helpers. **[I]**

PRG-RAM: none. `header.asm` has `battery = no`, and I found no `$6000-$7FFF` accesses by name, but I did not scan the ROM for them. **[I]**

---

## 6. Is the Mecha Dragon background tiles while the blocks are sprites?

**Mostly yes, but not entirely. The body is background; the blocks are sprites; the wings and head/tail are also sprites.**

**[V] Body is background.**

- `_draw_mecha_dragon` (`engine/bosses_ai.asm:2025`) loads the dragon's pattern data into CHR-RAM via `_draw_bosses_background` (`home/draw_bosses_background.asm:1`, 64 passes), then writes **nametable entries**. It sets `aobject_ppu_address` from the `hileftscreencoord`/`loleftscreencoord` tables (rows 10-23 of the left screen, `bosses_ai.asm:2128-2152`), fills `aobject_ppu_data` with ascending tile indices starting at `$80` (`:2044-2065`), and sets `zobject_tiles_update_size`. `_object_tiles_update` (in NMI) then does the `$2006`/`$2007` writes.
- It also writes the attribute bytes at `$23D0-$23EF` and `$23E0` (`:2073-2105`).
- The dragon *object* (`objects_mecha_dragon`, id `$64`) has the `objects_invisible` flag set (`home/objects_default_flags.asm:302-303`), so `_sprites` never draws it (`sprites.asm:456-466`).
- Movement is done by **scrolling**: the dragon's position is `zmecha_dragon_xcoord` ($B8) / `zmecha_dragon_ycoord` ($B6), and the NMI subtracts them from the scroll values written to `$2005` (`nmi.asm:43-70`). The AI updates those values (`bosses_ai.asm:2591-2637`).

**[V] Blocks are sprites.** `objects_mecha_dragon_block` (id `$63`) is spawned four times in the Wily 1 object set (`stages/heatman_wily1/heatman_wily1_objects_set.asm:868-871`), has `objects_visible` (`home/objects_default_flags.asm:299-300`), and its frameset `oam_frameset_e3` points at sprite list `oam_sprites_1d2`: 4 tiles, palette 1.

**[V] Correction to the spec's premise: the dragon is not purely background.**

- `objects_mecha_dragon_wing` (id `$65`) and `objects_mecha_dragon_tail_head` (id `$66`) are visible objects with hit boxes. `_mecha_dragon_appear` (`bosses_ai.asm:2201`) spawns both through `_bosses_shoot_object` into enemy-range slots (`aobject_*+$10,Y`): the wing at x=`$40`, y=`$87`, and the head/tail at x=`$38`, y=`$BF` (`:2235-2247`). `LDA #$65` also appears at `:1638` in another boss routine (not identified).
- Their sprite lists are `oam_sprites_1d3` (13 tiles) and `_1d4` (10) for the wing, and `_1d6` (12) and `_1d5` (13) for the head/tail. The fireball (`$68`) is `_1d7`/`_1d8` (6 tiles each).
- So the wing and head/tail are **sprite metasprites of 10-13 tiles**, on top of the BG body, and so are prime overflow candidates.
- I got the ids by counting `constants/objects.asm` and then following the frameset and sprite-list tables with a script, not by reading each table by eye. The id to table mapping is mechanical, so I'm confident, but a Mesen sprite viewer check in M0 is worthwhile. **[V]** by script.

Palette note for M3: the dragon's BG attributes are `palette_3` mostly (with a few `palette_1`/`palette_0` cells, `:2092-2108`). The wing and head sprites are `oam_palette_3`. The blocks are `oam_palette_1`. **[V]**

---

## Open questions

1. **Addresses are from a scratch build.** Confirm in M0 that `$CFF0` (NMI entry, bytes `48 08 8A 48 98 48 A5 1D F0 03`) and `$C08E` (wait spin, bytes `A5 1D F0 FC`) match the real ROM. If a different mm2 commit is used for the retrofit, re-run the symbol lookup.
2. **Do any non-gameplay modes also run the main logic under `_nmi_wait_0d`?** I treated `_nmi_wait_0e` as the only gameplay wait. Wily 5 has its own routine (`engine/run_stage_wily_5.asm`, entered from `main.asm:208`) that I did not read. Its lag behaviour may differ.
3. **Time-stopper path.** `_time_stopper_flag_set` mirrors the order logic but with the "frozen" variants of the draw calls. I did not trace the Flash Man freeze for subtle differences.
4. **Does the NMI's rendering-off window ever overrun vblank in practice?** That would blank the top scanlines during heavy screens. A Lua timer on `$CFF0` to `RTI` (`$D08D` path end) would tell.
5. **`$2006` writers in bank `$0D`** (20 stores) are assumed to run with rendering off. I identified them by byte scan only.
6. **Air Man behind-background pass** (`sprites.asm:68-84`) sets the behind-BG bit for every world sprite in that stage. This matters for the cart's priority handling, and I haven't looked at which pixels it actually hides.
7. **The cart's view of `_init_sprites`.** The shadow OAM is rewritten with `$F8` everywhere at the start of every logic frame, but the DMA copies it only at the next non-lag NMI. A cart that snoops CPU writes to `$0200-$02FF` instead of the DMA would see the cleared table first. Decide in M2 which one the model snoops.
8. **Does anything use PRG-RAM at `$6000`?** Header says no battery. A ROM scan for `$6xxx` accesses has not been done.
