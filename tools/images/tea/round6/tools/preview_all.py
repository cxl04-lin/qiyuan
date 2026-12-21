# 装进工程之前先看一眼:工程里现在的 52 张茶图,round6/final 里有的 key 用新图。py -3 -I tools/preview_all.py
import os, sys
from PIL import Image, ImageDraw, ImageFont
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MEDIA = r'D:\www\com\yian\entry\src\main\resources\base\media'
out = os.path.join(os.environ['TEMP'], 'ys_work', 'r6_all.jpg')
keys = sorted(f[:-4] for f in os.listdir(MEDIA) if f.startswith(('tea_', 'need_')) and f.endswith('.jpg'))
cell, cols = 190, 9
rows = (len(keys) + cols - 1) // cols
sheet = Image.new('RGB', (cols * cell, rows * (cell + 26)), (245, 245, 248))
d = ImageDraw.Draw(sheet)
font = ImageFont.truetype('C:/Windows/Fonts/msyh.ttc', 15)
for i, k in enumerate(keys):
    new = os.path.join(R, 'final', k + '.jpg')
    p = new if os.path.exists(new) else os.path.join(MEDIA, k + '.jpg')
    im = Image.open(p).convert('RGB')
    im.thumbnail((cell - 6, cell - 6))
    x = (i % cols) * cell
    y = (i // cols) * (cell + 26)
    sheet.paste(im, (x + 3, y + 3))
    d.text((x + 4, y + cell + 3), k[:24], font=font, fill=(200, 40, 40) if os.path.exists(new) else (30, 30, 40))
sheet.save(out, quality=88)
print(out, len(keys))
