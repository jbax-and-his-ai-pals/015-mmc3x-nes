# Spec sanity check (v0.1)

*Reviewed 2026-11-01 against [the original spec](00-original-spec.md).*

## Bottom line

The central idea works. A cartridge can watch the PPU fetch background tiles and hand back its own pattern bytes. That lets it draw objects the 8-sprites-per-line limit would have dropped. This has precedent: Nintendo's MMC5 already substitutes nametable, attribute and pattern data on every fetch, and Mesen's MMC5 code shows how ([MMC5.h](https://github.com/SourMesen/Mesen2/blob/master/Core/NES/Mappers/Nintendo/MMC5.h)).

These need to change before any code is written:

| # | Problem | Severity | Fix |
|---|---|---|---|
| 1 | Shadow VRAM DMA writes into the console's VRAM, palette and OAM. A cartridge can't reach any of them. | Blocker | Re-scope it to memory the cart owns (CHR-RAM, cart-side nametable RAM). That version is faster than the original. |
| 2 | Composited objects can only use background palettes, one palette per 8×8 cell. "Seamless" isn't achievable. | Biggest visual risk | Prototype it first in a test ROM, then pick a palette policy per game. |
| 3 | As specified, the ALU is slower than the 6502 code it replaces. | Design flaw | Drop per-pair hit checks. Keep multiply/divide. Add a batch query only if profiling shows collision matters. |
| 4 | "Locked 60 FPS" is assumed, not measured. Moving sprites to a new layer doesn't remove CPU work. | Expectation risk | Measure lag first. Promise the flicker fix; treat the lag fix as a hypothesis. |
| 5 | The five-registers-per-tile entity interface costs as much CPU as writing OAM, and it needs big game patches. | Design flaw | Reuse OAM's own format and snoop OAM DMA instead (see [Recommended shape](#recommended-shape-for-v02)). |
| 6 | Test-target errors: the Mecha Dragon is background, not sprites. Zelda II's graphics are ROM, so there are no tile uploads to speed up. | Factual | Retarget (see [Test targets](#test-targets)). |
| 7 | "MMC6" is the name of a real Nintendo mapper (StarTropics). | Naming | Rename. |

## The rule that makes "no Console of Theseus" enforceable

Mesen makes it easy to cheat. Inside the emulator, a mapper can read the PPU's dot counter, scroll registers, OAM and palette directly. A real cartridge can't. So the project needs one governing rule:

> **Connector rule.** The mapper may use only what crosses the 72-pin cartridge connector, plus memory that lives on the cartridge.

What a cartridge actually sees ([NESdev: Cartridge connector](https://www.nesdev.org/wiki/Cartridge_connector)):

- **CPU side:** A0–A14, D0–D7, R/W, M2, /ROMSEL (A15 NAND M2), and an /IRQ output. The data bus is shared, so the cart can watch every CPU read and write. That includes writes to $2000–$2007 and the 256 bytes an OAM DMA copies out of internal RAM.
- **PPU side:** A0–A13, D0–D7, /RD, /WR, /A13, plus CIRAM /CE and CIRAM A10. Those last two let the cart decide how the console's 2 KB of nametable RAM is mapped, or switch it off and supply its own.
- **Not available:** no /NMI, no V-blank signal, and no access to palette RAM or OAM (both are inside the PPU chip). The cart also can't drive the PPU address bus.

Every feature below is checked against this rule. In code, the mapper should learn things only through Mesen's bus hooks: register reads and writes, `MapperReadVram`, `NotifyVramAddressChange`, and the CPU clock hook. It should never reach into the PPU object.

## Feature by feature

### Name

MMC6 is Nintendo's MMC3 variant used in StarTropics I and II (iNES mapper 4, NES 2.0 submapper 1), and Mesen already emulates it inside its MMC3 code. Reusing the name will confuse ROM headers, code, and anyone on NESdev you talk to. Pick a new one (decision D1).

### Bus monitoring (§2)

Mostly right. Corrections:

- **There is no "/VBL" on the connector.** V-blank has to be inferred. Options: the PPU bus goes quiet (MMC5's method; Mesen's version counts down `_ppuIdleCounter` after the last PPU read), the CPU fetches the NMI vector at $FFFA/$FFFB, or the CPU reads $2002.
- **Add the signals the design needs:** /ROMSEL, /A13, CIRAM /CE, CIRAM A10 and /IRQ.

### Extended sprite compositor (§2, "PPU-snooping blitter")

**Why it works.** The PPU fetches each 8-pixel background tile in a fixed order: nametable byte, attribute byte, pattern low, pattern high.

- The nametable fetch address is the PPU's internal scroll position: coarse X, coarse Y and nametable.
- The pattern fetch address carries the row within the tile (fine Y).
- Counting fetches on a line gives the screen column.
- Spotting the start of each line gives the scanline. MMC5 does this by noticing that the PPU reads the same nametable address several times at the end of a line.

So the cart knows exactly which 8 pixels of which line it's about to supply, without counting dots. A real cart would build the next line's composite while the current line draws, the way a sprite line buffer works. That's within reach of an FPGA cart.

**What the spec misses:**

1. **Palette.** Background pixels choose from the 4 background palettes, never the 4 sprite palettes. The PPU picks one palette for each 8-pixel tile slice it fetches. Normally the attribute table sets that per 16×16 area. A mapper that overrides attribute fetches (MMC5 does this by returning `palette * 0x55`) can choose it per 8-pixel slice of each scanline. So for every slice an object overlaps, there are two choices:
   - **Keep the slice's palette.** The background is untouched, but the object is drawn in the wrong colors.
   - **Override the slice's palette.** The object gets closer colors, but the background pixels in that 8-pixel slice are recolored. That's ZX-Spectrum-style attribute clash. It's limited to 8-pixel-wide strips on the object's own lines, and it moves with the object.

   Neither is "seamless." This is the biggest risk to the before/after video, so the roadmap prototypes it first.

   **Split sprites.** The PPU drops sprites line by line, so a sprite can be dropped on only some of its rows. With per-line rescue, those rows are composited in a background palette while the rest stay a hardware sprite in its sprite palette. That leaves a visible seam across the sprite. See the whole-sprite option under [A better interface](#extended-sprite-compositor-2-ppu-snooping-blitter).
2. **Priority against real sprites.** Composited pixels are background pixels. Every front-priority hardware sprite draws over them, and every behind-background sprite hides behind them. The mapper controls priority between its objects and the background, but not against hardware sprites. "Per-pixel priority" is true only in that narrower sense.
3. **Fine X scroll.** The 3-bit fine X scroll never appears on the PPU bus. Without it, composited objects sit 0–7 pixels away from where a hardware sprite would be. Fine X comes only from the *first* write to $2005. Which write is "first" depends on the PPU's write toggle: writes to $2005 and $2006 flip it, and reads of $2002 reset it. So the cart has to track all three. It can decode them from A0–A14 and /ROMSEL. Coarse scroll comes free from the fetch addresses, including mid-frame splits like Zelda II's status bar.

   The full list the cart has to snoop:
   - **$2000:** sprite size and sprite pattern table.
   - **$2001:** rendering on/off and the left-column masks.
   - **$2002 reads:** reset the write toggle.
   - **$2003:** OAM DMA starts at this address.
   - **$2005 and $2006:** scroll.
   - **$4014:** OAM DMA.
4. **Capacity per slice.** "Zero dropped draw calls" needs a stated limit: how many objects can overlap one 8-pixel slice and still be merged. Pick a number (8 is reasonable) so the design stays honest about hardware cost.
5. **Sprite 0.** Composited pixels turn transparent background pixels opaque. If they land on sprite 0, the hit happens at a different time. Zelda II uses sprite 0 for its status-bar split, so the compositor needs a no-draw window.
6. **Total capacity.** 32 single 8×8 tiles is half of OAM. A Mega Man 2 enemy is often 4 or more tiles, and a Zelda II knight is several 8×16 tiles.

**A better interface than five registers per tile.** Writing index, X, Y, tile and attribute takes five `STA abs` (20 cycles, plus the loads) per tile. That's the same cost as writing four OAM bytes. It saves no CPU, and it means rewriting each game's sprite code. Instead, reuse the format the games already produce:

- **Overflow rescue.** The cart watches the $4014 write and the 256 OAM bytes that follow on the CPU data bus. It now has the frame's whole sprite table. It can run the PPU's own 8-per-line evaluation, so it knows exactly which sprites the PPU will drop on each line, and it draws only those dropped slices into the background. The game needs no changes. Sprites that fit stay hardware sprites with their correct palettes, and only the overflow is composited. The catch is the split-sprite seam described above.
- **Whole-sprite rescue (option for v0.2, decided in M2).** Patch one byte so the game's $4014 points at a cart page instead of $02. The cart already sees the game write its OAM buffer at $0200 (those writes cross the shared data bus), so it can serve that page itself. Serving it lets the cart choose which sprites stay hardware sprites. It can pull whole sprites out of OAM and composite them entirely, so no sprite is split across two palettes.
- **Extended OAM page.** Some games also hit the 64-sprite total. Mega Man 2 does: its drawing routine stops at 64. For those, the cart exposes another 256-byte page in OAM format (for example $5100–$51FF). The game's OAM writer is patched to continue into that page instead of stopping. Small patch.

After that, the game's own flicker rotation isn't needed. But remove it only once the rescue works. Rotation is what keeps dropped sprites visible half the time; remove it early and they disappear for good.

Removing rotation also fixes the draw order. Whatever sits late in OAM then gets composited every frame. If that's Mega Man or a boss, the player becomes the object with the clashing colors. So the patch must keep the player and boss at low OAM indices, which is what the original spec meant by "retain player and main boss in standard hardware OAM."

### Shadow VRAM DMA (§2)

**As written, it's impossible.** The cart can't write the console's 2 KB of nametable RAM, because the PPU drives its address lines and /WR. Palette RAM and OAM sit inside the PPU and never touch the bus. And there's no /VBL pin to trigger on.

**Re-scoped, it's better than the original:**

- **The cart can own its graphics memory.** Mega Man 2 already has 8 KB of CHR-RAM on the cart. The new mapper can also supply its own nametable RAM, like four-screen boards or MMC5's ExRAM-as-nametable mode, by disabling CIRAM and answering nametable reads itself.
- **Cart-owned memory can be written at any time and any speed,** with no V-blank window, because the copy happens inside the cart. Add a "swap on next V-blank" option (double buffering) so tiles that are on screen don't tear.
- **Palette and OAM stay where they are.** Palette updates stay on the CPU through $2007; that's 32 bytes and cheap. OAM stays on $4014.
- **The spec's ~160–200 bytes/frame figure for $2007 is fair.** NTSC V-blank is about 2,273 CPU cycles, OAM DMA uses 513 of them, and `LDA abs,X / STA $2007` costs 8 cycles per byte.

### Collision & vector ALU (§2)

- `LDA $500C` takes 4 cycles, not 2.
- A box check needs 8 operands, but the register map holds two 16-bit values. `MMC6_CHECK_HITBOX` can't map onto these registers.
- Writing 8 operands costs about 56 cycles (`LDA zp` + `STA abs` each). A typical 6502 box check on 8-bit coordinates costs about 20–40 cycles, and it exits early when the X axis misses. The ALU version is slower.
- No register selects the operation (Euclidean, Manhattan or box), and an 8-bit result can't hold a 16-bit distance. Raycasts have no registers at all.
- **The scale is small.** A scene with 6 enemies and 3 shots needs about 18 box checks, under 1,000 cycles. A frame is 29,780 cycles, so even a free collision unit saves at most ~2–3% of a frame. Collision is very unlikely to be what causes lag. Profile first.

Worth keeping: a multiply/divide unit (MMC5 has an 8×8 multiplier at $5205/$5206, so there's precedent). Possibly also a batch query ("which registered boxes overlap this one?"), but only if profiling shows collision is hot.

### Performance claims (§3)

- **Measure lag frames, not FPS.** The NES always outputs 60 frames a second. Slowdown shows up as lag frames: the game misses a frame of logic and the picture repeats. The metric is lag frames per minute in a fixed scene.
- **A new sprite layer fixes flicker, not CPU load.** The game still runs every object's AI, movement and collision. Lag only improves if the cart takes over work the CPU was doing (building OAM, rotating it, maybe expanding metasprites) and that work is a large share of the frame. Nobody knows yet; it has to be measured.
- **Mesen has emulator-only versions of both fixes:** "remove sprite limit" and overclocking. They make a good reference: stock, emulator hack, and connector-legal cart in one comparison.
- **Prior art:** warmCabin's Mega Man 2 "flicker ender" on [TASVideos](https://tasvideos.org/Forum/Posts/User/warmCabin) re-runs the game's drawing routine with unlimited OAM.

### Register map

Gaps, in summary:

- no ID or status register
- no operation select for the ALU
- a 1-byte result register for 16-bit values
- an entity interface that saves no CPU
- a DMA aimed at memory the cart can't reach
- no IRQ
- no compositor window

See [Recommended shape](#recommended-shape-for-v02).

## Test targets

### Mega Man 2

- **Board:** MMC1, 256 KB PRG, 8 KB CHR-RAM (from the disassembly's header). MMC1 sets mirroring at runtime, so the header's mirroring bit doesn't matter. The new mapper must behave exactly like MMC1 for this game.
- **Metal Man stage (Moles plus rapid fire):** a good stress location. Keep it.
- **"RotateOAM"** isn't a real label. Find the game's actual rotation code in the disassembly. See the warning above about removing it too early.
- **Wily 1 / Mecha Dragon is mostly backwards in the spec.** The disassembly confirms the dragon's body is background tiles, moved by scrolling. Its wings and head/tail are sprites (10–13 tiles each), and so are the blocks Mega Man stands on and the fireballs ([notes/mm2-engine.md](notes/mm2-engine.md) §6). So the body never drops out; the wings, head/tail, blocks, fireballs and Mega Man can. Retarget: those are what get rescued. Bonus: the scrolling body makes this scene a good fine-scroll alignment test.

### Zelda II

- **Board:** MMC1 (SKROM), 128 KB PRG, 128 KB **CHR-ROM**, 8 KB battery RAM. Graphics are ROM and switched by banking, which is already instant. There's nothing to upload.
- **Palace combat:** Zelda II uses 8×16 sprites. Link plus two Iron Knuckles side by side plus projectiles goes over 8 per line, so flicker is the visible problem. How much lag there is hasn't been measured.
- **Link's sword and shield hitboxes through the ALU:** low value (see the ALU section). Skip unless profiling disagrees.
- **Transitions:** the complaint mostly doesn't hold. The disassembly shows no fade. The black screen is an area decode on the main thread, two nametable erases (about one frame each), and then roughly 32 frames of the game pacing itself while it draws columns two NMIs at a time ([notes/z2-engine.md](notes/z2-engine.md) §6). A cart can speed up the decode and the erases. Most of the wait is the game's own state machine, which only a game patch can change. Measure it in M0 before promising anything.
- **Animated torches and water:** that's CHR bank animation, which needs smaller banks than MMC1's 4 KB. The new mapper can offer 1 KB banks. No DMA needed.

## Software plan (§4)

- **Subclass Mesen's `MMC1` mapper, not `BaseMapper`.** Both games are MMC1, so the new mapper is an MMC1 superset.
- **Debug view:** Mesen2's register viewer already shows whatever a mapper returns from `GetMapperStateEntries()`. That's a free debug window. Build a custom one later only if it's needed; Lua scripts can show the rest.
- **Mapper number:** the ROMs need an NES 2.0 header with a mapper number no real board uses, documented as private.
- **Toolchain:** both disassemblies use ca65/ld65 ([lsmmega/mm2](https://github.com/lsmmega/mm2), [FiendsOfTheElements/z2disassembly](https://github.com/FiendsOfTheElements/z2disassembly)), so the project needs only cc65. Drop asm6.
- **Missing milestones:** a homebrew test ROM before touching either game, and a measurement harness before any performance claim.
- **Distribution:** ship BPS or IPS patches, never ROMs.

## Recommended shape for v0.2

| Block | What it does | How it stays connector-legal |
|---|---|---|
| Overflow rescue | Predicts which sprites the PPU drops on each line and draws those slices into background fetches. Optionally serves the OAM page itself so whole sprites can be moved off OAM. | Snoops OAM DMA on the CPU data bus, $2000/$2001/$2003/$2005/$2006 writes, $2002 reads, and the PPU fetch stream |
| Extended OAM page | 64 more sprites in standard OAM format, always composited | Plain cart RAM in $5xxx |
| Palette policy | Per-game map from sprite palette to background palette, attribute override on or off, and a no-draw window for HUDs | Overrides attribute fetches, like MMC5 |
| Copy engine | Copies PRG data into cart CHR-RAM or cart nametable RAM, with an optional swap at the next V-blank | Writes only cart-owned memory; V-blank inferred from bus idle |
| Fine CHR banking | 1 KB banks for animation | Ordinary mapper banking |
| Math | 16×16 multiply and 16÷8 divide; batch box query only if profiling earns it | Registers on the CPU bus |
| Status / IRQ | ID byte, V-blank-seen flag, rescue-overflow flag, scanline IRQ | /IRQ pin |

## What the spec gets right

- **The philosophy.** CPU and PPU keep their jobs and the cart accelerates. That's sound, and it matches what real enhancement chips did.
- **PPU fetch substitution** is real hardware practice (MMC5).
- **$5000–$5FFF** is the right register space (cart expansion, also used by MMC5).
- **Mega Man 2 is an excellent showcase:** heavy flicker, CHR-RAM, and a disassembly that's already available.
- **Side-by-side capture** is the right way to show the result.

## Decisions needed

| # | Decision | Recommendation |
|---|---|---|
| D1 | New name for the chip | Anything that isn't already a Nintendo chip. Docs say "the mapper" until it's picked. |
| D2 | Fidelity bar | Strict connector rule. It's what makes the project more than an emulator hack. |
| D3 | Default palette policy for composited sprites | Decide after seeing both in the test ROM. Leaning toward attribute override plus a per-stage palette map. |
| D4 | Order of work | Mega Man 2 first. Zelda II second. Lag work only where profiling shows a target. |

## Sources

- [NESdev wiki: Cartridge connector](https://www.nesdev.org/wiki/Cartridge_connector): signals available to a cartridge
- [Mesen2 `BaseMapper.h`](https://github.com/SourMesen/Mesen2/blob/master/Core/NES/BaseMapper.h) and [`MMC5.h`](https://github.com/SourMesen/Mesen2/blob/master/Core/NES/Mappers/Nintendo/MMC5.h): mapper hooks, MMC5 fetch substitution, idle counter, multiplier
- [lsmmega/mm2](https://github.com/lsmmega/mm2): Mega Man 2 disassembly (ca65; targets `Megaman II (U) [!].nes`, SHA-1 `6B5B9235C3F630486ED8F07A133B044EAA2E22B2`)
- [FiendsOfTheElements/z2disassembly](https://github.com/FiendsOfTheElements/z2disassembly): Zelda II disassembly by Trax (ca65)
- [NESdev forum thread on background-drawn bosses](https://nesdev.nes.science/f2/t10807.xhtml): Mecha Dragon is background, blocks are sprites (informal)
- [warmCabin on TASVideos](https://tasvideos.org/Forum/Posts/User/warmCabin): Mega Man 2 "flicker ender" and its 64-sprite limit
