"""Makes the M2 report screenshots from the oracle captures in build/oracle (run run-oracle.py first).

Each image is two 2x-scaled frames side by side with a white gutter. Output: docs/m2/*.png
"""
import pathlib
import struct
import zlib

ROOT = pathlib.Path(__file__).resolve().parent.parent.parent.parent
OUT = ROOT / "build/oracle"
DOCS = ROOT / "docs/m2"
W, H = 256, 240
FRAME = W * H * 3
SCALE = 2
GUTTER = 8

PAIRS = {
    "s0-24-sprites.png": (("stock", 0, 1), ("comp", 0, 0)),
    "s6-104-sprites.png": (("stock", 6, 1), ("comp", 6, 0)),
    "s4-palette-policy.png": (("oracle", 4, 1), ("comp", 4, 0)),
}


def frame(run, screen, mode):
    return (OUT / f"{run}_s{screen}_m{mode}.rgb").read_bytes()[:FRAME]


def scaled_rows(rgb):
    rows = []
    for y in range(H):
        line = rgb[y * W * 3:(y + 1) * W * 3]
        line = b"".join(line[i:i + 3] * SCALE for i in range(0, len(line), 3))
        rows += [line] * SCALE
    return rows


def write_png(path, rows, width):
    raw = b"".join(b"\x00" + r for r in rows)

    def chunk(tag, body):
        return struct.pack(">I", len(body)) + tag + body + struct.pack(">I", zlib.crc32(tag + body) & 0xFFFFFFFF)

    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, len(rows), 8, 2, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
    path.write_bytes(png)


def main():
    DOCS.mkdir(parents=True, exist_ok=True)
    gutter = b"\xff\xff\xff" * GUTTER
    for name, (left, right) in PAIRS.items():
        a, b = scaled_rows(frame(*left)), scaled_rows(frame(*right))
        write_png(DOCS / name, [x + gutter + y for x, y in zip(a, b)], W * SCALE * 2 + GUTTER)
        print("wrote", DOCS / name)


if __name__ == "__main__":
    main()
