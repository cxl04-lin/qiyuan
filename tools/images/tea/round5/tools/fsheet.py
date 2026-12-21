# usage: py -3 fsheet.py <out_prefix> [circle]  -> 4x4 sheets of final/ (tea_* first in teas.json order, then need_*, season_*), optional circle mask preview
import os, sys, json
from PIL import Image, ImageDraw, ImageFont
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
pre = sys.argv[1]; circ = len(sys.argv) > 2 and sys.argv[2] == 'circle'
order = ['need_all'] + ['tea_' + t['id'] for t in json.load(open(os.path.join(R, 'teas.json'), encoding='utf-8'))['teas']] + \
        ['need_' + n['id'] for n in json.load(open(os.path.join(R, 'teas.json'), encoding='utf-8'))['needs']] + \
        ['season_chun', 'season_xia', 'season_qiu', 'season_dong']
cell, label, cols, rows = 292, 28, 4, 4
try:
    font = ImageFont.truetype('C:/Windows/Fonts/arialbd.ttf', 15)
except Exception:
    font = ImageFont.load_default()
mask = None
if circ:
    S = cell * 2
    mask = Image.new('L', (S, S), 0)
    ImageDraw.Draw(mask).ellipse((6, 6, S - 6, S - 6), fill=255)
    mask = mask.resize((cell, cell), Image.LANCZOS)
chunks = [order[i:i + cols * rows] for i in range(0, len(order), cols * rows)]
for n, chunk in enumerate(chunks, 1):
    sheet = Image.new('RGB', (cols * (cell + 6) + 6, rows * (cell + label + 6) + 6), (28, 34, 48))
    d = ImageDraw.Draw(sheet)
    for i, k in enumerate(chunk):
        p = os.path.join(R, 'final', k + '.jpg')
        x = 6 + (i % cols) * (cell + 6); y = 6 + (i // cols) * (cell + label + 6)
        if not os.path.exists(p):
            d.text((x + 10, y + 10), 'MISSING ' + k, fill=(255, 80, 80), font=font); continue
        im = Image.open(p).convert('RGB').resize((cell, cell), Image.LANCZOS)
        if circ:
            bg = Image.new('RGB', (cell, cell), (225, 225, 225))
            bg.paste(im, (0, 0), mask)
            im = bg
        sheet.paste(im, (x, y))
        name = k.replace('tea_', '').replace('need_', 'N:').replace('season_', 'S:')
        d.text((x + 4, y + cell + 3), name[:24], fill=(255, 255, 255), font=font)
    o = os.path.join(R, '_view', '%s_%d.jpg' % (pre, n))
    sheet.save(o, quality=88)
    print(o, sheet.size, len(chunk))
