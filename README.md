# MMC6 coprocessor (working name)

A hypothetical NES cartridge coprocessor, built as a custom mapper (`Mmc6x`, NES 2.0 mapper 3840) in a fork of Mesen2. It fixes sprite flicker in *Mega Man 2* and *Zelda II*, using only what a real cartridge could see on the 72-pin connector.

## Documentation

- [00-original-spec.md](docs/00-original-spec.md): the original spec, unchanged
- [01-sanity-check.md](docs/01-sanity-check.md): what holds up, what doesn't, and what to change
- [02-roadmap.md](docs/02-roadmap.md): milestones M0–M5
- [03-baseline.md](docs/03-baseline.md) / [03-setup-notes.md](docs/03-setup-notes.md): baseline measurements and setup notes
- [04-m2-report.md](docs/04-m2-report.md): M2 mapper and test ROM report
- [spec-v0.2.md](docs/spec-v0.2.md): the revised spec (draft)
- [notes/mesen2-hooks.md](docs/notes/mesen2-hooks.md): how the mapper sees cartridge-connector signals inside Mesen2

## Verification

Run the automated oracle and behavior suite:

```bash
python tools/oracle/run-oracle.py
```

Check the 72-pin connector rule (also run by `tools/build-mesen.bat`):

```bash
python tools/check-connector.py
```

## Layout

| Folder | Contents |
| --- | --- |
| `docs/` | Specs, roadmap, engine notes, and milestone reports |
| `mesen2/` | Mesen2 fork with `Mmc6x` mapper |
| `testrom/` | Test ROM source and harnesses |
| `tools/` | Build scripts, oracle suite, and connector checks |
| `roms/` | Base ROMs (gitignored) |
| `out/` | Build and test artifacts |

Status: M2 mapper and test ROM complete (oracle, save-state round-trip, and connector-rule checks passing).
