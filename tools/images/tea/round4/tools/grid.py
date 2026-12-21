# usage: py -3 grid.py <srcdir> <out.jpg> <id...>   -> 2x2 sheet, each original fitted in a 580px cell with a 10x10 grid + labels
import os, sys
from PIL import Image, ImageDraw, ImageFont
src, out = sys.argv[1], sys.argv[2]
ids = sys.argv[3:]
cell, label, cols, rows = 580, 28, 2, 2
chunks = [ids[i:i + cols * rows] for i in range(0, len(ids), cols * rows)]
try:
    font = ImageFont.truetype('C:/Windows/Fonts/arialbd.ttf', 15)
except Exception:
    font = ImageFont.load_default()
for n, chunk in enumerate(chunks, 1):
    sheet = Image.new('RGB', (cols * (cell + 6) + 6, rows * (cell + label + 6) + 6), (28, 34, 48))
    d = ImageDraw.Draw(sheet)
    for i, f in enumerate(chunk):
        p = os.path.join(src, f + '.jpg')
        x = 6 + (i % cols) * (cell + 6); y = 6 + (i // cols) * (cell + label + 6)
        if not os.path.exists(p):
            d.text((x + 10, y + 10), 'MISSING ' + f, fill=(255, 80, 80), font=font); continue
        im = Image.open(p).convert('RGB')
        k = cell / float(max(im.size))
        im = im.resize((max(1, int(round(im.width * k))), max(1, int(round(im.height * k)))), Image.LANCZOS)
        ox, oy = x + (cell - im.width) // 2, y + (cell - im.height) // 2
        sheet.paste(im, (ox, oy))
        ov = Image.new('RGBA', im.size, (0, 0, 0, 0)); od = ImageDraw.Draw(ov)
        W, H = im.size
        for g in range(1, 10):
            od.line((W * g / 10, 0, W * g / 10, H), fill=(255, 255, 255, 150), width=1)
            od.line((0, H * g / 10, W, H * g / 10), fill=(255, 255, 255, 150), width=1)
            od.text((W * g / 10 + 2, 2), str(g), fill=(255, 255, 0, 255), font=font)
            od.text((2, H * g / 10 + 1), str(g), fill=(255, 255, 0, 255), font=font)
        # central 70% box guide
        od.rectangle((W * 0.15, H * 0.15, W * 0.85, H * 0.85), outline=(0, 255, 255, 170), width=2)
        sheet.paste(ov, (ox, oy), ov)
        d.text((x + 4, y + cell + 3), '%s  %dx%d' % (f, Image.open(p).width, Image.open(p).height), fill=(255, 255, 255), font=font)
    o = out if len(chunks) == 1 else out.replace('.jpg', '_%d.jpg' % n)
    sheet.save(o, quality=88)
    print(o, sheet.size, len(chunk))
