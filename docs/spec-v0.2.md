# Spec v0.2: cartridge sprite compositor

*Draft, 2026-11-01. Replaces [the original spec](00-original-spec.md). The reasoning behind the changes is in the [sanity check](01-sanity-check.md); the Mesen2 hook research is in [notes/mesen2-hooks.md](notes/mesen2-hooks.md).*

## Open decisions

| # | Decision | Status in this draft |
|---|---|---|
| D1 | Chip name | **Open.** "MMC6" is a placeholder; the class name is `Mmc6x`. |
| D2 | Strict connector rule | **Assumed yes, waiting on your confirmation.** Section 1 is written as binding. |
| D3 | Default palette policy | **Open until the M2 test ROM** shows both options side by side. |
| D4 | Order of work | Mega Man 2 first, then Zelda II. |
| D5 | Whole-sprite mode design | **Snoop internal RAM writes** to `SHADOW_PAGE` (section 7). |

## Phases

Each block is tagged with when it's needed, and M2 builds them in this order:

| Tag | Needed for | Blocks |
|---|---|---|
| **[A]** | Mega Man 2 Phase A (flicker fix, no game-logic changes) | MMC1 core, snooping, line rescue, palette policy, no-draw window, ID/CTRL/STATUS, debug counters |
| **[B]** | Mega Man 2 Phase B (lift the 64-sprite cap). Zelda II doesn't need it: its fixed OAM blocks total 55 sprites at most. | Extended OAM page |
| **[Opt]** | Only if testing shows it's worth it | Whole-sprite mode, scanline IRQ |
| **[Res]** | Reserved, waiting on M0 baseline numbers or profiling | Copy engine and cart nametable RAM, 1 KB CHR banking, math unit |

---

## 1. Connector rule [A]

The mapper may use only:

- **CPU side:** A0–A14, D0–D7, R/W, M2 and /ROMSEL. This includes every CPU read and write that crosses the data bus: PPU register accesses, internal RAM writes, and OAM DMA bytes.
- **PPU side:** A0–A13, D0–D7, /RD, /WR and /A13. It drives CIRAM /CE and CIRAM A10.
- **Its own output:** /IRQ.
- **Cart memory:** PRG-ROM, PRG-RAM, CHR-ROM or CHR-RAM, and mapper-internal RAM.

It may **not** use PPU internals: the dot counter, the `v`/`t`/`x`/`w` registers, OAM, secondary OAM, palette RAM, or the PPU's own sprite evaluation.

**Derivable clause.** A Mesen convenience value may be used only when a real cart could derive the same value from connector signals at that moment. Each such use gets a comment naming the signal. Known uses:

- `MemoryOperationType::Read` vs. `PpuRenderingRead` in `MapperReadVram`. A cart sees the matching `$2007` access on the CPU bus.

**In code:** the mapper may call into the PPU object only to forward `ReadRam`, `WriteRam` and `PeekRam` from its snoop handlers. A review checklist item (and a grep in the build script) enforces this.

**Hardware plausibility note.** A real cart would hold a private copy of CHR inside its FPGA so it can read sprite patterns while the PPU reads the CHR chip. For CHR-RAM it keeps the copy current by watching PPU /WR. Building one line buffer takes at most 32 sprites × 2 pattern bytes in the PPU's 64-dot sprite-fetch window (about 12 µs). That's comfortable for an FPGA cart.

## 2. Base mapper and header [A]

- **MMC1-compatible core.** $8000–$FFFF behave exactly like Mesen's `MMC1`: serial register, PRG/CHR banking, and mirroring through CIRAM A10. Mega Man 2 (SGROM-class, 8 KB CHR-RAM) and Zelda II (SKROM, 128 KB CHR-ROM, battery PRG-RAM) run unchanged apart from the header.
- **PRG-RAM:** 8 KB at $6000–$7FFF, with MMC1 enable semantics. Battery per the header.
- **Header:** NES 2.0, mapper **3840**, submapper 0. This number is private and unofficial. NES 2.0 has no reserved private range, and Mesen doesn't use 3840; check nesdev's mapper list before any public release. It's a single constant, so it can change.
- **Implementation:** `class Mmc6x : public MMC1` in `Core/NES/Mappers/Homebrew/`.
- **IRQ is off at power-on and reset, and stays off unless a game enables it.** Neither target game expects one. Mega Man 2's IRQ vector falls into its reset code, and Zelda II's points into data that jams the CPU ([notes/mm2-engine.md](notes/mm2-engine.md) §3, [notes/z2-engine.md](notes/z2-engine.md) §1).
- **OAM DMA timing in the target games.** Both DMA from `$0200` once per non-lag NMI, with rendering off. On a lag frame there's no DMA, the PPU keeps showing the previous table, and so does the cart's shadow. That matches automatically, because the shadow only changes on $2004 writes.

## 3. Snooping [A]

The mapper hooks CPU accesses to all of $2000–$3FFF (decoded by `addr & 7`, so mirrors count), plus $4014. It records what it needs and forwards every access to the PPU unchanged.

| Access | What the mapper keeps |
|---|---|
| Write $2000 | sprite size (bit 5), sprite pattern table (bit 3), BG pattern table (bit 4) |
| Write $2001 | BG enable (bit 3), sprite enable (bit 4), BG left-8 (bit 1), sprite left-8 (bit 2) |
| Read $2002 | `w` ← 0. `PeekRam` must not do this. |
| Write $2003 | `oamAddr` ← value |
| Write $2004 | `oam[oamAddr]` ← value, then `oamAddr` ← `oamAddr + 1`. If this happens while in-frame, set `STATUS.oamUntrusted` and suppress compositing until the next V-blank. The real PPU's behavior for $2004 writes during rendering isn't something the shadow can follow. |
| Write $2005 | if `w` = 0: `fineX` ← value & 7. Then `w` ← !`w` |
| Write $2006 | `w` ← !`w` |
| Write $4014 | an OAM DMA starts; the next 256 $2004 writes are DMA (they arrive through the $2004 hook) |
| Read $FFFA | NMI vector fetch: V-blank has started. `STATUS.vblank` ← 1 (only $FFFA is hooked so counters latch once) |

Two rules keep the OAM shadow matching the real PPU:

- **OAMADDR zeroing.** The PPU sets OAMADDR to 0 during the sprite-fetch phase of every rendered line. So when the mapper sees fetch counter `n` reach 33 (below), it sets `oamAddr` ← 0. Games that DMA without writing $2003 depend on this. It also means sprite evaluation always starts at entry 0.
- **Coarse scroll isn't needed.** The compositor works in screen space, like hardware sprites: screen line, tile column and fine X are enough.

### 3.1 Fetch tracking

This uses the same convention as Mesen's Rainbow mapper, so its code carries over.

- **In-frame and line start.** Three identical consecutive nametable reads mean dot 1 of a new line. On the first one after being out of frame:
  - If an NMI vector fetch has happened since `inFrame` last dropped, this is line 0 of a new frame: `inFrame` ← 1 and `line` ← 0.
  - If not, rendering was switched back on mid-frame and the line number is unknown. Set `inFrame` ← 1 but suppress all compositing until the next V-blank. A failure then looks like stock flicker, not sprites on the wrong lines.

  After that, each detection does `line` ← `line + 1`. Every detection also sets `n` ← 0.
- **Out of frame.** No PPU read for 3 CPU cycles (counted in `ProcessCpuClock`) clears `inFrame`. That's V-blank, or rendering switched off.
- **Fetch counter `n`.** It goes up on every nametable (not attribute) fetch while in-frame:
  - `n` = 1–32: tile columns `k` = 2–33 of line `line`
  - `n` = 33–40: sprite-fetch phase (garbage nametable fetches plus sprite pattern fetches)
  - `n` = 41–42: tile columns `k` = 0–1 of line `line + 1`
  - In general, `k = (n + 1) mod 42`.
- **Pattern fetches.** The attribute and two pattern fetches that follow a nametable fetch belong to the same `k` and line.
- **Only background fetches are touched.** Merging (4.3) and attribute override (5) apply only to fetches that belong to `n` ∈ {1–32, 41–42}. Every other fetch is returned exactly as read from cart memory:
  - `n` = 33–40: the sprite phase. This includes the pattern fetches for the PPU's own 8 hardware sprites, which must never be altered.
  - `n` = 43–44: the two dummy nametable reads at the end of each line.

  The formula `k = (n + 1) mod 42` gives a value for every `n`, but only these ranges use it.

## 4. Line rescue [A]

### 4.1 Which sprites the PPU drops

- **Visibility rule.** With sprite height `h` (8 or 16), sprite `i` (Y = `oam[4i]`) is on screen line `L` exactly when `0 ≤ L − 1 − Y < h`. Sprites never appear on line 0.
- **The PPU's pick.** The PPU draws the **first 8** visible sprites in OAM order (index 0 upward).
- **Dropped set `D(L)`.** Every other visible sprite on line `L`, in OAM order.

The overflow-flag hardware bug changes only the flag, not which sprites are drawn, so it doesn't matter here.

### 4.2 Building line L's buffer

**When.** At fetch counter `n` = 33 of line `L − 1`, which is when the real PPU fetches line L's sprite patterns. Use the OAM shadow and the CHR banking in effect at that moment, so mid-frame CHR bank switches behave like real sprites.

Do not build it at line-start detection. By then, tile columns 0–1 of line L have already been fetched (at `n` = 41–42 of line L − 1).

**What goes in.** The composite set is `C(L) = D(L)` (if `CTRL.rescue`) followed by visible extended-OAM entries (if `CTRL.extOam`, section 6). Priority runs from first to last. At most **32** entries per line are kept (`N_LINE`). Any beyond that are skipped and `STATUS.lineCap` is set.

**Result.** A 256-entry buffer `B_L[x]`. Each entry holds the frontmost opaque pixel from `C(L)` at screen column `x`, found by walking `C(L)` in priority order:

| Field | Meaning |
|---|---|
| `color` | 1–3, or 0 for empty |
| `pal` | sprite palette 0–3 |
| `behind` | attribute bit 5 |
| `owner` | index in `C(L)` |

**Pattern addressing** is identical to the PPU's:

- **8×8:** table from $2000 bit 3.
- **8×16:** table from tile bit 0, tile `& $FE` for the top half and `| $01` for the bottom.
- **Row:** `L − 1 − Y`.
- **Flips:** horizontal from attribute bit 6. Vertical from attribute bit 7, and in 8×16 mode it spans all 16 rows.

As on the real PPU, a front pixel's `behind` bit decides priority against the background, even if a sprite further back has front priority.

### 4.3 Merging into background fetches

Lines outside `WIN_TOP`–`WIN_BOTTOM` pass through untouched.

Compositing also happens only while sprites are enabled ($2001 bit 4).

On each background pattern fetch (low or high byte) for tile column `k` on line `L`:

1. Read the original byte from cart CHR at the address the PPU asked for. That's what the PPU would have received.
2. For each pixel `p` = 0–7 (bit `7 − p`), compute screen `x = 8k + p − fineX` using `fineX` **at this fetch**. Combine both planes to get the background color `c_bg`.
3. If `0 ≤ x < 256`, the sprite left-8 mask allows it (`x ≥ 8`, or $2001 bit 2 set), `B_L[x].color ≠ 0`, and (`!behind` or `c_bg == 0`): output the remapped composite color (section 5) for that pixel. Otherwise output `c_bg`.
4. Return the plane byte of the merged slice that the PPU asked for.

**Known limitations** (each is covered by the no-draw window or by choosing scenes):

- **Mid-line fine X changes.** Tiles already prefetched under the old fine X misalign for up to 2 tiles on the split line.
- **Left-edge masking.** Composited pixels already honor the sprite left-8 mask. They are also hidden by the **BG** left-8 mask ($2001 bit 1), because the PPU masks them as background pixels. That can't be avoided.
- **Rendering switched off.** With BG rendering off, there are no background fetches to merge into, so composited sprites vanish. If rendering is switched off and back on mid-frame, compositing stops until the next V-blank (3.1). MMC5's line counter has the same weakness. Both target games use NMI, so this shouldn't come up.
- **Sprite 0.** Sprite 0 is always index 0 and is never dropped. But composited pixels make transparent background opaque, so if they overlap sprite 0, the hit happens earlier. Keep sprite 0 inside the no-draw window or away from rescued sprites.
- **Debugger viewers.** Mesen's tile, nametable and sprite viewers don't show composited pixels (see the hooks note).

### 4.4 No-draw window

`WIN_TOP` and `WIN_BOTTOM` (inclusive, 0–239, defaults 0 and 239). Compositing happens only on lines inside the window. Use it for HUDs, sprite-0 split lines, and mid-frame scroll splits.

- **Zelda II:** sprite 0 (8×16, top line 15) marks a HUD split somewhere in lines 15–30, after which the game rewrites $2000 and $2005. Start with `WIN_TOP` = 32, and set the exact value from M0's measurement of when the hit fires.
- **Mega Man 2:** no splits and no sprite-0 use, so the full window works.

## 5. Palette policy [A]

For each sprite palette `s` (0–3), two registers:

- **`PALMAP_s`:** bit 7 is override enable; bits 1–0 are the target BG palette.
- **`PALREMAP_s`:** which BG color index each sprite color becomes. Bits 1–0 for color 1, bits 3–2 for color 2, bits 5–4 for color 3. The default `$39` is the identity mapping.

**Attribute fetch for tile column `k` on line `L`:**

- If `CTRL.palOverride` is set and any pixel of the slice (screen `x` from `8k − fineX` to `8k − fineX + 7`) has a composite owner with override enabled, return `target * 0x55` for the **highest-priority** such owner. That forces this slice's palette on this line only.
- Otherwise return the real attribute byte.

The decision skips the `behind` test, because the slice's background pattern isn't known yet at attribute time. A sprite hidden entirely behind the background can therefore still recolor its slice. That's rare, and accepted.

**Composite pixel color.** `PALREMAP_pal[color]` is drawn in whatever BG palette the slice ends up with.

**The trade-off.** With overriding on, the background pixels in that slice switch palette too. That's the clash described in the sanity check. With it off, the background stays correct but sprite colors depend on what's behind them. D3 picks the default after the M2 test screen shows both.

## 6. Extended OAM page [B]

- **Location:** $5100–$51FF, read/write. 64 entries in standard OAM format (Y, tile, attribute, X). Same sprite size and pattern table as hardware sprites.
- **Always composited.** These entries never become hardware sprites. In each line's buffer they come after `D(L)`, so they're lower priority.
- **Hiding entries:** Y = $EF–$FF.
- **Intended use:** a game's OAM writer, patched so that when it reaches the end of its 64-entry buffer, it continues into this page instead of stopping.

## 7. Whole-sprite mode [Opt]: defined after the M2 seam test

**Problem it solves.** Line rescue can split one sprite: the rows where the PPU kept it stay a hardware sprite in its real palette, and the rows where it was dropped get composited in a BG palette. That leaves a visible seam.

**Idea.** The cart builds the OAM page that DMA actually reads, at $5200–$52FF. The game's `LDA #$02 / STA $4014` is patched to `LDA #$52`. At the $4014 write, the cart takes a snapshot of the game's OAM buffer. It then demotes whole sprites (never entry 0, which protects sprite-0 hit) until no line has more than 8 hardware sprites. Demoted sprites are hidden in the output page (Y = $FF) and composited on every row they cover.

**Open choice (D5): decided — snoop internal-RAM writes.** The mapper snoops CPU writes to `$0000–$1FFF` matching `SHADOW_PAGE & $07` (default `$02`). When `$4014` is written while `CTRL.wholeSprite` is set, the mapper snapshots the shadow page into `OAM_OUT` (`$5200–$52FF`), keeps entry 0 in hardware OAM, greedily demotes any later sprite whose scanline range hits the 8-per-line hardware limit (setting its `OAM_OUT` Y byte to `$FF`), and composites demoted sprites whole across all their rows.

**Registers if adopted:** `CTRL.wholeSprite`, `SHADOW_PAGE` ($500C, default $02). The output page is read-only at $5200–$52FF.

## 8. Scanline IRQ [Opt]

- **Trigger:** at line-start detection for `line == IRQ_LINE` when `IRQ_CTRL` bit 7 is set. The IRQ is asserted and `STATUS.irq` is set.
- **Acknowledge:** reading STATUS (not `PeekRam`) clears it.
- **Purpose:** test ROM splits. Neither target game needs it.

## 9. Expansion blocks (`$5010–$503F`) [Res]

- **Copy engine and cart nametable RAM ($5010–$5017).**
  - `$5010` W `NT_CTRL`: bit 0 enables 4 KB cart-side nametable RAM at `$2000–$2FFF` (disabling CIRAM); bit 1 selects 4-screen mapping (when clear, MMC1 mirroring applies to cart nametables 0–1).
  - `$5011`/`$5012` W `COPY_SRC_LO`/`HI`: CPU source address in cart space (`$6000–$FFFF`).
  - `$5013`/`$5014` W `COPY_DST_LO`/`HI`: PPU destination address (`$0000–$1FFF` CHR-RAM, `$2000–$2FFF` cart NT RAM).
  - `$5015`/`$5016` W `COPY_LEN_LO`/`HI`: byte count (1–4096).
  - `$5017` W `COPY_CMD`: bit 0 executes immediately; bit 1 defers execution until the next V-blank (`$FFFA` or idle).
  - `$5017` R `COPY_STATUS`: bit 0 = deferred copy pending, bit 7 = last copy completed.
- **Math unit ($5020–$502A).**
  - `$5020`/`$5021` W `MATH_A_LO`/`HI`: 16-bit unsigned operand A.
  - `$5022`/`$5023` W `MATH_B_LO`/`HI`: 16-bit unsigned operand B.
  - `$5024–$5027` R `MUL_R0–R3`: 32-bit unsigned product `A × B`, readable immediately.
  - `$5028`/`$5029` R `DIV_Q_LO`/`HI`, `$502A` R `DIV_REM`: 16÷8 unsigned quotient `A ÷ B_LO` and remainder (`$FFFF`/`$FF` on divide by zero).
- **1 KB CHR banking ($5030–$5038).**
  - `$5030` W `CHR_CTRL`: bit 0 enables 1 KB CHR banking (overriding MMC1 4 KB banks); bit 1 defers bank updates to the next V-blank.
  - `$5031–$5038` W `CHR_BANK0–7`: 1 KB CHR bank for `$0000`, `$0400`, …, `$1C00`.
- **$5040–$50EF:** unassigned.

## 10. Register map

All registers are in $5000–$52FF. Reads of read-to-clear registers clear only on a real CPU read; `PeekRam` (the Mesen debugger) never has side effects.

| Address | R/W | Name | Tag | Contents |
|---|---|---|---|---|
| $5000 | R | ID | A | `$4D` |
| $5000 | W | CTRL | A | bit 0 compositor master enable (0 = plain MMC1 plus snooping, used for oracle runs) · bit 1 line rescue · bit 2 extended OAM · bit 3 palette override · bit 4 whole-sprite mode [Opt]. Power-on `$00`. |
| $5001 | R | STATUS | A | bit 7 V-blank seen (clears on read) · bit 6 in-frame (live) · bit 5 line cap hit this frame (clears on read) · bit 4 OAM shadow untrusted this frame (clears on read) · bit 0 IRQ pending [Opt] (clears on read) |
| $5002 | W | WIN_TOP | A | first composited line (default 0) |
| $5003 | W | WIN_BOTTOM | A | last composited line (default 239) |
| $5004–$5007 | W | PALMAP0–3 | A | bit 7 override, bits 1–0 target BG palette (default `$00`) |
| $5008–$500B | W | PALREMAP0–3 | A | color index map (default `$39`) |
| $500C | W | SHADOW_PAGE | Opt | game OAM buffer page for whole-sprite mode (default `$02`) |
| $500D | W | IRQ_LINE | Opt | scanline for the IRQ |
| $500E | W | IRQ_CTRL | Opt | bit 7 IRQ enable (power-on and reset `$00`) |
| $5010–$5017 | R/W | NT/COPY | Res | cart nametable RAM and copy engine (section 9) |
| $5020–$502A | R/W | MATH | Res | 16×16 multiply and 16÷8 divide (section 9) |
| $5030–$5038 | W | CHR_CTRL/BANK | Res | 1 KB CHR banking with V-blank swap (section 9) |
| $50F0 | R | DBG_ROWS_LO | A | (sprite, line) pairs composited last frame, low byte. The $50F0–$50F3 counters latch "last frame" at each NMI vector fetch and have no read side effects. |
| $50F1 | R | DBG_ROWS_HI | A | same, high byte |
| $50F2 | R | DBG_MAX_DROP | A | most hardware sprites dropped on any one line last frame |
| $50F3 | R | DBG_CAP_LINES | A | lines that hit `N_LINE` last frame |
| $5100–$51FF | R/W | EXT_OAM | B | 64 extra sprites, always composited |
| $5200–$52FF | R | OAM_OUT | Opt | cart-built OAM page for whole-sprite mode |

A game's init patch for Phase A writes CTRL (`$0B`: master, rescue, palette override), the palette maps, and the window.

## 11. Save states and debugging [A]

- **`Serialize`** must cover all snooped and derived state: `w`, `fineX`, `oamAddr`, the OAM shadow, `$2000`/`$2001` bits, `inFrame`, `line`, `n`, the idle counter, the current and next line buffers, every register, and the extended OAM page.
- **`GetMapperStateEntries()`** exposes CTRL, STATUS, the window, the palette maps, the debug counters, and per-line drop counts for the last frame. They show in Mesen's register viewer.
- **Lua** reads the debug counters through Mesen's memory API, which peeks without side effects.

## 12. Test hooks

- **Oracle runs.** Set CTRL bit 0 to 0 and turn on Mesen's "remove sprite limit" (with "auto re-enable" off). The PPU then draws every sprite, which is the ground truth for the compositor run with CTRL bit 0 set. Never run both at once, or dropped sprites get drawn twice.
- **Test ROM.** Each M2 screen (roadmap M2 list) sets its CTRL bits explicitly, so features can be tested one at a time.
