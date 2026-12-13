# MMC3x — Cartridge Sprite Compositor (NES 2.0 Mapper 3840)

A hypothetical NES cartridge coprocessor built as a custom mapper (`Mmc3x`) in a fork of Mesen2, obeying the 72-pin cartridge connector rule.

## Quick Start (`play/`)

- **[play/Play Weather Demo.cmd](play/Play%20Weather%20Demo.cmd)** — launches `play/weatherdemo.nes` in Mesen2 (64 `EXT_OAM` weather particles across 4 modes: Snow, Rain, Embers, Meteors; `Left`/`Right` to switch, `Start`/`A` to toggle `Mmc3x`, `Select` to toggle `PALREMAP`).
- **[play/Play Test ROM.cmd](play/Play%20Test%20ROM.cmd)** — launches `play/mmc3xtest.nes` in Mesen2 (11 test screens covering line rescue, fine X, 8×16, sprite-0 window, palette policy, `EXT_OAM`, line cap, whole-sprite mode, scanline IRQ, 1 KB CHR banking, cart NT RAM + copy engine, and math unit).

## Docs

- [docs/spec-v0.2.md](docs/spec-v0.2.md) — full hardware/register specification
- [docs/04-m2-report.md](docs/04-m2-report.md) — M2 verification report & screenshots
- [docs/01-sanity-check.md](docs/01-sanity-check.md) — connector-rule analysis
- [docs/02-roadmap.md](docs/02-roadmap.md) — project milestones

## Building & Testing

- `dev\tools\build-mesen.bat` — builds the `dev\mesen2` fork and runs `dev\tools\check-connector.py`
- `dev\tools\build-weatherdemo.bat` — builds `build/weatherdemo.nes` and copies it to `play/`
- `dev\tools\build-testrom.bat` — builds `build/mmc3xtest.nes` and copies it to `play/`
- `python dev/tools/oracle/run-oracle.py` — runs the full oracle, save-state, and behavior suite
