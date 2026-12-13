"""Planted-bug check: proves the oracle harness catches mapper bugs (milestone M2).

For each mutation: patch Mmc6x.h, rebuild Mesen, run tools/oracle/run-oracle.py, record which checks
failed, restore the source. At the end the clean mapper is rebuilt and the full check must pass.
A mutation that no check catches is a coverage gap.

Usage: python tools/oracle/mutations.py [name ...]     (~40 s per mutation)
Writes build/oracle/mutations.md.
"""
import pathlib
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent.parent.parent
SRC = ROOT / "dev/mesen2/Core/NES/Mappers/Homebrew/Mmc6x.h"
BUILD = ROOT / "dev/tools/build-mesen.bat"
ORACLE = ROOT / "dev/tools/oracle/run-oracle.py"
OUT = ROOT / "build/oracle"

MUTATIONS = {
    "fine X ignored": (
        "int x0 = FetchColumn() * 8 - _fineX;\n\t\tbool any", "int x0 = FetchColumn() * 8;\n\t\tbool any"),
    "H-flip inverted": ("int bit = hflip ? p : 7 - p;", "int bit = hflip ? 7 - p : p;"),
    "buffer built at line start, not n = 33": (
        "if(_n == 33) {\n\t\t\t\t\t//Sprite-fetch phase: the PPU zeroes OAMADDR, and fetches line + 1's sprite patterns now\n"
        "\t\t\t\t\t_oamAddr = 0;\n\t\t\t\t\tBuildLine(_line + 1);",
        "if(_n == 1) {\n\t\t\t\t\t_oamAddr = 0;\n\t\t\t\t\tBuildLine(_line);"),
    "8x16 V-flip over 8 rows": ("row = height - 1 - row;", "row = (row & 8) | (7 - (row & 7));"),
    "behind bit ignored": ("if(sprColor && (!(e & BufBehind) || color == 0)) {", "if(sprColor) {"),
    "OAMADDR not zeroed at n = 33": (
        "\t\t\t\t\t_oamAddr = 0;\n\t\t\t\t\tBuildLine(_line + 1);", "\t\t\t\t\tBuildLine(_line + 1);"),
    "sprite left-8 mask ignored": (
        "return x >= 0 && x < 256 && (x >= 8 || (_mask & 0x04));", "return x >= 0 && x < 256;"),
    "STATUS never cleared by reads": (
        "_status &= ~(StatusVblank | StatusLineCap | StatusOamUntrusted);", ""),
    "line buffer not saved": ("SVArray(_buf, 256); SV(_bufLine);", ""),
    "line and n not saved": ("SV(_line); SV(_n); ", ""),
    "fine X not saved": ("SV(_w); SV(_fineX); ", "SV(_w); "),
}


def build():
    r = subprocess.run(["cmd", "/c", str(BUILD)], capture_output=True, text=True)
    return r.returncode == 0


def run_oracle():
    r = subprocess.run([sys.executable, str(ORACLE)], capture_output=True, text=True)
    failed = [line for line in r.stdout.splitlines()
              if ("**" in line and "match" not in line.split("|")[-2:-1][0] if line.startswith("|") else False)
              or line.startswith("- FAIL") or ("**FAIL**" in line)]
    return r.returncode, failed


def main():
    names = sys.argv[1:] or list(MUTATIONS)
    original = SRC.read_text()
    lines = ["# Planted-bug check", "", "| Mutation | Caught | Failing checks |", "|---|---|---|"]
    gaps = 0
    try:
        for name in names:
            old, new = MUTATIONS[name]
            if original.count(old) != 1:
                lines.append(f"| {name} | ? | pattern not found once in Mmc6x.h |")
                gaps += 1
                continue
            SRC.write_text(original.replace(old, new, 1))
            try:
                if not build():
                    lines.append(f"| {name} | ? | build failed |")
                    gaps += 1
                    continue
                code, failed = run_oracle()
            finally:
                SRC.write_text(original)
            caught = code != 0
            gaps += 0 if caught else 1
            detail = "; ".join(f.strip("| -*").split("|")[0].strip() for f in failed) or "-"
            lines.append(f"| {name} | {'yes' if caught else '**NO**'} | {detail} |")
            print(lines[-1], flush=True)
    finally:
        SRC.write_text(original)
        ok = build()
        code, _ = run_oracle() if ok else (1, [])
        lines += ["", f"Clean mapper rebuilt afterwards: {'full check passes' if ok and code == 0 else '**FAILS**'}"]
        (OUT / "mutations.md").write_text("\n".join(lines) + "\n")
        print("\n".join(lines[-2:]))
    sys.exit(1 if gaps else 0)


if __name__ == "__main__":
    main()
