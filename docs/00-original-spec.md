# Original spec (v0.1)

This is the spec as first written, kept unchanged for reference. The review is in [01-sanity-check.md](01-sanity-check.md) and the plan is in [02-roadmap.md](02-roadmap.md).

```text
Technical Design Specification: MMC6 PPU-Coherent Coprocessor & Retrofit Testbed
1. Executive Summary & Design Philosophy
This project defines MMC6, a hypothetical NES cartridge coprocessor architecture implemented in software (targeting cycle-accurate emulators such as Mesen).

The goal is to eliminate the two core bottlenecks of the NES hardware platform—the 8-sprites-per-scanline / 64 OAM limit and the V-Blank VRAM upload choke ($2007)—without creating a "Console of Theseus."

The native Ricoh 2A03 CPU remains the primary execution core for game logic, progression, and audio synthesis.

The native Ricoh 2C02 PPU retains full authority over scanline generation, palette color selection, and composite video timing.

The coprocessor operates strictly as an active bus-snooping accelerator (PPU pattern interceptor, shadow VRAM DMA engine, and fixed-point math accelerator) memory-mapped to the cartridge expansion space ($5000–$5FFF).

2. Hardware Architecture & Register Interface
The coprocessor monitors both the CPU bus (A0–A14, D0–D7, M2, R/W) and the PPU bus (A0–A13, D0–D7, /RD, /WR).

Memory-Mapped Register Space ($5000–$501F)
Address	Mode	Name	Functional Description
$5000	W	DMA_SRC_LO	Source buffer address in PRG-ROM / PRG-RAM (Low Byte).
$5001	W	DMA_SRC_HI	Source buffer address (High Byte).
$5002	W	DMA_DST_LO	Destination VRAM address in PPU space (Low Byte).
$5003	W	DMA_DST_HI	Destination VRAM address (High Byte).
$5004	W	DMA_LEN	Number of 16-byte CHR tiles to blast during V-Blank ($01–$80).
$5005	W	DMA_TRIGGER	Bit 7: Enable auto-DMA on next detected PPU V-Blank edge.
$5008	W	ALU_A_LO / HI	Operand A (16-bit signed / fixed-point coordinate).
$500A	W	ALU_B_LO / HI	Operand B (16-bit signed / fixed-point coordinate).
$500C	R	ALU_DIST	Computed Euclidean/Manhattan distance or bounding box overlap status.
$5010	W	EXT_OAM_INDEX	Extended Entity Index (0–31).
$5011	W	EXT_OAM_X	Entity Screen X position (0–255).
$5012	W	EXT_OAM_Y	Entity Screen Y position (0–239).
$5013	W	EXT_OAM_TILE	CHR Tile ID to project.
$5014	W	EXT_OAM_ATTR	Palette index (0–3), H-flip, V-flip, Background Priority.
Working Principles
Autonomous PPU-Snooping Extended Sprite Blitter:

When an entity is registered via $5010–$5014, it is stored in the coprocessor's internal 32-entry entity cache.

During active rendering scanlines (PPU cycles 0–256), the coprocessor snoops the PPU address bus to track current dot and line counts.

When the PPU fetches background nametable/pattern tiles, the coprocessor identifies if an extended entity overlaps the line. It intercepts the PPU CHR data bus read, injecting composited dynamic pixel slices into the pattern stream.

Result: Entities appear on screen seamlessly as background tiles with per-pixel priority, bypassing the PPU's 32-byte Secondary OAM and 8-sprite evaluation entirely. Zero sprite flicker, zero dropped draw calls.

Shadow VRAM DMA:

Instead of manual 6502 LDA / STA $2007 transfer loops (which cap transfers at ~160–200 bytes per frame), the 6502 writes transfer parameters to $5000–$5004.

The coprocessor detects the start of V-Blank (monitoring PPU bus idle states or /VBL).

The coprocessor drives high-speed burst writes directly across the cartridge PPU pins into VRAM/CHR-RAM, transferring up to 2 KB of tile and palette data in a fraction of the blanking window.

Collision & Vector ALU:

Offloads bounding-box, radial distance, and raycasts from the 2A03.

Reduces multi-entity hitbox detection from 60+ CPU cycles per pair to a single 2-cycle read (LDA $500C).

3. Targeted Testbed: Benchmarks & "Before vs. After" Capture Scenarios
To prove the architectural concept, two commercial games will be patched to demonstrate clear, measurable improvements suitable for side-by-side video capture:

[ STOCK ROM (Before) ]                         [ MMC6 RETROFIT (After) ]
- 6502 Software OAM Shuffling                  - MMC6 Extended Entity Registers ($5010)
- Visible Sprite Dropout & Strobe              - Dynamic Background-Slice Composition
- CPU Frame Overrun (Lag / Slowdown)           - Hardware ALU Hitbox Resolution ($500C)
  Result: 30-40 FPS, Heavy Flicker               Result: Locked 60 FPS, Zero Flicker
Target 1: Mega Man 2 (Capcom, MMC1)
High-Stress Test Location 1 (Sprite Ceiling): Metal Man Stage or Crash Man Stage.

Specific Setup: Sections featuring conveyor belts with multiple active Mole spawners (drill enemies emerging from ceilings and floors) combined with player projectile rapid-fire (Metal Blade or Buster bursts).

Stock Behavior ("Before"): Severe sprite flicker, invisible projectiles, and dropping of enemy entities as the scanline sprite limit is breached; intense slowdown due to bounding-box math.

Retrofit Target ("After"):

Patch the weapon and projectile dispatchers to route all bullets directly to $5010–$5014 (EXT_OAM).

Retain player and main boss in standard hardware OAM.

NOP out the engine's internal OAM shuffling subroutine (RotateOAM).

Capture Shot: Mega Man standing horizontally inline with 6+ active Moles and rapid-firing multi-directional blades with completely solid, non-flickering rendering at 60 FPS.

High-Stress Test Location 2 (Boss Entity Overrun): Dragon Boss (Wily Stage 1).

Specific Setup: The large three-screen platforming autoscroller leading directly into the Mecha Dragon encounter.

Stock Behavior ("Before"): The Mecha Dragon is constructed from large multiplexed sprite groupings. When it breathes fireballs across the horizontal axis while Mega Man jumps, sprite dropouts occur across the boss's midsection.

Retrofit Target ("After"): Boss fireballs and platform debris are pushed to the coprocessor's extended layer, preserving dragon anatomy and frame rate.

Target 2: Zelda II: The Adventure of Link (Nintendo, MMC1)
High-Stress Test Location 1 (Combat Saturation & Lag): Palace Encounters (Parapa / Midoro / Ocean Palace).

Specific Setup: Corridors containing high-tier Iron Knuckles, floating heads (Bubble / Doomknocker), and projectile-throwing enemies (Maju / Stalfos) all occupying the same horizontal corridor.

Stock Behavior ("Before"): Extreme engine slowdown. The 6502 struggles to process multi-point sword/shield hitboxes while drawing tall 16x32 enemy sprites, causing immediate frame-rate cuts and sprite strobing.

Retrofit Target ("After"):

Patch Link's high/low sword collision box and enemy shield hitboxes to evaluate via $5008–$500C (ALU Bounding Check).

Divert projectile entities (axes, thrown maces, magic bursts) into EXT_OAM.

Capture Shot: Link engaging two Iron Knuckles simultaneously while a Doomknocker bounces overhead and axes fly across the screen; full combat cadence with zero dropped frames.

High-Stress Test Location 2 (VRAM Bandwidth Streaming): Overworld-to-Side-View Transitions.

Specific Setup: Entering towns or palaces where tile patterns and nametables are reloaded.

Stock Behavior ("Before"): Screen blanks/fades to black for multiple frames while the 6502 slowly pushes data into VRAM via unrolled loops.

Retrofit Target ("After"): Shadow DMA blasts town/palace CHR data in a single V-Blank interval, enabling instantaneous screen transitions or dynamic animated background elements (e.g., animated palace torches and cascading water) without CPU overhead.

4. Software Implementation Roadmap (For IDE / Agent)
When instantiating this codebase, development is split into three modular milestones:

Milestone 1: Emulator Mapper Core (C++ / Mesen)

Implement a custom mapper class inheriting from BaseMapper in Mesen.

Implement address decoders for $5000–$501F.

Hook the PPU cycle evaluator to intercept CHR pattern reads during scanline rasterization and mix in active entities from the EXT_OAM table.

Provide a debug window hook in Mesen showing the state of the 32 extended entity slots.

Milestone 2: 6502 Macro Library (mmc6.inc)

Provide clean ca65/asm6 macros:

MMC6_SET_EXT_SPRITE(index, x, y, tile, attr)

MMC6_CHECK_HITBOX(x1, y1, w1, h1, x2, y2, w2, h2)

MMC6_TRIGGER_DMA(src, dst, tile_count)

Milestone 3: Disassembly Patching

Build patch manifests against public disassembly bases (mm2.asm and zelda2.asm).

Isolate the OAM update routines:

Replace software sprite table rotation loops with static assignment.

Route secondary projectile entities to MMC6_SET_EXT_SPRITE.

Compile test ROMs (mm2_mmc6.nes, z2_mmc6.nes) and capture side-by-side comparative frame-rate and OAM-saturation metrics.
```
