"""Generate 8 KB CHR-ROM and maze/critter spawn data for the MMC3x 128-Critter Maze Demo."""
import pathlib
import random
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "testrom"))
import mkchr  # reuse 8x8 bitmap font & tile helpers


def make_chr() -> bytearray:
    tmp_path = ROOT / "critterdemo/build/base_chr.bin"
    tmp_path.parent.mkdir(parents=True, exist_ok=True)
    old_argv = sys.argv
    sys.argv = ["mkchr.py", str(tmp_path)]
    try:
        mkchr.main()
    finally:
        sys.argv = old_argv
    chr_data = bytearray(tmp_path.read_bytes())

    def put_bg_tile(index: int, rows: list[str]) -> None:
        off = index * 16
        for y in range(8):
            lo = 0
            hi = 0
            row = rows[y]
            for x in range(8):
                c = int(row[x]) if row[x] in "0123" else 0
                bit = 7 - x
                lo |= (c & 1) << bit
                hi |= ((c >> 1) & 1) << bit
            chr_data[off + y] = lo
            chr_data[off + y + 8] = hi

    def put_spr_tile(index: int, rows: list[str]) -> None:
        off = 0x1000 + index * 16
        for y in range(8):
            lo = 0
            hi = 0
            row = rows[y]
            for x in range(8):
                c = int(row[x]) if row[x] in "0123" else 0
                bit = 7 - x
                lo |= (c & 1) << bit
                hi |= ((c >> 1) & 1) << bit
            chr_data[off + y] = lo
            chr_data[off + y + 8] = hi

    # BG Tile $00: clean dark floor
    put_bg_tile(0x00, ["00000000"] * 8)

    # BG Tile $01: dungeon stone brick wall (beveled, Zelda-like)
    put_bg_tile(0x01, [
        "33333333",
        "32221221",
        "32221221",
        "31111111",
        "32122221",
        "32122221",
        "31111111",
        "11111111",
    ])

    # BG Tile $02: subtle floor pebble/dot
    put_bg_tile(0x02, [
        "00000000",
        "00000000",
        "00000100",
        "00000000",
        "00000000",
        "01000000",
        "00000000",
        "00000000",
    ])

    # BG Tile $03: HUD divider line
    put_bg_tile(0x03, [
        "00000000",
        "00000000",
        "00000000",
        "33333333",
        "11111111",
        "00000000",
        "00000000",
        "00000000",
    ])

    # Critter 0 (Slime / Blob): tiles $10 (frame A), $11 (frame B)
    put_spr_tile(0x10, [
        "00000000",
        "00111100",
        "01222210",
        "12322321",
        "12222221",
        "11222211",
        "01111110",
        "00000000",
    ])
    put_spr_tile(0x11, [
        "00000000",
        "00000000",
        "00111100",
        "01222210",
        "12322321",
        "12222221",
        "11111111",
        "00000000",
    ])

    # Critter 1 (Beetle / Bug): tiles $12 (frame A), $13 (frame B)
    put_spr_tile(0x12, [
        "01000010",
        "00111100",
        "01233210",
        "11222211",
        "01211210",
        "10211201",
        "00111100",
        "01000010",
    ])
    put_spr_tile(0x13, [
        "10000001",
        "00111100",
        "01233210",
        "01222210",
        "10211201",
        "01211210",
        "00111100",
        "10000001",
    ])

    # Critter 2 (Wisp / Bat): tiles $14 (frame A), $15 (frame B)
    put_spr_tile(0x14, [
        "10000001",
        "11011011",
        "12133121",
        "01222210",
        "00122100",
        "00011000",
        "00000000",
        "00000000",
    ])
    put_spr_tile(0x15, [
        "00000000",
        "00011000",
        "01133110",
        "12222221",
        "10122101",
        "00011000",
        "00000000",
        "00000000",
    ])

    # Critter 3 (Skull / Creeper): tiles $16 (frame A), $17 (frame B)
    put_spr_tile(0x16, [
        "00111100",
        "01222210",
        "12311321",
        "12222221",
        "01211210",
        "00122100",
        "01011010",
        "00000000",
    ])
    put_spr_tile(0x17, [
        "00111100",
        "01222210",
        "12311321",
        "12222221",
        "01211210",
        "00122100",
        "00100100",
        "00000000",
    ])

    return chr_data


def make_maze() -> tuple[list[list[int]], list[tuple[int, int]]]:
    """Build a 32x30 tile grid: rows 0..1 HUD, rows 2..29 interconnected Zelda-style maze."""
    rng = random.Random(3840)
    W, H = 32, 30
    grid = [[1 for _ in range(W)] for _ in range(H)]

    # Rows 0..1 are HUD (mark solid so critters never enter HUD)
    # Carve outer maze boundary at row 2..29, col 0..31
    # Use a braided maze on odd coordinates inside (1..30, 3..28) so corridors are crisp 8x8 paths
    for y in range(3, 29, 2):
        for x in range(1, 31, 2):
            grid[y][x] = 0

    # Randomized DFS to connect all odd cells
    visited = set()
    stack = [(1, 3)]
    visited.add((1, 3))
    while stack:
        cx, cy = stack[-1]
        neighbors = []
        for dx, dy in ((2, 0), (-2, 0), (0, 2), (0, -2)):
            nx, ny = cx + dx, cy + dy
            if 1 <= nx <= 30 and 3 <= ny <= 28 and (nx, ny) not in visited:
                neighbors.append((nx, ny, cx + dx // 2, cy + dy // 2))
        if neighbors:
            nx, ny, wx, wy = rng.choice(neighbors)
            grid[wy][wx] = 0
            visited.add((nx, ny))
            stack.append((nx, ny))
        else:
            stack.pop()

    # Braid ~45% of walls between odd cells to create lots of loops, junctions, and open chambers
    for y in range(3, 29):
        for x in range(1, 31):
            if grid[y][x] == 1:
                horiz = (x % 2 == 0 and y % 2 == 1 and grid[y][x - 1] == 0 and grid[y][x + 1] == 0)
                vert = (x % 2 == 1 and y % 2 == 0 and grid[y - 1][x] == 0 and grid[y + 1][x] == 0)
                if (horiz or vert) and rng.random() < 0.45:
                    grid[y][x] = 0

    # Open 3 small 3x3 dungeon rooms for visual variety
    for rx, ry in ((7, 9), (23, 9), (15, 19)):
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                grid[ry + dy][rx + dx] = 0

    # Collect all passable tiles (rows 3..28, cols 1..30)
    passable = [(x, y) for y in range(3, 29) for x in range(1, 31) if grid[y][x] == 0]
    rng.shuffle(passable)
    assert len(passable) >= 128, f"Need at least 128 passable tiles, got {len(passable)}"
    return grid, passable[:128]


def write_maze_inc(grid: list[list[int]], spawns: list[tuple[int, int]], out_path: pathlib.Path) -> None:
    rng = random.Random(128)
    lines: list[str] = []
    lines.append("; Auto-generated by mkchr.py - 32x30 maze collision + nametable + 128 critter spawns")
    lines.append("")
    lines.append("maze_solid:")
    for y, row in enumerate(grid):
        vals = ", ".join(str(v) for v in row)
        lines.append(f"        .byte {vals} ; row {y:2d}")
    lines.append("")

    # Nametable rows 2..29 (rows 0..1 are HUD)
    lines.append("maze_nt_rows:")
    for y in range(2, 30):
        nt_vals = []
        for x in range(32):
            if grid[y][x] == 1:
                nt_vals.append("$01")
            else:
                # Subtle pebble every few floor tiles
                nt_vals.append("$02" if ((x * 7 + y * 13) % 5 == 0) else "$00")
        lines.append(f"        .byte {', '.join(nt_vals)} ; row {y:2d}")
    lines.append("")

    # Row pointer tables for maze_solid (30 entries)
    lines.append("row_lo:")
    for y in range(30):
        lines.append(f"        .byte <(maze_solid + {y * 32})")
    lines.append("row_hi:")
    for y in range(30):
        lines.append(f"        .byte >(maze_solid + {y * 32})")
    lines.append("")

    # Initial critter spawns (128 critters)
    lines.append("init_tx:")
    for i in range(0, 128, 16):
        lines.append("        .byte " + ", ".join(str(spawns[j][0]) for j in range(i, i + 16)))
    lines.append("init_ty:")
    for i in range(0, 128, 16):
        lines.append("        .byte " + ", ".join(str(spawns[j][1]) for j in range(i, i + 16)))
    lines.append("init_dir:")
    dirs = [rng.randint(0, 3) for _ in range(128)]
    for i in range(0, 128, 16):
        lines.append("        .byte " + ", ".join(str(dirs[j]) for j in range(i, i + 16)))
    lines.append("init_wait:")
    waits = [rng.randint(1, 24) for _ in range(128)]
    for i in range(0, 128, 16):
        lines.append("        .byte " + ", ".join(str(waits[j]) for j in range(i, i + 16)))
    lines.append("init_spd:")
    # Speed masks: 0=every frame (1px/f), 1=every 2nd frame, 3=every 4th frame
    spds = [rng.choice((0, 0, 1, 1, 3)) for _ in range(128)]
    for i in range(0, 128, 16):
        lines.append("        .byte " + ", ".join(str(spds[j]) for j in range(i, i + 16)))
    lines.append("")

    out_path.write_text("\n".join(lines), encoding="utf-8")


def main() -> None:
    out_dir = ROOT / "critterdemo/build"
    out_dir.mkdir(parents=True, exist_ok=True)
    chr_data = make_chr()
    (out_dir / "chr.bin").write_bytes(chr_data)
    grid, spawns = make_maze()
    write_maze_inc(grid, spawns, out_dir / "maze.inc")


if __name__ == "__main__":
    main()
