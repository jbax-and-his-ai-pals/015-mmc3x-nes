# Zelda II engine notes

*Read-only analysis of [FiendsOfTheElements/z2disassembly](https://github.com/FiendsOfTheElements/z2disassembly) (Trax's ca65 disassembly), written 2026-11-01 for the M0 harness and the M4 retrofit.*

**Provenance, read this first**

- Source: commit `c4c3a4c` (2023-01-18), `src/prg0.asm` … `src/prg7.asm`. Line numbers below are in those files (`prgN.asm:line`). `prg7.asm` is the fixed bank (`$C000-$FFFF`); banks 0-6 map at `$8000-$BFFF`.
- **CPU addresses are read from the listing's own `$ADDR` comments, which I cross-checked against a scratch build of PRG (ca65 + ld65, no CHR needed).** Nothing here has been compared with a real Zelda II ROM, and which revision the disassembly targets is still unknown.
- **The reassembly is not byte-identical to the original dump, and that matters for M0's byte-match check.** The listing carries the original bytes in comments, so I compared every comment-bearing line (~4000 lines) with the assembled PRG: they agree except in the tails of banks 3-6. Every switchable bank (0-6) ends with a copy of the reset stub at `$BF70-$BFFF` in the original ROM (the commented-out block at `prg4.asm:6685-6718` shows the code, including `STX MMC1_*` writes, a `ConfigureMMC1` copy at `$BF9D`, and vectors `7B C0 70 BF F0 FF` at `$BFFA`). The disassembly comments that block out and `nes.cfg` zero-fills it. Evidence that the original calls the bank-local copy: `prg0.asm:287` lists `JSR $BF9D` as `20 9D BF` where the build produces `20 9D FF`. So PRG0-6 will differ from the ROM in those tails (and in the `JSR $BF9D` operands), and `$BF70-$BFFF` in banks 0-6 is **not** free space. **[V]**
- Tags: **[V]** = verified in code (cited lines or bytes). **[I]** = inferred.

---

## 1. Frame structure

### Zelda II has no main loop to lag. The game runs inside NMI.

This is the key difference from Mega Man 2, and the roadmap's lag definition ("NMI arrives before the main loop reaches the wait") **does not apply**. **[V]**

- The main thread, `bank7_PowerON_code` (`$C000`, `prg7.asm:200-223`), is an idle loop at **`$C010-$C019`** polling `$0736` (game mode) and `$076C` (routine selector). The only work it does is the area-setup call in section 6.
- The NMI vector is `bank7_NMI_Entry_Point` (`$C07B`, `prg7.asm:277`). Per-frame game logic, object code, sprite drawing and the controller read all run inside it.
- `bank7_irq` (`$FFF0`) is a pointer into data (`98 F2 …`: `TYA`, then a CPU-jamming `KIL`). There is no `CLI` in the source. So the mapper IRQ must stay **off**.

### NMI path selected by `$0100`

`BIT $0100` at `$C07C` (`prg7.asm:279`) picks one of three paths. **[V]**

| `$0100` | Path | Notes |
|---|---|---|
| bit 7 clear (`$00`, `$40`) | `bank7_code1` (`$C060`, `prg7.asm:254`): switch to bank 6, play sounds, return | Used at power-on, and while the main thread runs `bank7_code13` (`$0100 = $40`, `prg7.asm:216-221`). No OAM DMA, no PPU update, no game logic. |
| `$80` | `LC077` to `bank5_A610` (`prg5.asm:4627`): the intro/title NMI | Has its own `$4014` write at `$A63E`, scroll, `$0725` macro and a game-mode dispatch. Set at boot (`prg5.asm:4710`) and by `bank7_code7` (`prg7.asm:676`). |
| `$C0` | the normal gameplay NMI | Set at `prg7.asm:222`. |

### Normal NMI, in order (`prg7.asm`)

| Address | Lines | What |
|---|---|---|
| `$C07B` | 277-281 | `PHP`, `BIT $0100`, branch as above. |
| `$C084-$C08E` | 282-288 | `$FF` (PPU_CTRL shadow) = `($FF & $7C) \| $0747`. **`STA $2000` at `$C08E`: NMI-enable bit is now 0**. |
| `$C096-$C0AC` | 289-303 | `$FE` (PPU_MASK shadow) is updated. If `$0726` is zero it gets `\|= $18 \| $0768`; if nonzero BG and sprites stay off. `STA $2001` writes `$FE & $E1`: **rendering off**. |
| `$C0AF-$C0BF` | 304-310 | `LDX $2002`. `$2005 ← 0, 0`. `$2003 ← 0`. **`$4014 ← $02` (OAM DMA from `$0200`) at `$C0BF`.** |
| `$C0C2` | 311-313 | If `$07AE`: `bank7_code52` (`$FD82`, writes seven palette entries through `$2006`/`$2007`). |
| `$C0CA-$C0D9` | 315-322 | PPU macro: `$0725` selects a source (table at `$C03D`), `bank7_LD2EC` (`$D2EC`, `prg7.asm:3017`) interprets it into `$2006`/`$2007` writes. The default buffer is `$0302`. |
| `$C0DC-$C0E9` | 323-329 | `$2006 ← $3F00` then three `$2006 ← 0` (the usual palette-corruption guard). |
| `$C0EC-$C100` | 330-337 | If `$0768 == 0`: `$2000 ← $FF`, read `$2002`, `$2005 ← $FD` (X), `$FC` (Y): the **top-band scroll**. |
| **`$C105`** | 340 | **`STA $2001 ← $FE`: rendering back on**, still inside NMI. |
| `$C108-$C12C` | 341-360 | Macro-selector bookkeeping (`$0725`, buffer terminators). |
| `$C12F` | 361 | Sound (`bank7_related_to_sound`, bank 6 `$9000`). |
| `$C137` | 364 | **`JSR bank7_Controllers_Input`** (`$D346`, `prg7.asm:3077`). It strobes `$4016` and reads `$4016`/`$4017` (`prg7.asm:3100-3108`). **The controller is read in NMI, once per NMI.** |
| `$C13A-$C155` | 365-378 | Gating: skip logic if `$DE` (movement lock) / `$0763-$0764` are set, call the pause-pane code if `$0729`, and skip the rest while a dialog (`$074C ≥ 2`) is in certain states. |
| `$C169-$C182` | 379-402 | Decrement the `$0500-$0518` timers, `INC $12` (frame counter). |
| `$C1A2` | 419 | `bank7_Remove_All_Sprites_except_Sprite0` (`$D250`): clears OAM entries 1-63 to `$F8` **after** the DMA. |
| **`$C1A5`** | 420 | **`JSR LC2CA`: game logic.** It dispatches on `$076C` to `bank7_code5` (normal play: dispatch on game mode `$0736` through `bank7_pointer_table__game_mode`, `prg7.asm:626-654`). All object logic and **all OAM building** happen here. |
| `$C1A8-$C1B1` | 422-426 | `LDA $2002` (clears the vblank flag), `$FF \|= $80`, **`STA $2000`: NMI re-enabled**. |
| `$C1B5` | 428 | `PLA`, `RTI`. |

So the PPU update (DMA, macro, scroll) happens at the top of the NMI with rendering off, then rendering is switched back on and the rest of the NMI (logic and sprite building) runs **during the visible frame**. The OAM that was DMA'd at the top is the one built by the *previous* NMI. **[V]**

### Lag-frame definition for the harness

- **A frame is lag if the CPU did not enter `$C07B` during it.** **[V]** The logic ends by writing `$2000` with NMI enabled right after `LDA $2002` cleared the vblank flag (`$C1A8-$C1B1`). If the handler is still running when the next vblank starts, that NMI is lost entirely. There is no queued retry. A heavy frame therefore skips a whole frame of logic *and* its PPU update.
- Lua: an exec callback on `$C07B` increments a counter. A video frame with no increment is a lag frame. (Also useful: cycles from `$C07B` to the `RTI` at `$C1B5`. That is the NMI's total duration.)
- Classify frames separately by `$0100`:
  - `$40`: the sound-only NMI while the main thread is in area setup (section 6). These are not gameplay lag, they are load time.
  - `$80`: the title and intro NMI (a different handler).
  - `$C0`: gameplay.
- **Sprite-0 busy-waits (section 3) also run inside NMI,** so an NMI's duration includes time spent spinning for the hit. A frame with a sprite-0 wait cannot finish before roughly scanline 16-30 of the frame it is drawing. **[I]**

---

## 2. OAM pipeline

**Buffer and DMA.** Shadow OAM is `$0200-$02FF`; DMA page `$02` at `$C0BF` (`prg7.asm:309-310`), and again in the title NMI at `$A63E` (`prg5.asm:4647-4648`). `$2003` is 0 in both cases. `$2004` is never used. **[V]**

**Clear.** `bank7_Remove_All_Sprites` (`$D24C`) starts at entry 0. `bank7_Remove_All_Sprites_except_Sprite0` (`$D250`, `prg7.asm:2907`) starts at entry 1. Both fill Y with `$F8` stepping by 4 until the index wraps. The gameplay NMI uses the second one, once per NMI, after the DMA (`prg7.asm:419`). **[V]**

**Sprite size and pattern table.** Gameplay `PPU_CTRL` is built from a base of **`$B0`** (`prg5.asm:4711`, `LDA #$B0 … STA $FF`): NMI on, **8×16 sprites** (bit 5), BG pattern table `$1000` (bit 4), `$0000` for 8×8 sprite tables (ignored in 8×16 mode), +1 increment. The NMI keeps bits `$7C` (`AND #$7C`) and ORs in `$0747` (low bits). `bank7_code13` and the fill routine use `$30` (still 8×16, NMI off). **[V]**; the exact meaning of `$0746`/`$0747` (nametable select bits for the two bands) is **[I]**.

### Who writes OAM

Zelda II does **not** pack sprites into the next free slot. Each object type owns a fixed block of OAM. **[V]**

| OAM bytes | Owner | Basis |
|---|---|---|
| `$00-$03` | **Sprite 0** (HUD split marker): Y=`$0E`, tile `$C5`, attr `$21` (palette 1, behind BG), X=`$6A`. Loaded from `bank0_Table_for_Sprite0` (`prg0.asm:2085`) by `Side_View_Initialization_when_entering_a_Key_Area` (`prg0.asm:2090-2094`). | `bank7_Remove_All_Sprites_except_Sprite0` never clears it. |
| `$08 …` | **Link.** `bank7_Links_Display_Routine` (`$EBF0`, `prg7.asm:6681`) sets `$90 = $08` (`:6687`). The body and sword use `$0208…$021B` (`:6681-6800`; `bank7_Sword_Slash_Display_maybe` at `$ED7A`, `prg7.asm:6904`). | Extent up to `$1F` is **[I]**. |
| `$20-$37`, `$E0-$F7` | **Projectiles** (6 slots, 2 sprites = 8 bytes each). Per-slot offset in `$97,x` (table `LD59B`, `prg7.asm:3381`: `$20,$28,$30,$E0,$E8,$F0`). | `LD56D` (`prg7.asm:3356`). |
| `$50-$DF` | **Enemies** (6 slots, `$18` bytes = 6 sprites each). Per-slot offset in `$91,x` (table `LD58F`, `prg7.asm:3378`: `$50,$68,$80,$98,$B0,$C8`). Drawn by `bank7_Display` (`$EF11`, `prg7.asm:7093`) through `LF216` (`$F216`, `:7560`) and `bank7_code51` (`$F27D`, `:7616`, the off-screen test). | |

### Flicker rotation

`bank7_code21` (`$D5A7`, `prg7.asm:3385-3413`) is the rotation. **[V]**

- It runs once per logic frame (called at `$D504`, `prg7.asm:3299`), and only when `$B5 ≠ 0` (what `$B5` means is **[I]**).
- It does `INC $0485` (wrapping at 6) and then, for slots X = 5..0: `$91,x ← LD58F[$0485 + X]` and `$97,x ← LD59B[$0485 + X]`. Both tables are 12 bytes (the 6 offsets, repeated), so the assignment is cyclic mod 6.
- Each frame it draws every slot's enemy (`LD5DA`, `:3415`) and projectile (`LD56D`) at its new block.
- Effect: the six enemy blocks and the six projectile blocks cycle through the OAM positions once per six logic frames. The OAM *positions* are fixed, so the rotation shifts which enemy (and which projectile) gets which priority on a crowded line. Sprite 0 (`$00`) and Link (`$08`) always precede every enemy and projectile block. Three of the six projectile positions (`$20-$37`) precede the enemy blocks and three (`$E0-$F7`) follow them, so each projectile slot alternates between high and low priority as the rotation turns. **[V]**

### Full buffer

There is **no 64-sprite truncation logic.** The layout is a fixed budget: sprite 0 (1) + Link (`$08-$1F`, 6) + projectile blocks (`$20-$37` and `$E0-$F7`, 12) + enemy blocks (`$50-$DF`, 36) = 55 sprites in assigned blocks. The other 9 (sprite 1, `$38-$4F`, `$F8-$FF`) aren't claimed by anything I read. The engine never needs a full-buffer check. **[V]** that no overflow test exists in the routines above. Whether a large enemy or boss overruns its 6-sprite block into a neighbour is **[I]**/open (see Open questions).

Because the allocation is slot-based, the cart can predict the per-line load only by reading the DMA'd table, as planned. It can't assume packed OAM.

---

## 3. Mid-frame tricks

### Sprite-0 hit splits (busy-wait in CPU code, inside NMI) **[V]**

All sites follow the same pattern: delay loop, `BIT $2002 / BVC` spin until the hit, then `$FF |= $0746`, a short delay loop (`Y = $10`), `STA $2000`, `STX $2005` (X = `$FD`), `STY $2005` (Y = 0 after the delay).

| Site | Address | File:line | Context |
|---|---|---|---|
| Gameplay HUD split | **`$D4B2`** | `prg7.asm:3262-3274` | In the per-frame routine that also does the experience and meter updates and then calls `Hub_Update_Routine`. Skipped when `$074C ≥ 2` (dialog). |
| Pause pane | `$9D59` and `$9DB0` | `prg0.asm:4413-4425`, `:4459-4471` | Pause menu open/close (`bank0_unknown27`, `bank0_unknown28`). |
| Spell/pane text | `$A7B1` | `prg0.asm:5995-6007` | Includes a delay loop first. |
| Dialog | `$B08F` | `prg3.asm:3463-3475` | `bank3_code20`; skipped when `$0524 == $0C`. |
| Title/intro | `$A73D`, `$AB73` | `prg5.asm:4777`, `:5049` | Found by byte scan; context not read. |

What the split does, **[V]** values and **[I]** interpretation: the NMI sets the top band's scroll to X=`$FD`, Y=`$FC` and PPU_CTRL bits from `$0747`. After the hit the playfield band uses X=`$FD`, Y=0 and PPU_CTRL OR-ed with `$0746` (a nametable or pattern-bank change). Sprite 0 is 8×16 at Y=`$0E` (top scanline 15), so the hit lands somewhere in scanlines 15-30, depending on the tile art where it overlaps opaque background. The cart's no-draw window for the HUD should therefore cover roughly **scanlines 0-31** (inferred; measure it in M0 by recording when `$2002` bit 6 first reads set).

The spin needs a clean flag: the code relies on the hit flag having been cleared at the pre-render line by the time it starts polling. The delay loops at the pause and dialog sites exist for that. The gameplay site (`$D4B2`) has none, and relies on the earlier NMI work taking long enough. **[I]**

### Other writes

- `$2005`/`$2000` mid-frame: only the split sites above. The NMI itself writes `$2005` twice per frame (`$C0B4-$C0B7` zero scroll, then `$FD`/`$FC` at `$C0FB-$C100`).
- `$2006`/`$2007`: the PPU macro interpreter `bank7_LD2EC` (`$D2EC`), `bank7_code52` (`$FD82`), and bulk fills (`$D2BE`, below) run with the NMI's rendering-off window or with `$0726` forcing blank. The fill routine runs as logic *after* rendering is re-enabled (`$C105`), so it is only valid when `$0726 ≠ 0` keeps the screen blank (section 6).
- `$2003`: only `0` before DMA (`prg7.asm:308`, `prg5.asm:4646`). `$2004`: never. **[V]** by source grep (`OAM_ADDR`, `OAM_DATA`, raw `$2003`/`$2004`).
- MMC1 control is rewritten at runtime through `ConfigureMMC1` (`$FF9D`): `$0F` at reset and some modes (horizontal mirroring, fixed last bank), `$0E` (vertical mirroring) at sideview setup (`prg7.asm:897-898`, `:1069`, `:8262`). **[V]**
- CHR bank is swapped by `SwapCHR` (`$FFB1`); the sound routine and logic bank-switch PRG inside NMI with `SwapPRG` (`$FFCC`) and restore via `PRG_bank` (`$0769`). A mapper that sees MMC1 writes during NMI will see them interleaved with main-thread writes only in the `$0100 = $40` window. **[V]** for the NMI-side writes.

---

## 4. Object table

Zelda II uses fixed-size parallel arrays. 6 enemy slots, 6 projectile slots, plus Link. **[V]** from the loops in `bank7_code21` (X = 5..0) and the RAM-map notes.

| Thing | Fields (zero page unless noted) | Basis |
|---|---|---|
| Link | Y `$29`; world X high/low `$3B`/`$4D`; on-screen X `$CC`; facing `$9F`; anim frame `$80`; jump state `$0479`; fall/invisible `$19`; X velocity `$70`; Y velocity `$057D`; invulnerable timer `$0518` | `prg7.asm:6681-6790`, RAM map |
| Enemy slot *i* (0-5) | **active/state `$B6+i`** (0 = free; `LD5DA` dispatches on it, `prg7.asm:3415-3430`); enemy code `$A1+i`; state `$A8+i`; Y `$2A+i`; X high `$3C+i`; X low `$4E+i`; facing `$60+i`; HP `$C2+i`; hit timer `$040E+i`; **OAM offset `$91+i`** | `prg7.asm:7093-7125`, RAM map |
| Projectile slot *i* (0-5) | **type `$87+i`** (0 = none); Y `$30+i`; X high `$42+i`; X low `$54+i`; facing `$66+i`; speed `$77+i`; **OAM offset `$97+i`** | `LD56D`, `prg7.asm:3356-3377` |
| Other | Flying blade/flame `$36…`, `$48…`, `$5A…`, `$8D…`; boss HP `$C7`; on-screen X reference `$CD`; frame counter `$12` | RAM map **[I]** |

Notes:

- The enemy handler is picked through WRAM tables copied from ROM at area load: `$6DD5,y` (flags), `$6E65,y` (code pointers) (`prg7.asm:7110-7119`).
- The tile-count per enemy is not stored anywhere. The sprite blit routines (`LF216` and the per-enemy `bank7_Enemy_Routines2_*` routines at `$EF47+`) hard-code it. So a Lua "objects wanted" counter can count **objects** (slots with `$B6+i ≠ 0`, `$87+i ≠ 0`, plus Link), but not tiles. Tiles wanted can only be inferred from the number of non-`$F8` Y values in the OAM buffer, which is what already survives into hardware.
- The OAM-building code writes only entries whose enemy is on screen (`bank7_code51` sets `$C8,y` flags for off-screen quarters); off-screen pieces keep the cleared `Y=$F8`. **[V]**

---

## 5. Free space and WRAM

### Free PRG space

I list only regions that carry `UNUSED` labels and whose original bytes are `$FF` in the listing. **[V]**

- **Not free:** `$BF70-$BFFF` in banks 0-6. The original ROM has reset stubs there (see provenance). Don't use it, and don't expect the `$00` fill in the scratch build to be what the ROM contains.
- Bank 7 (fixed) has only ~123 B free, so trampolines are tight: `$D39A-$D3C9` (48), `$FEAA-$FECF` (38), `$FF4B-$FF6F` (37). Labels `bank7_UNUSED_D39A`, `_FEAA`, `_FF4C` (`prg7.asm:3134`, `:8158`, `:8239`).

Switchable banks (map at `$8000-$BFFF`; reach them with `SwapToPRG0` / `SwapToSavedPRG` or by loading `PRG_bank`):

| Bank | Range (bytes) | Label |
|---|---|---|
| 0 | `$AA40-$BF6F` (5424) | `bank0_unused_space_big` (`prg0.asm:6208`) |
| 1 | `$A933-$BF6F` (5693) | `bank1_UNUSED_A933` (`prg1.asm:3923`) |
| 2 | `$A933-$BF6F` (5693) | `bank2_UNUSED_A933` (`prg2.asm:3849`) |
| 3 | `$B803-$BF6F` (1901), `$8BB1-$90EF` (1343) | `bank3_UNUSED_B803` (`prg3.asm:4624`), `_8BB1` (`:1081`) |
| 4 | `$8EC3-$9400` (1341) | `bank4_UNUSED_8EC3` (`prg4.asm:1207`) |
| 5 | `$BDA1-$BF5F` (447) | `bank5_UNUSED_BDA1` (`prg5.asm:7311`) |
| 6 | `$AC09-$BF6F` (4967), `$878C-$8FFF` (2164) | `Bank6__UNUSED_*` (`prg6.asm:831`, `:2888`, `:3584`) |

Smaller tagged runs exist in each bank (25 to 700 B); use the `UNUSED` labels in the source.

Practical layout: put the hook in the 123 B of fixed space (a stub that swaps in bank 0, calls, and swaps back, mirroring `SwapToPRG0`/`SwapToSavedPRG` at `$FFC5`/`$FFC9`), and the bulk code in bank 0's 5.4 KB. **[I]**

### WRAM (8 KB at `$6000-$7FFF`)

The header says battery-backed. I found no `$4020-$5FFF` accesses (one `STA $5FFF,y` at `prg7.asm:992` is an offset trick that lands in `$6000`), so the mapper's `$5xxx` register space is free and **the mapper's own RAM should go there, not in WRAM**. **[V]**

Uses found by scanning every absolute operand in `$6000-$7FFF` and reading the labelled ones **[V]** (usage), **[I]** (extents):

| Range | Use |
|---|---|
| `$6000-$633F` | Side-view tile map (decoded area): rows of 16, pointers `$6000/$60D0/$61A0/$6270` (`prg7.asm:6559-6600`). `bank7_Initial_Fill_of_Background_Tiles__Side_View` fills `$60CF/$619F/$626F` (`prg7.asm:993-995`). |
| `$6000-$6001,x` | Also written as a table of 16-bit pointers (`prg0.asm:1343-1348`). See the save-slot question below. |
| `$6957-$69FF` | Area runtime parameters: scroll-stop pages (`$69C4`, `$69C7`), entry positions (`$697B`, `$6982`), etc. |
| `$6A00-$6CF5` | Copy of the area data from ROM (`prg7.asm:2250-2268`): "Area Byte 0..3" at `$6A00/$6A3F/$6A7E/$6ABD`, connectivity at `$6AFC`. |
| `$6D00-$6EFF` | Code-pointer and flag tables copied from ROM at area load (`$6D00`, `$6DD5`, `$6E65`: projectile handlers, enemy flags, enemy handler pointers). Self-patched at runtime (`STA $6E35`, `prg2.asm:2524`). |
| `$7000-$73FF` | Four 256-byte blocks copied at load (`prg7.asm:2205-2220`). |
| `$7800-$79FF` | Variable tables (`$7803`, `$7818-$781A`, `$7881`, `$7900`, palette tables `$7919`, `$79A9`). |
| `$7C00-$7FFF` | Overworld map (copied from ROM, `prg7.asm:2232-2244`). The selection screen also uses `$7F00-$7FA5` and `$7F3A-$7F79` as text scratch (`prg5.asm:5688`, `:6260-6298`). |

**Save slots:** three slots at stride `$32`, indexed `X = $00/$32/$64` from `L6002` (`prg5.asm:6250-6260` and `bank5_Load_Number_of_Saves`, `prg5.asm:6290+`). These addresses overlap the tile-map and pointer-table ranges above. I cannot tell from the disassembly alone whether the battery save sits at `$6000-$6095` and the other uses share it at different times, or whether I mislabelled one of them. Resolve it with a Mesen write trace (open question 3). **[I]**

---

## 6. What runs between entering a town or palace and the new screen

Zelda II's own palette handling does **not** fade here. I searched every `fade` label: only `bank5_Probably_related_to_Palette_fading` (title) and `L980D` ("triforce and fadeout", ending) exist. The screen is blanked by `$0726` (nonzero makes the NMI leave `$FE` without the `$18` rendering bits, `prg7.asm:292-299`), then the palette is loaded in one 32-byte macro write. **[V]**

The sequence, with `prg7.asm` lines. Each "NMI" step is one NMI, i.e. one frame if the game isn't lagging.

| # | Phase | Mechanism | Cost |
|---|---|---|---|
| 0 | Overworld, `$0736 = 05` | Entry detected; sets `$0748` (area index) | n/a |
| 1 | **Mode 06 `bank7_code17`** (`$CB35`, `prg7.asm:1848`) | Reads `$6A00/$6A3F/$6ABD`, sets `$056B` (town code), `$056C` (palace code), `$0706/$0707` (region and world), mutes music | 1-2 NMIs **[I]** |
| 2 | Mode 07 `bank7_code12` (`$C4A4`) → `LC722` | Advances mode | 1 NMI |
| 3 | **Mode 08: idle for NMI; the main thread works** (`prg7.asm:208-222`) | `$0100 = $40` (NMI only plays sound), then `JSR bank7_code13` (`$C4CB`, `prg7.asm:895-1062`): zeroes RAM (`bank7_Set_Memory_300_4FF_and_00_DF_to_Zero`), loads area and enemy pointers, expands the area object list into the `$6000` tile map (`bank7_process_map_data` `$C755`, `LC89D`), copies area data to `$6A00…`. Then `$0100 = $C0`. | **Pure CPU time, no NMI work.** Not measured; **[I]** a few frames. This is the "decode" the sanity check mentioned. |
| 4 | Mode 09, sub-state 0: `LD25E` (`$D25E`) | `bank7_Fill_Screen_with_Tile_Code_F4…` (`$D2BE`, `prg7.asm:2989`) erases **nametable 1**: 1024 `STA $2007` at 9 cycles each ≈ **9.2k cycles** | 1 NMI, ~31% of a frame |
| 5 | Sub-state 1: `LD269` | Same for **nametable 0**, and zero the scroll | 1 NMI, ~9.2k cycles |
| 6 | Sub-state 2: `bank7_Set_PPU_Macro_for_Palettes` (`$D05B`, `:2611`) | Builds a 32-byte palette macro from `$7919`/`$79A9` in the `$0302` buffer. Written by the next NMI's macro step. | 1 NMI |
| 7 | Sub-state 3: `bank7_code19` (`$D0FC`) | Calls bank-0 `L96A8` twice (`$074F = $80`, then `$40`) to draw the status panes (inferred) | 1 NMI |
| 8 | Sub-state 4: `LD120` (`$D120`, `:2714`) | Loops the column-draw state machine `L9A04` (`prg0.asm:4077`) while placing enemies. `$0722` is preset to `$0F` (`prg7.asm:1069-1070`), and the machine stops at `$0740 == 5` and at `0` (`:2729-2738`), so each outer iteration takes **two NMIs**; the buffer it fills at `$0302` is written by the following NMI's macro step. | **16 iterations × 2 NMIs ≈ 32 NMIs [I]** |
| 9 | Mode 0A `LC62F` | Swap CHR bank (`$076E`), `Side_View_Initialization_when_entering_a_Key_Area` (`prg0.asm:2090`): copies the sprite-0 bytes to `$0200`, zeroes `$0300/$0400` | 1 NMI |
| 10 | Mode 0B | Side-view main; `$0726` cleared; screen visible | |

Estimated total, **[I]**: about 38-45 frames (0.6-0.75 s) plus the unmeasured main-thread time of step 3. Nearly all of that is pacing the game imposes on itself in step 8 (two NMIs per group of columns), not throughput limits: even the nametable erase (step 4-5) fits inside one frame each. Consequences for M4:

- **Cart nametable RAM plus a copy engine would not shorten step 8 on its own.** The game would need patching to run more state-machine steps per NMI, since each NMI only writes what the previous NMI built into `$0302`.
- The decode (step 3) and the erases (steps 4-5) are the parts a cart could actually speed up.
- Measurement plan (for M0): per frame, sample `$0736`, `$073D`, `$0740`, `$0722`, `$0100` and `$0726`, and count `$C07B` entries. Phase boundaries show up as changes in `$0736`/`$073D`; step 3 shows up as a run of frames with `$0100 = $40`; lag frames show up as video frames without `$C07B`.

---

## Open questions

1. **Revision and byte-identity.** Which Zelda II revision does the disassembly match, and does it match once the PRG0-6 tail stubs are restored? The comment bytes already show the fix: uncomment `prg4.asm:6685-6718` and its siblings in each bank. M0's check should compare PRG with the tails masked, then confirm with the tails restored.
2. **Large enemies and bosses.** Does any enemy (Iron Knuckle, Thunderbird, Horsehead, Carock, Barba, the Great Palace bosses) draw more than 6 sprites into its `$18`-byte block and spill into the next block or `$38-$4F`? I did not read the individual `bank7_Enemy_Routines2_*` routines. This decides whether the cart can assume 6-sprite blocks.
3. **Save slots versus the tile map.** Both claim `$6000+`. One Mesen write trace (make a save, then enter an area) settles which region is the battery save.
4. **Where is the object-list to tile-map expansion?** I located the calls in `bank7_code13` (`bank7_process_map_data` and `LC89D`) but did not read their cost. A cycle count between `$C4CB` and its return would give phase 3's real length.
5. **What are `$B5`, `$0746` and `$0747`?** `$B5 ≠ 0` gates the rotation and `$0746`/`$0747` select PPU_CTRL bits for the lower and upper bands, but I inferred both from usage only.
6. **Sprite-0 hit line.** Record when `$2002` bit 6 first reads set, for each of Link walking in a palace, a town, the pause menu and dialog. That fixes the no-draw window precisely.
7. **Stale sprite-0 flag.** The gameplay site at `$D4B2` has no delay before spinning; the pause and dialog sites do. If the flag from the previous frame were still set the spin would pass immediately. I believe the NMI's own PPU work pushes it past the pre-render line first, but I haven't proved it.
8. **Sprite 1 (`$04-$07`) and OAM `$38-$4F`.** Nothing I read claims them. Check in a Mesen OAM viewer during palace combat which objects land there.
9. **`$0100 = $40` window.** `bank7_code13` also runs from the `$076C` dispatch tables (`LC364` entry 1). I read the main-thread path only; confirm whether that second path also leaves NMI in the sound-only state.
10. **Title/intro NMI (`bank5_A610`).** It has its own scroll, DMA and macro logic. I read it for the DMA and mask order only, not its lag behaviour.
