# 把 Pexels 上那组空白药盒的实拍(横图)裁成方图,并按色相做出不同的配色。
# 用法: py -3 -I medbox.py <输入目录> <输出目录>
#   输出 <输出目录>\b<照片编号>_<色相偏移>.jpg (576x576)
import os, sys
from PIL import Image, ImageFilter

src, dst = sys.argv[1], sys.argv[2]
MARGIN = float(sys.argv[3]) if len(sys.argv) > 3 else 1.0
os.makedirs(dst, exist_ok=True)
SHIFTS = [int(x) for x in (sys.argv[4] if len(sys.argv) > 4 else '0,20,40,90,115,135,150,170,200,225,240').split(',')]   # H 通道(0-255)上加的数;0 = 原色
PREFIX = sys.argv[5] if len(sys.argv) > 5 else 'box_'
ONLY = set(sys.argv[6].split(',')) if len(sys.argv) > 6 else None

def square(im):
    """按"不是背景的像素"(有颜色的色块、深色文字、阴影)找出药盒的范围,裁一个带一点边的正方形"""
    w, h = im.size
    hsv = im.convert('HSV')
    hp, sp, vp = hsv.split()
    # 有颜色(s 高)或者比较暗(v 低)的像素
    mask = sp.point(lambda s: 255 if s > 60 else 0)
    dark = vp.point(lambda v: 255 if v < 205 else 0)
    from PIL import ImageChops
    mask = ImageChops.lighter(mask, dark).filter(ImageFilter.MaxFilter(9))
    # 投影:每一列 / 每一行里前景像素占的比例,超过 1% 的算在范围里
    mp = mask.load()
    cols = [sum(1 for y in range(0, h, 4) if mp[x, y]) for x in range(0, w, 4)]
    rows = [sum(1 for x in range(0, w, 4) if mp[x, y]) for y in range(0, h, 4)]
    def span(a, need):
        idx = [i for i, v in enumerate(a) if v >= need]
        return (idx[0] * 4, (idx[-1] + 1) * 4) if idx else (0, len(a) * 4)
    x0, x1 = span(cols, max(2, int(0.02 * (h / 4))))
    y0, y1 = span(rows, max(2, int(0.02 * (w / 4))))
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    side = int(max(x1 - x0, y1 - y0) * MARGIN)
    if side > min(w, h):
        side = min(w, h)
    l = min(max(cx - side / 2, 0), w - side)
    t = min(max(cy - side / 2, 0), h - side)
    return im.crop((int(l), int(t), int(l) + side, int(t) + side)), (int(l), int(t), side)

for f in sorted(os.listdir(src)):
    if not f.endswith('.jpg') or not f.startswith(PREFIX):
        continue
    if ONLY is not None and f[len(PREFIX):].split('.')[0] not in ONLY:
        continue
    im = Image.open(os.path.join(src, f)).convert('RGB')
    sq, box = square(im)
    for sh in SHIFTS:
        out = sq
        if sh:
            hsv = sq.convert('HSV')
            hp, sp, vp = hsv.split()
            hp = hp.point(lambda v: (v + sh) % 256)
            out = Image.merge('HSV', (hp, sp, vp)).convert('RGB')
        out = out.resize((576, 576), Image.LANCZOS)
        name = 'b%s_%03d.jpg' % (f[len(PREFIX):].split('.')[0], sh)
        out.save(os.path.join(dst, name), quality=84, optimize=True)
    print(f, 'crop', box, 'of', im.size)
