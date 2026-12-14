"""Connector-rule check for the Mmc3x mapper (spec v0.2, section 1).

The mapper may call into the PPU object only to forward ReadRam/WriteRam/PeekRam from its
CPU-bus snoop handlers. It must not touch PPU internals (dot counter, v/t/x/w, OAM, palette,
sprite evaluation) or CPU internals.

Usage: python tools/check-connector.py   (exit code 1 on any violation)
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
FILES = sorted((ROOT / "mesen2/Core/NES/Mappers/Homebrew").glob("Mmc3x*"))

# Every GetPpu() call must be immediately followed by one of the three forwarding calls.
ALLOWED_PPU = re.compile(r"GetPpu\(\)->(ReadRam|WriteRam|PeekRam)\(")
# Every GetCpu() call must be immediately followed by SetIrqSource/ClearIrqSource(IRQSource::External) (/IRQ pin).
ALLOWED_CPU = re.compile(r"GetCpu\(\)->(SetIrqSource|ClearIrqSource)\(IRQSource::External\)")
# Anything that reaches PPU or CPU state some other way.
FORBIDDEN = re.compile(
    r"\b(GetApu|GetCurrentScanline|GetCurrentCycle|GetFrameCount|GetPpuState|"
    r"GetMasterClock|NesPpu\b|_spriteRam|_secondarySpriteRam|_videoRamAddr|_tmpVideoRamAddr|"
    r"_xScroll|_paletteRam|GetState\(\))"
)


def main() -> int:
    if not FILES:
        print("check-connector: no Mmc3x files found", file=sys.stderr)
        return 1
    errors = []
    for path in FILES:
        for no, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            code = line.split("//", 1)[0]
            if code.lstrip().startswith("#include"):
                continue
            for m in re.finditer(r"GetPpu\(", code):
                if not ALLOWED_PPU.match(code, m.start()):
                    errors.append(f"{path.name}:{no}: GetPpu() used for something other than ReadRam/WriteRam/PeekRam: {line.strip()}")
            for m in re.finditer(r"GetCpu\(", code):
                if not ALLOWED_CPU.match(code, m.start()):
                    errors.append(f"{path.name}:{no}: GetCpu() used for something other than External IRQ: {line.strip()}")
            m = FORBIDDEN.search(code)
            if m:
                errors.append(f"{path.name}:{no}: forbidden '{m.group(1)}': {line.strip()}")
    for e in errors:
        print("check-connector: " + e, file=sys.stderr)
    if errors:
        return 1
    print(f"check-connector: OK ({', '.join(p.name for p in FILES)})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
