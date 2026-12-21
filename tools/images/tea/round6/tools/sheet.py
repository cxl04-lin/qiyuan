# 把一 directory 里的图拼成对照图(每格下面写文件名 / 编号),用来一屏比颜色和构图。
#   py -3 -I sheet.py <图或目录>... --out 输出.jpg [--cell 250] [--cols 8] [--only 子串,子串] [--label 编号:说明,...]
# 多个目录会按给定的顺序排;--only 只留文件名里含任一子串的
import os, sys
from PIL import Image, ImageDraw, ImageFont

args = sys.argv[1:]
out = args[args.index('--out') + 1] if '--out' in args else 'sheet.jpg'
cell = int(args[args.index('--cell') + 1]) if '--cell' in args else 250
cols = int(args[args.index('--cols') + 1]) if '--cols' in args else 8
only = args[args.index('--only') + 1].split(',') if '--only' in args else []
srcs = [a for i, a in enumerate(args) if not a.startswith('--') and (i == 0 or not args[i - 1].startswith('--'))]
files = []
for s in srcs:
    if os.path.isdir(s):
        for f in sorted(os.listdir(s)):
            if f.lower().endswith(('.jpg', '.jpeg', '.png')):
                if not only or any(o in f for o in only):
                    files.append(os.path.join(s, f))
    else:
        files.append(s)
font = ImageFont.truetype('C:/Windows/Fonts/msyh.ttc', 15)
rows = (len(files) + cols - 1) // cols
sheet = Image.new('RGB', (cols * cell, rows * (cell + 26)), (245, 245, 248))
d = ImageDraw.Draw(sheet)
for i, f in enumerate(files):
    im = Image.open(f).convert('RGB')
    im.thumbnail((cell - 6, cell - 6))
    x = (i % cols) * cell
    y = (i // cols) * (cell + 26)
    sheet.paste(im, (x + 3, y + 3))
    d.text((x + 4, y + cell + 3), os.path.basename(f)[:26], font=font, fill=(30, 30, 40))
sheet.save(out, quality=88)
print(out, len(files), sheet.size)
