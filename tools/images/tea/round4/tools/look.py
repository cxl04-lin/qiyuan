# usage: py -3 look.py <srcdir> <out.jpg> <cell> <cols> <id|@listfile> ...
# builds a labelled contact sheet for the given ids (files <srcdir>/<id>.jpg)
import os, sys
from PIL import Image, ImageDraw, ImageFont
src, out, cell, cols = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4])
ids = []
for a in sys.argv[5:]:
    if a.startswith('@'):
        ids += [l.strip() for l in open(a[1:], encoding='utf-8') if l.strip()]
    else:
        ids.append(a)
label = 28
rows = (len(ids) + cols - 1) // cols
sheet = Image.new('RGB', (cols * (cell + 6) + 6, rows * (cell + label + 6) + 6), (28, 34, 48))
d = ImageDraw.Draw(sheet)
try:
    font = ImageFont.truetype('C:/Windows/Fonts/arialbd.ttf', max(14, min(20, cell // 14)))
except Exception:
    font = ImageFont.load_default()
for i, f in enumerate(ids):
    p = os.path.join(src, f + '.jpg')
    x = 6 + (i % cols) * (cell + 6); y = 6 + (i // cols) * (cell + label + 6)
    if os.path.exists(p):
        im = Image.open(p).convert('RGB')
        k = cell / float(min(im.size))
        im = im.resize((max(1, int(round(im.width * k))), max(1, int(round(im.height * k)))), Image.LANCZOS)
        sheet.paste(im.crop((0, 0, cell, cell)), (x, y))
    else:
        d.rectangle((x, y, x + cell, y + cell), fill=(90, 30, 30))
    d.text((x + 4, y + cell + 3), f, fill=(255, 255, 255), font=font)
sheet.save(out, quality=85)
print(out, sheet.size, len(ids))
