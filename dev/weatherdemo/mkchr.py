"""Generate 8 KB CHR-ROM for the Mmc3x Particle & Weather Engine demo."""
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "testrom"))
import mkchr  # reuse 8x8 bitmap font & tile helpers


def make_chr() -> bytearray:
    # Start with testrom's 8 KB CHR (which already has ASCII font at $20-$5F)
    tmp_path = ROOT / "weatherdemo/build/base_chr.bin"
    tmp_path.parent.mkdir(parents=True, exist_ok=True)
    old_argv = sys.argv
    sys.argv = ["mkchr.py", str(tmp_path)]
    try:
        mkchr.main()
    finally:
        sys.argv = old_argv
    chr_data = bytearray(tmp_path.read_bytes())

    def put_tile(index: int, rows: list[str]) -> None:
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

    # Tile $01: solid block (color 1)
    put_tile(0x01, ["11111111"] * 8)

    # Tile $02: grass top (colors 2/3 on 1)
    put_tile(0x02, [
        "32332323",
        "22232232",
        "12121212",
        "11111111",
        "11211121",
        "11111111",
        "11111111",
        "11111111",
    ])

    # Tile $03: mountain / rock slope
    put_tile(0x03, [
        "00000003",
        "00000032",
        "00000322",
        "00003221",
        "00032211",
        "00322111",
        "03221111",
        "32211111",
    ])

    # Tile $04: mountain fill
    put_tile(0x04, [
        "22112211",
        "21112112",
        "11121122",
        "11221111",
        "22111121",
        "21111221",
        "11122211",
        "11221111",
    ])

    # Tile $05: pine tree top
    put_tile(0x05, [
        "00033000",
        "00322300",
        "00222200",
        "03222230",
        "02211220",
        "32211223",
        "22111122",
        "00011000",
    ])

    # Tile $06: water frame A
    put_tile(0x06, [
        "11111111",
        "12321111",
        "11111232",
        "11111111",
        "23211111",
        "11112321",
        "11111111",
        "11232111",
    ])

    # Tile $07: starry sky
    put_tile(0x07, [
        "00000000",
        "00300000",
        "00000000",
        "00000000",
        "00000020",
        "00000000",
        "00000000",
        "00000000",
    ])

    # Tile $08: snow-capped / castle brick
    put_tile(0x08, [
        "33333333",
        "22212221",
        "22212221",
        "11111111",
        "21222122",
        "21222122",
        "11111111",
        "22212221",
    ])

    # ---- Particle sprites ($80-$8F, in $1000 table or $0000/$1000) ----
    # Note: testrom mkchr puts 8KB total; $1000-$1FFF is tiles $00-$FF at $1000.
    # Let's place weather particles at $1000 + $80*16 .. $85*16 (1KB bank 4/5/6/7)
    def put_spr(index: int, rows: list[str]) -> None:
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

    # $80: small snowflake (cross)
    put_spr(0x80, [
        "00000000",
        "00030000",
        "00333000",
        "00030000",
        "00000000",
        "00000000",
        "00000000",
        "00000000",
    ])

    # $81: large snowflake
    put_spr(0x81, [
        "00030000",
        "03020300",
        "00333000",
        "32333230",
        "00333000",
        "03020300",
        "00030000",
        "00000000",
    ])

    # $82: diagonal raindrop streak
    put_spr(0x82, [
        "00000030",
        "00000320",
        "00003200",
        "00032000",
        "00320000",
        "03200000",
        "00000000",
        "00000000",
    ])

    # $83: ember / spark
    put_spr(0x83, [
        "00000000",
        "00030000",
        "00332000",
        "00020000",
        "00000000",
        "00000000",
        "00000000",
        "00000000",
    ])

    # $84: meteor / shooting star
    put_spr(0x84, [
        "00000020",
        "00000220",
        "00002300",
        "00023300",
        "00333000",
        "00330000",
        "00000000",
        "00000000",
    ])

    # $85: hero traveler / lantern orb (hardware sprite)
    put_spr(0x85, [
        "00333300",
        "03222230",
        "32133123",
        "32111123",
        "03222230",
        "00311300",
        "00300300",
        "00000000",
    ])

    # Put water frame B in 1 KB bank 2 ($0800 + $06*16) so bank 1 ($0400, A-Z) stays intact
    chr_data[0x0800:0x0C00] = chr_data[0x0000:0x0400]
    off_b = 0x0800 + 0x06 * 16
    water_b = [
        "11111111",
        "11111232",
        "12321111",
        "11111111",
        "11112321",
        "23211111",
        "11111111",
        "11112321",
    ]
    for y in range(8):
        lo = 0
        hi = 0
        for x in range(8):
            c = int(water_b[y][x])
            bit = 7 - x
            lo |= (c & 1) << bit
            hi |= ((c >> 1) & 1) << bit
        chr_data[off_b + y] = lo
        chr_data[off_b + y + 8] = hi

    return chr_data


def main() -> None:
    out = ROOT / "weatherdemo/build/chr.bin"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_bytes(make_chr())


if __name__ == "__main__":
    main()
