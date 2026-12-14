"""Generate 16 KB CHR-ROM for the Mmc3x Tier 1 + Tier 2 Feature Showcase."""
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "testrom"))
import mkchr  # reuse 8x8 bitmap font & tile helpers


def make_chr() -> bytearray:
    tmp_path = ROOT / "showcase/build/base_chr.bin"
    tmp_path.parent.mkdir(parents=True, exist_ok=True)
    old_argv = sys.argv
    sys.argv = ["mkchr.py", str(tmp_path)]
    try:
        mkchr.main()
    finally:
        sys.argv = old_argv

    base = bytearray(tmp_path.read_bytes())
    # Expand to 16 KB (2 x 8 KB) so 1 KB CHR banking can swap animated BG banks
    chr_data = bytearray(16384)
    chr_data[:8192] = base
    chr_data[8192:] = base

    def put_tile(bank_1k: int, index: int, rows: list[str]) -> None:
        off = bank_1k * 1024 + (index & 0x3F) * 16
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

    def put_tile0(index: int, rows: list[str]) -> None:
        # Write into both 8KB halves at tile index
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
            chr_data[8192 + off + y] = lo
            chr_data[8192 + off + y + 8] = hi

    # --- Background tiles ($01-$0F) ---
    put_tile0(0x01, ["11111111"] * 8)  # solid ground
    put_tile0(0x02, [
        "32332323",
        "22232232",
        "12121212",
        "11111111",
        "11211121",
        "11111111",
        "11111111",
        "11111111",
    ])  # grass
    put_tile0(0x03, [
        "00000003",
        "00000032",
        "00000322",
        "00003221",
        "00032211",
        "00322111",
        "03221111",
        "32211111",
    ])  # mountain slope
    put_tile0(0x04, [
        "22112211",
        "21112112",
        "11121122",
        "11221111",
        "22111121",
        "21111221",
        "11122211",
        "11221111",
    ])  # mountain fill
    put_tile0(0x05, [
        "00033000",
        "00322300",
        "00222200",
        "03222230",
        "02211220",
        "32211223",
        "22111122",
        "00011000",
    ])  # pine tree
    put_tile0(0x06, [
        "11111111",
        "12321111",
        "11111232",
        "11111111",
        "23211111",
        "11112321",
        "11111111",
        "11232111",
    ])  # water frame 0
    put_tile0(0x07, [
        "00000000",
        "00010000",
        "00000000",
        "00000020",
        "00000000",
        "01000000",
        "00000000",
        "00003000",
    ])  # starry sky
    put_tile0(0x08, [
        "22222222",
        "21112111",
        "21112111",
        "22222222",
        "11211121",
        "11211121",
        "22222222",
        "21112111",
    ])  # brick

    # Animated water frame 1 in 1KB bank 8 (at $06)
    put_tile(8, 0x06, [
        "11111111",
        "11111232",
        "12321111",
        "11111111",
        "11112321",
        "23211111",
        "11111111",
        "11232111",
    ])

    # --- Sprite tiles ($10-$1F) ---
    # 2x2 Knight ($10-$13): cohesive 16x16 armored knight
    put_tile0(0x10, [  # top-left: plume + left helmet
        "00000333",
        "00003322",
        "00022222",
        "00223333",
        "00223111",
        "00222222",
        "00012222",
        "00112232",
    ])
    put_tile0(0x11, [  # top-right: right helmet + visor + sword tip
        "30000000",
        "22000030",
        "22200030",
        "33220030",
        "11220030",
        "22200030",
        "22100333",
        "23210020",
    ])
    put_tile0(0x12, [  # bot-left: shield + left boot
        "02222222",
        "23332222",
        "23132222",
        "23332222",
        "02222111",
        "00112011",
        "00221022",
        "02220022",
    ])
    put_tile0(0x13, [  # bot-right: armor + sword hilt + right boot
        "22210000",
        "22200000",
        "22100000",
        "21100000",
        "11100000",
        "11000000",
        "22100000",
        "22200000",
    ])

    # 2x2 Dragon ($14-$17)
    put_tile0(0x14, [
        "00300300",
        "00322300",
        "02222220",
        "23322332",
        "23122132",
        "02222220",
        "00233200",
        "02222220",
    ])
    put_tile0(0x15, [
        "00003300",
        "00032300",
        "00322200",
        "03222100",
        "32221100",
        "22211000",
        "22110000",
        "21100000",
    ])
    put_tile0(0x16, [
        "02233220",
        "22333322",
        "22333322",
        "02222220",
        "00220220",
        "02200022",
        "23200023",
        "00000000",
    ])
    put_tile0(0x17, [
        "22000000",
        "22200000",
        "22220000",
        "02222000",
        "00222300",
        "00023000",
        "00000000",
        "00000000",
    ])

    # Particles & orbs ($18-$1C)
    put_tile0(0x18, [
        "00030000",
        "03020300",
        "00232000",
        "32333230",
        "00232000",
        "03020300",
        "00030000",
        "00000000",
    ])  # snowflake / star
    put_tile0(0x19, [
        "00000020",
        "00000230",
        "00002300",
        "00023000",
        "00230000",
        "02300000",
        "23000000",
        "00000000",
    ])  # rain streak
    put_tile0(0x1A, [
        "00000000",
        "00030000",
        "00323000",
        "00212000",
        "00030000",
        "00000000",
        "00000000",
        "00000000",
    ])  # ember
    put_tile0(0x1B, [
        "00222000",
        "02333200",
        "23333320",
        "23333320",
        "12222210",
        "01111100",
        "00000000",
        "00000000",
    ])  # cloud puff
    put_tile0(0x1C, [
        "00222200",
        "02333320",
        "23311332",
        "23111132",
        "23111132",
        "23311332",
        "02333320",
        "00222200",
    ])  # orb

    return chr_data


def main() -> None:
    out = ROOT / "showcase/build/chr.bin"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_bytes(make_chr())
    print(f"wrote {out} (16384 bytes)")


if __name__ == "__main__":
    main()
