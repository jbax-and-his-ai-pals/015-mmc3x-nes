# Setup notes (M0, mechanical half)

*Written 2026-11-01. Status: toolchain and Mesen2 done; **byte-match checks not run, `roms/` is empty.***

## Done

### 1. Repo
- `git init` in the project root (nothing committed). Folders from the roadmap created (`docs mesen2 testrom retrofit tools roms out`), `.gitkeep` in the empty ones.
- `.gitignore` excludes `roms/`, `*.nes`, `mesen2/`, `retrofit/*/.git/`, objects, generated `*.chr`/`*.map`, and z2's ripped `bin/chr*.bin`.
- `retrofit/mm2` and `retrofit/z2` are plain clones with their own `.git`. Decide later whether to flatten them into the outer repo (the `.gitignore` currently ignores their `.git` dirs only so they stay clones).

### 2. cc65
- Source: `https://sourceforge.net/projects/cc65/files/cc65-snapshot-win32.zip/download` (the link on cc65.github.io; no 64-bit snapshot is offered; GitHub's only release is V2.19 from 2020). File dated 2026-10-30, SHA-1 `481123e370cc98d5006073388e5452dafc615f40`.
- Unzipped to `C:\tools\cc65`. `ca65 --version` -> `ca65 V2.19 - Git 52727a5` (ld65 same). Not added to the global PATH; the scripts add `C:\tools\cc65\bin` themselves.

### 3. Mesen2
- Cloned `https://github.com/SourMesen/Mesen2` at `b9fa69ddc6d0a331fb103fdb5eef6904305703c2` (2026-06-04). It is a plain clone; no branch yet.
- Build script: `tools\build-mesen.bat`. Run it from anywhere. Result: `mesen2\bin\win-x64\Release\Mesen.exe` **launches** (process started, window title "Mesen", killed after 8 s).
- Changes needed (all minimal, none to project files):
  1. **Command-line toolset override**: `/p:PlatformToolset=v145 /p:WindowsTargetPlatformVersion=10.0.26100.0` on MSBuild. Projects say v143.
  2. **One source edit**, `Utilities/UTF8Util.h`: `(int)ios_base::_Openprot` -> `0x40 /*_SH_DENYNO ...*/` (4 lines). The MSVC 14.51 STL no longer has `_Openprot`; 0x40 is the value it had (`_SH_DENYNO`). This is in `git diff` of `mesen2/` and will have to travel with our fork.
  3. **Build split**: the VS Build Tools' MSBuild has no .NET SDK resolver, so `Mesen.sln` fails on `UI.csproj`. The script builds `InteropDLL.vcxproj` and `Windows.vcxproj` (which pull in Core, Utilities, Lua, SevenZip as dependencies) with MSBuild, then `dotnet build UI\UI.csproj -c Release -p:Platform=x64` with .NET SDK 8.0.426. The PGOHelper project is built as a side effect of the first full-solution attempt; it isn't needed.
  4. First run prints "Could Not Find ...Dependencies.zip" from UI's pre-build step; harmless, the zip is created.
- Full build takes a few minutes the first time; incremental about 25 s.

### 4. Disassemblies
| Repo | Clone dir | HEAD |
|---|---|---|
| lsmmega/mm2 | `retrofit/mm2` | `d771f1d` (2026-10-31) |
| FiendsOfTheElements/z2disassembly | `retrofit/z2` | `c4c3a4c` (2023-01-18) |

Build scripts (no `make` on this machine; Python 3.14 and Git Bash are used):
- `tools\build-mm2.bat` -> `out\mm2.nes`, `out\mm2.map`. Uses `tools\mm2-gfx.py` + `tools\bmp2nes.py`.
- `tools\build-z2.bat` -> `out\Zelda2Reassembled.nes`. Finds the first `roms\*elda*.nes`, runs the repo's `rip-chr.sh` then `build.sh` under Git Bash.

**Findings on mm2 (matter for the next steps):**
- The Makefile calls an external tool `bmp2nes` that isn't in the repo and isn't findable on GitHub. I wrote a stand-in (`tools/bmp2nes.py`): 4-bpp indexed BMP -> 2-bpp CHR, tiles row-major, pixel value = palette index & 3. **Its tile order and index mapping are guesses until the ROM comparison.** All 174 bitmaps in the Makefile are 4-bpp, 4-colour, widths 8-128 px.
- **mm2 HEAD does not assemble**: 3 errors (`_set_enemies_object_limited`, `_update_goblin_palettes`, `enemies_goblin_palette_index_table` undefined, from the last two commits touching `home/object_on_screen.asm`, which look like work in progress). `0bc6936` (2026-10-31) and `9e804fd` (2026-10-22, "fix illegal") assemble with 0 errors. The clone is left at HEAD; the ROM comparison must try `0bc6936` / `9e804fd` and pick the one that matches SHA-1 `6B5B...2E22B2`. Expect to pin `retrofit/mm2` to that commit.

**z2:** `bin/header.bin` is `4E45531A 08 0E 12 00 0000 4E693033 3330` = 8x16 KB PRG, 14x8 KB CHR, flags6 `$12` (mapper 1 + battery), and the bytes 10-15 hold ASCII `Ni0330`. That looks like a dirty header from a particular dump, so a byte match may only hold for PRG/CHR with the header bytes compared separately. Which Zelda II revision it targets is **not yet confirmed** (the README doesn't say). It's decided by the comparison below.

## Not done: waiting on ROMs
`roms/` is empty (only `.gitkeep`). Step 5 (build both, SHA-1 compare, identify the Zelda II revision) was not run. Needed, as `roms/`:
- Mega Man 2 (USA), SHA-1 `6B5B9235C3F630486ED8F07A133B044EAA2E22B2` (file name ideally `Megaman II (U) [!].nes`)
- Zelda II (USA); give the revision if known (PRG0 / PRG1)

After they're placed, the next session should: run `tools\build-mm2.bat` (at `0bc6936`, then `9e804fd` if needed) and `tools\build-z2.bat`, `sha1sum out/*.nes roms/*.nes`, compare headerless too, and append results here. If the mm2 bytes differ only in CHR, fix `bmp2nes.py`.

## Update: stock emulator snapshot
`mesen2/bin/win-x64/Release/` copied to `emu-stock/` (gitignored) on 2026-11-01 before the M2 session rebuilds `mesen2/` on branch `mmc6x`. MesenCore.dll SHA-1 at snapshot: see `sha1sum emu-stock/MesenCore.dll`. Baseline work runs from `emu-stock/Mesen.exe`.

## Update: byte-match results (2026-11-01)

ROMs supplied as `roms/mm2.nes`, `roms/z2.nes` (names kept; `build-z2.bat` looks for `roms\z2.nes` first).

### Mega Man 2: MATCH
- `tools\build-mm2.bat` at mm2 commit `0bc6936` (and also `9e804fd`) produces `out/mm2.nes` with SHA-1 **`6b5b9235c3f630486ed8f07a133b044eaa2e22b2`**, the required USA SHA. `bmp2nes.py` stand-in guess was right; no CHR differences.
- The user's `roms/mm2.nes` (full-file SHA-1 `2290d8d839a303219e9327ea1451c5eea430f53d`) differs from the reference build in **one header byte**: flags6 is `$10` in the ROM, `$11` in the reference build (mirroring bit). PRG is byte-identical (`cmp`: 1 differing byte, offset 6). Not a content problem; MMC1 sets mirroring itself.
- `retrofit/mm2` is left checked out at `0bc6936` (detached). **HEAD (`d771f1d`) does not assemble**; stay on `0bc6936`/`9e804fd`.

### Zelda II: MATCH on all PRG and CHR after 2 source fixes
- The build gives header(16) + 128 KB PRG + 14 x 8 KB CHR. The user's file is 16 + 128 KB PRG + **16** x 8 KB CHR; the extra two CHR banks are all `$FF` padding and the disassembly doesn't emit them. Header differs (disassembly has dirty header bytes `Ni0330`; ROM has a clean header).
- **PRG (131072 bytes) and CHR banks 0-13 are byte-identical** after restoring the following. PRG+CHR SHA-1 of both: `ac45c4b2c0d1579a796c132b51737896d9a45057`. The full-file SHA-1 of our build is `c3e3c7f626579f23e1415062f53ffed57386c753` (header/padding differ from the dump).
- Edits made in `retrofit/z2/src` (checked against the first build: 853 differing bytes, all explained):
  1. `prg0..prg6.asm`: the commented-out reset stub block (`$BF70-$BFFF`) is now emitted as raw `.byt` lines (120+ bytes per bank; original asm kept as comments). Matches the note in `docs/notes/z2-engine.md`.
  2. `prg0.asm:287,289,6085` and `prg5.asm:4751,4760`: `JSR ConfigureMMC1`/`JSR SwapCHR` -> `JSR $BF9D` / `JSR $BFB1` (the retail ROM calls the per-bank stub copy, not the bank-7 routine at `$FF9D`).
  3. `prg7.asm:401` (`$C180`): `BPL :-` -> `BPL :--`. ca65's `:-` resolved to the label right before `DEX`; the original branches back to the one before `LDA $0501,x` (`10 F5`). This was a real disassembly bug, not a stub issue.
- Revision: the disassembly targets the dump whose PRG+CHR hash is the one above, with PRG 128 KB and CHR 14 banks used (16 in the dump). I have no hash database to name the PRG0/PRG1 revision; look up SHA-1 `ac45c4b2c0d1579a796c132b51737896d9a45057` (PRG+CHR, no header) if the label matters. The user's ROM is the one the disassembly matches.

### Recon address check
- MM2 `$CFF0` = `48 08 8A 48 98 48 A5 1D F0 03` and `$C08E` = `A5 1D F0 FC` both present in the real ROM.
- Z2 `$C07B` = `08 2C 00 01 10 DF ...` (PHP; BIT $0100; BPL) as described in `z2-engine.md`.

## Update: harness
See `tools/harness/README.md` and `docs/03-baseline.md`. Mesen's Lua logs don't reach stdout under `--testRunner`; the harness writes files instead, which needs `--debug.scriptWindow.allowIoOsAccess=true` (a command-line config switch; nothing is saved). `emu.stop(code)` ends a headless run (`emu.exit` doesn't exist).
