"""Oracle check for the Mmc3x test ROM (milestone M2).

Runs Mesen headless three times with tools/oracle/oracle.lua, then compares frames:
  comp   - compositor on (CTRL bit 0 set), sprite limit on
  oracle - CTRL bit 0 cleared, "remove sprite limit" on, "auto re-enable" (adaptive) off
  stock  - CTRL bit 0 cleared, sprite limit on

Expected image per screen:
  0, 1, 2, 5 : oracle
  3          : oracle on lines inside the window (40-199), stock outside it
  4          : not compared (distinct palettes, the D3 visual); listed for reference
  6          : extended OAM can't be drawn by the PPU, so the expected frame is built from three
               oracle captures: A = OAM sprites, B = extended entries loaded into real OAM,
               C = no sprites. Expected = A where A differs from C (an OAM sprite shows), else B.

Usage: python tools/oracle/run-oracle.py [--no-run]
Writes build/oracle/report.md plus diff PNGs for mismatching frames.
"""
import os
import pathlib
import re
import shutil
import struct
import subprocess
import sys
import zlib

ROOT = pathlib.Path(__file__).resolve().parent.parent.parent.parent
BUILD = ROOT / "dev/mesen2/bin/win-x64/Release"
# Mesen extracts its core DLL into its home folder and loads it from there. Without a settings.json
# next to the exe, the home folder is the user's Documents\Mesen2, which other Mesen copies share
# (a running stock Mesen locks the DLL there and ours silently loads the stock core). So the oracle
# runs from a private portable copy of the build with its own settings.json.
PORTABLE = ROOT / "build/mesen-test"
MESEN = PORTABLE / "Mesen.exe"
ROM = ROOT / "build/mmc3xtest.nes"
LUA = ROOT / "dev/tools/oracle/oracle.lua"
OUT = ROOT / "build/oracle"
W, H = 256, 240
FRAME = W * H * 3

RUNS = {
    "comp": ["--nes.removeSpriteLimit=false", "--nes.adaptiveSpriteLimit=false"],
    "oracle": ["--nes.removeSpriteLimit=true", "--nes.adaptiveSpriteLimit=false"],
    "stock": ["--nes.removeSpriteLimit=false", "--nes.adaptiveSpriteLimit=false"],
}
COMMON = ["--debug.scriptWindow.allowIoOsAccess=true", "--timeout=120"]
NAMES = {
    0: "24 sprites on a line",
    1: "fine X sweep",
    2: "8x16 sprites",
    3: "sprite-0 split + window",
    4: "palette policy (visual)",
    5: "palette policy (oracle copy)",
    6: "extended OAM, 104 sprites",
    7: "line cap (N_LINE = 32)",
    8: "whole-sprite mode",
}
WINDOW = (40, 199)


def sync_portable():
    PORTABLE.mkdir(parents=True, exist_ok=True)
    for src in BUILD.iterdir():
        if src.suffix.lower() not in (".dll", ".exe", ".json") or src.name == "settings.json":
            continue
        dst = PORTABLE / src.name
        st = src.stat()
        if not dst.exists() or dst.stat().st_size != st.st_size or int(dst.stat().st_mtime) != int(st.st_mtime):
            shutil.copy2(src, dst)
    cfg = PORTABLE / "settings.json"
    if not cfg.exists():
        cfg.write_text("{}")


def run_mesen():
    OUT.mkdir(parents=True, exist_ok=True)
    sync_portable()
    for run, switches in RUNS.items():
        env = dict(os.environ, MMC3X_RUN=run, MMC3X_OUT=str(OUT))
        cmd = [str(MESEN), "--testrunner", str(ROM), str(LUA)] + switches + COMMON
        r = subprocess.run(cmd, env=env, timeout=300)
        print(f"{run}: exit {r.returncode}")
        if r.returncode != 0:
            sys.exit(f"Mesen run '{run}' failed (exit {r.returncode})")
    # Save-state round trip and behavior checks: these need the address of the ROM's idle loop
    dbg = (ROOT / "build/mmc3xtest.dbg").read_text()
    wait = int(re.search(r'name="wait_nmi".*?val=0x([0-9A-F]+)', dbg).group(1), 16) + 2  # the loop's CMP
    for script in ("savestate.lua", "behavior.lua"):
        env = dict(os.environ, MMC3X_OUT=str(OUT), MMC3X_WAIT=str(wait))
        cmd = [str(MESEN), "--testrunner", str(ROM), str(ROOT / "dev/tools/oracle" / script)] + COMMON
        r = subprocess.run(cmd, env=env, timeout=300)
        print(f"{script}: exit {r.returncode}")


def load(run, screen, mode):
    data = (OUT / f"{run}_s{screen}_m{mode}.rgb").read_bytes()
    return [data[i:i + FRAME] for i in range(0, len(data), FRAME)]


def write_png(path, rgb):
    raw = b"".join(b"\x00" + rgb[y * W * 3:(y + 1) * W * 3] for y in range(H))

    def chunk(tag, body):
        c = struct.pack(">I", len(body)) + tag + body
        return c + struct.pack(">I", zlib.crc32(tag + body) & 0xFFFFFFFF)

    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", W, H, 8, 2, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
    path.write_bytes(png)


def diff_image(got, exp):
    """Expected frame, with mismatching pixels in magenta."""
    out = bytearray(exp)
    for i in range(0, FRAME, 3):
        if got[i:i + 3] != exp[i:i + 3]:
            out[i:i + 3] = b"\xff\x00\xff"
    return bytes(out)


def compare(screen, got_frames, exp_frames):
    """Returns (frames compared, list of (frame, mismatching lines, mismatching pixels))."""
    bad = []
    for f, (got, exp) in enumerate(zip(got_frames, exp_frames)):
        if got == exp:
            continue
        lines = [y for y in range(H) if got[y * W * 3:(y + 1) * W * 3] != exp[y * W * 3:(y + 1) * W * 3]]
        pixels = sum(1 for i in range(0, FRAME, 3) if got[i:i + 3] != exp[i:i + 3])
        bad.append((f, lines, pixels))
        if len(bad) <= 2:
            write_png(OUT / f"diff_s{screen}_f{f}.png", diff_image(got, exp))
            write_png(OUT / f"got_s{screen}_f{f}.png", got)
    return min(len(got_frames), len(exp_frames)), bad


def expected_split(oracle, stock):
    frames = []
    for o, s in zip(oracle, stock):
        rows = []
        for y in range(H):
            src = o if WINDOW[0] <= y <= WINDOW[1] else s
            rows.append(src[y * W * 3:(y + 1) * W * 3])
        frames.append(b"".join(rows))
    return frames


def expected_ext(a_frames, b_frames, c_frames):
    frames = []
    for a, b, c in zip(a_frames, b_frames, c_frames):
        out = bytearray(b)
        for i in range(0, FRAME, 3):
            if a[i:i + 3] != c[i:i + 3]:
                out[i:i + 3] = a[i:i + 3]
        frames.append(bytes(out))
    return frames


def line_ranges(lines):
    if not lines:
        return "-"
    out, start, prev = [], lines[0], lines[0]
    for y in lines[1:] + [None]:
        if y is not None and y == prev + 1:
            prev = y
            continue
        out.append(f"{start}" if start == prev else f"{start}-{prev}")
        if y is not None:
            start = prev = y
    return ", ".join(out)


def main():
    if "--sync-only" in sys.argv:
        sync_portable()
        return
    if "--no-run" not in sys.argv:
        run_mesen()

    report = ["# Oracle check results", ""]
    for run in RUNS:
        idf = OUT / f"{run}_id.txt"
        if idf.exists():
            report.append(f"- {run}: mapper ID at $5000 = ${idf.read_text().strip()}")
    report += ["", "Non-vacuity: \"stock px\" is how many pixels of the first frame differ between the expected image and",
               "the stock run (sprite limit on, compositor off). Zero would mean the screen tests nothing.", "",
               "| Screen | Expected from | Frames | Stock px | Result |", "|---|---|---|---|---|"]
    failures = 0
    for screen, name in NAMES.items():
        comp = load("comp", screen, 0)
        if screen == 4:
            report.append(f"| {screen} {name} | not compared (distinct palettes) | {len(comp)} | - | visual |")
            continue
        if screen == 7:
            report.append(f"| {screen} {name} | not compared (cap drops entries by design) | {len(comp)} | - | see behavior E |")
            continue
        if screen == 3:
            exp, src = expected_split(load("oracle", 3, 1), load("stock", 3, 1)), "oracle in window, stock outside"
        elif screen == 6:
            exp, src = expected_ext(load("oracle", 6, 1), load("oracle", 6, 3), load("oracle", 6, 5)), "oracle A/B/C merge"
        else:
            exp, src = load("oracle", screen, 1), "oracle"
        n, bad = compare(screen, comp, exp)
        stock = load("stock", screen, 1)[0]
        stock_px = sum(1 for i in range(0, FRAME, 3) if stock[i:i + 3] != exp[0][i:i + 3])
        if stock_px == 0:
            failures += 1
            result = "**vacuous: expected image equals stock**"
        elif bad:
            failures += 1
            f, lines, px = bad[0]
            result = f"**{len(bad)} frames differ** (first: frame {f}, {px} px, lines {line_ranges(lines)})"
        else:
            result = "match"
        report.append(f"| {screen} {name} | {src} | {n} | {stock_px} | {result} |")

    # Variants of screen 0 that exercise OAMADDR zeroing and the sprite left-8 mask
    stock0 = load("stock", 0, 1)[0]
    for mode, name in ((8, "OAMADDR = 4 after DMA, no $2003 write before it"), (16, "sprites hidden in left 8 px ($2001 = $1A)")):
        comp = load("comp", 0, mode)
        exp = load("oracle", 0, mode | 1)
        n, bad = compare(f"0m{mode}", comp, exp)
        stock_px = sum(1 for i in range(0, FRAME, 3) if stock0[i:i + 3] != exp[0][i:i + 3])
        if bad:
            failures += 1
            f, lines, px = bad[0]
            result = f"**{len(bad)} frames differ** (first: frame {f}, {px} px, lines {line_ranges(lines)})"
        else:
            result = "match"
        report.append(f"| 0 mode {mode}: {name} | oracle | {n} | {stock_px} | {result} |")

    for title, fname in (("Save-state round trip", "savestate.txt"), ("Behavior checks", "behavior.txt")):
        f = OUT / fname
        text = f.read_text().strip().splitlines() if f.exists() else ["FAIL", "(no output)"]
        if text[0] != "PASS":
            failures += 1
        report += ["", f"{title}: **{text[0]}**", ""] + [f"- {line}" for line in text[1:]]

    report.append("")
    report.append("Debug counters (comp run, first captured frame of each screen):")
    report.append("")
    csv = (OUT / "comp_counters.csv").read_text().splitlines()
    report.append("| screen | STATUS | rows | max drop | cap lines |")
    report.append("|---|---|---|---|---|")
    for row in csv[1:]:
        s, m, f, st, rows, md, cap = row.split(",")
        if f == "0":
            report.append(f"| {s} | ${int(st):02X} | {rows} | {md} | {cap} |")

    text = "\n".join(report) + "\n"
    (OUT / "report.md").write_text(text)
    print(text)
    sys.exit(1 if failures else 0)


if __name__ == "__main__":
    main()
