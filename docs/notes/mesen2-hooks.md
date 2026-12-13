# Mesen2 hooks vs. the cartridge connector

*Checked 2026-11-01 against our clone in `mesen2/` (commit `b9fa69d`, 2026-06-04).*

## Bottom line

Mesen2 already lets a mapper see everything the design needs, so **no core patch is required**. Every signal the spec relies on is reachable through mapper APIs or memory-handler APIs that existing mappers already use (MMC5, and the Rainbow homebrew mapper). Rainbow matters most: it's a real FPGA cartridge (Broke Studio) that snoops OAM writes and re-runs the PPU's sprite evaluation in its mapper code. That's direct precedent for overflow rescue being something a real cart can do.

## Signal-by-signal

| What the design needs | Real-cart source | Mesen2 mechanism | Precedent |
|---|---|---|---|
| Mapper registers at $5000–$52FF | CPU bus, /ROMSEL high, A14 & A12 | `AddRegisterRange(start, end, MemoryOperation::Any)` + `ReadRegister` / `WriteRegister` | MMC5 ($5000–$5206) |
| CPU writes to $2000/$2001/$2003/$2004/$2005/$2006 | CPU bus (A0–A14, D0–D7, R/W) | `NesMemoryManager::RegisterWriteHandler(handler, start, end)` with a handler that records the write **and forwards it** to `_console->GetPpu()->WriteRam()` | MMC5 (`Mmc5MemoryHandler`), Rainbow |
| CPU reads of $2002 (resets the write toggle) | CPU bus | `RegisterReadHandler(handler, 0x2002, ...)`, forwarding `ReadRam` **and** `PeekRam` to the PPU | Rainbow uses the read hook for $4011 |
| OAM DMA bytes | Each DMA byte is a $2004 write on the CPU bus | `NesCpu` sends every DMA byte through `_memoryManager->Write(0x2004, value, DmaWrite)`, so the $2004 write handler sees all 256 | Rainbow (`_oamPosY`, `_oamAddr`) |
| $4014 write (DMA start) | CPU bus | Write handler on $4014, forwarding to the PPU (which owns $4014 in Mesen) | — |
| Game's OAM buffer writes ($0200 page), for whole-sprite mode | CPU bus (internal RAM writes are visible on the cart's data lines) | Write handler on the buffer page, forwarding to internal RAM (`GetInternalRam()`); remember the $0000–$1FFF mirrors | — (new; check performance) |
| NMI vector fetch ($FFFA/$FFFB) = V-blank started | CPU bus | `AddRegisterRange(0xFFFA, 0xFFFB, MemoryOperation::Read)` | MMC5 |
| Every PPU fetch (nametable, attribute, BG pattern, sprite pattern) | PPU bus | `EnableCustomVramRead()` → `MapperReadVram(addr, type)`; classify by address and fetch order | MMC5, Rainbow |
| Override the attribute (palette) of one 8-pixel slice | PPU data bus | Return `palette * 0x55` from the attribute fetch; `NesPpu.cpp:687` shifts and masks it | MMC5 ExRAM mode 1 |
| Scanline count, in-frame, V-blank by bus idle | PPU bus activity | Repeated-nametable-read detection plus an idle countdown in `ProcessCpuClock()` (`EnableCpuClockHook()`) | MMC5, Rainbow (`DetectScanlineStart`, `_ppuIdleCounter`) |
| /IRQ | /IRQ pin | Standard mapper IRQ helpers | MMC3, MMC5 |
| Cart-owned CHR-RAM and nametable RAM | Cart memory | `SetPpuMemoryMapping`, `GetNametable` / `SetNametables`, mapper RAM | Four-screen boards, MMC5 ExRAM |
| Serve an OAM page to $4014 DMA | CPU reads of $5200–$52FF | DMA reads go through `NesMemoryManager::Read`, so the mapper's register range answers them | — |

## Gotchas found

1. **Write and read hooks replace, they don't chain.** Each CPU address has exactly one handler. Our handler must forward every write (and read, for $2002) to the PPU, or the PPU stops working. MMC5 and Rainbow both forward.
2. **Mirrors.** PPU registers repeat every 8 bytes through $3FFF. MMC5 hooks only $2000–$2007 (its code comment says so). A real cart decodes A0–A2 and would see mirror writes too, so we hook $2000–$3FFF and decode `addr & 7`.
3. **When to register.** MMC5 registers in `Reset()`, Rainbow in `OnAfterResetPowerOn()`. Use `OnAfterResetPowerOn()` and confirm the hooks survive a soft reset and a save-state load.
4. **HD pack recording swaps the PPU object.** `NesConsole` re-registers the PPU when HD pack recording starts or stops, which overwrites our hooks (MMC5 has the same problem). We don't use HD packs; note it and move on.
5. **Debugger viewers bypass the compositor.** The tile, nametable and sprite viewers, and Mesen's "remove sprite limit" extra sprites, read through `DebugReadVram` → `InternalReadVram`, not `MapperReadVram`. The game screen shows composited pixels; the viewers don't. Our own debug view goes through `GetMapperStateEntries()` and Lua.
6. **`$2007` read vs. rendering fetch.** `MapperReadVram` receives `MemoryOperationType::Read` for CPU `$2007` reads and `PpuRenderingRead` for rendering. A real cart can tell the same thing by seeing the `$2007` access on the CPU bus, so using the flag is allowed (see the spec's "derivable" clause).
7. **Save states.** All snooped state (write toggle, fine X, OAM shadow, scanline counters, line buffer) must be serialized, or loading a state mid-frame will glitch for a frame.

## Where the new mapper goes

- Class `Mmc6x : public MMC1` in `Core/NES/Mappers/Homebrew/`. MMC1's members are protected and `UpdateState()` is virtual (`MMC1_105` and `MMC1_155` already subclass it).
- Register it in `MapperFactory.cpp` under the private mapper number from the spec.
- Mesen's factory uses mapper numbers up to 682 and UNIF boards from 32768, so a number in the 3840–4095 range is clear.

## Reusable code in the clone

- `Mappers/Homebrew/Rainbow.cpp`: `DetectScanlineStart`, `_ntFetchCounter` / BG-vs-sprite fetch classification, and the per-line sprite evaluation that builds `_oamMappings`.
- `Mappers/Nintendo/MMC5.h`: attribute override, idle counter, NMI-vector snoop, PPU register write handler.
- Both are GPL-3.0 like the rest of Mesen2, so reusing them inside our fork is fine.
