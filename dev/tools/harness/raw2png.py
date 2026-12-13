"""Convert shot.lua .raw dumps (256x240 BGRA) to PNG.  Usage: python -I raw2png.py dir"""
import sys, glob, zlib, struct
def png(w, h, rgb):
    raw = b''.join(b'\x00' + rgb[y*w*3:(y+1)*w*3] for y in range(h))
    def ch(t, d): return struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d) & 0xffffffff)
    return b'\x89PNG\r\n\x1a\n' + ch(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0)) + ch(b'IDAT', zlib.compress(raw)) + ch(b'IEND', b'')
for p in glob.glob(sys.argv[1] + '/*.raw'):
    d = open(p, 'rb').read(); w, h = 256, len(d) // 4 // 256
    rgb = bytearray()
    for i in range(0, len(d), 4): rgb += bytes((d[i+2], d[i+1], d[i]))
    open(p[:-4] + '.png', 'wb').write(png(w, h, bytes(rgb)))
