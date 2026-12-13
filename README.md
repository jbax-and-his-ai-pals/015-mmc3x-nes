# MMC6 coprocessor (working name)

A hypothetical NES cartridge coprocessor, built as a custom mapper in a fork of Mesen2. It fixes sprite flicker in Mega Man 2 and Zelda II, using only what a real cartridge could see on the 72-pin connector.

- [00-original-spec.md](docs/00-original-spec.md): the original spec, unchanged
- [01-sanity-check.md](docs/01-sanity-check.md): what holds up, what doesn't, and what to change
- [02-roadmap.md](docs/02-roadmap.md): milestones M0–M5
- [spec-v0.2.md](docs/spec-v0.2.md): the revised spec (draft, waiting on sign-off)
- [notes/mesen2-hooks.md](docs/notes/mesen2-hooks.md): how the mapper sees cartridge-connector signals inside Mesen2

Status: M0 setup done except the ROM byte-match. Spec v0.2 drafted.
