"""Stand-in for the mm2 Makefile's `bmp2nes` tool: indexed 4bpp BMP -> NES 2bpp CHR.
Tiles are emitted row-major (left to right, then down); pixel value = palette index & 3.
Usage: bmp2nes.py in.bmp out.chr [in.bmp out.chr ...]
"""
import struct, sys

def convert(src, dst):
    d = open(src, 'rb').read()
    off, = struct.unpack_from('<I', d, 10)
    w, h, _, bpp, comp = struct.unpack_from('<iiHHI', d, 18)
    assert comp == 0 and bpp in (1, 2, 4, 8), (src, bpp, comp)
    flip = h > 0
    h = abs(h)
    stride = ((w * bpp + 31) // 32) * 4
    def px(x, y):
        row = (h - 1 - y) if flip else y
        o = off + row * stride + (x * bpp) // 8
        sh = 8 - bpp - (x * bpp) % 8
        return ((d[o] >> sh) & ((1 << bpp) - 1)) & 3
    out = bytearray()
    for ty in range(h // 8):
        for tx in range(w // 8):
            lo, hi = bytearray(8), bytearray(8)
            for y in range(8):
                for x in range(8):
                    v = px(tx * 8 + x, ty * 8 + y)
                    lo[y] |= (v & 1) << (7 - x)
                    hi[y] |= (v >> 1) << (7 - x)
            out += lo + hi
    open(dst, 'wb').write(out)

if __name__ == '__main__':
    a = sys.argv[1:]
    for i in range(0, len(a), 2):
        convert(a[i], a[i + 1])
