# 把一个目录里的 jpg 拼成带编号的对照图(看候选图用)
# 用法: py -3 sheet.py <目录> <输出jpg> [每格像素=260] [列数=6]
import os, sys
from PIL import Image, ImageDraw, ImageFont
src, out = sys.argv[1], sys.argv[2]
cell = int(sys.argv[3]) if len(sys.argv) > 3 else 260
cols = int(sys.argv[4]) if len(sys.argv) > 4 else 6
files = sorted([f for f in os.listdir(src) if f.lower().endswith('.jpg')], key=lambda s: (len(s), s))
rows = (len(files) + cols - 1) // cols
label = 30
sheet = Image.new('RGB', (cols * (cell + 6) + 6, rows * (cell + label + 6) + 6), (28, 34, 48))
d = ImageDraw.Draw(sheet)
try:
    font = ImageFont.truetype('C:/Windows/Fonts/arialbd.ttf', 20)
except Exception:
    font = ImageFont.load_default()
for i, f in enumerate(files):
    im = Image.open(os.path.join(src, f)).convert('RGB')
    im = im.resize((cell, cell), Image.LANCZOS)
    x = 6 + (i % cols) * (cell + 6); y = 6 + (i // cols) * (cell + label + 6)
    sheet.paste(im, (x, y))
    d.text((x + 4, y + cell + 3), os.path.splitext(f)[0], fill=(255, 255, 255), font=font)
sheet.save(out, quality=82)
print(out, sheet.size, len(files))
