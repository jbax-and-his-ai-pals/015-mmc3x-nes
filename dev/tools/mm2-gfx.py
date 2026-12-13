"""Run bmp2nes over every `a.bmp a.chr` pair named in the mm2 Makefile (cwd = retrofit/mm2)."""
import re, sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from bmp2nes import convert
pairs = re.findall(r'(\S+\.bmp)\s+(\S+\.chr)', open(sys.argv[1]).read())
for b, c in pairs:
    convert(b, c)
print('converted', len(pairs), 'bitmaps')
