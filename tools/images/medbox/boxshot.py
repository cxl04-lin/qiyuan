# 药品的默认配图("药盒照"):从两张不带品牌的实拍药盒照片出发,把盒面摆正、擦掉上面原来的外文,重新印一个干净的版面,
# 药名由界面压上去(common/MedPhoto:盒面上留白的那一块)。2026-12-20 晚做的。
#   为什么这样做:用户说"药品的图片很奇怪 能不能像我上传的那个盐酸米诺环素胶囊的图片一样 真实一点"——
#   他拍的那张是真药盒的正面,药名用大字印在盒面上。每种药的真盒子我们不可能都有照片(Pexels 上也没有不带品牌的中成药 / 西药盒),
#   所以拿真的药盒照片当底(真纸、真光影、真影子),盒面换成干净的版面,再把这个药的名字印上去。
#   之前三版(散装药片 → 画出来的药盒 → 原样用的样机盒)用户都说难看 / 奇怪,样机盒上的字是格鲁吉亚文,看着像乱码。
# 两张底图(Pexels, licence 免署名;原图在 orig\):
#   9227786  正对着拍的盒子(左下角、右上角的坐标在 TEMPLATES 里,是放大看角量出来的)
#   9227784  斜放的盒子(按盒面四个角做仿射变换摆正;盒子右端和上沿原来露着深红色的侧面,换成和版面同一个颜色)
# 用法: py -3 -I boxshot.py [输出目录]     (默认写到 .\shot\,同时写 manifest.json:每张图上"药名"留白那一块的位置)
import os
import sys
import colorsys
from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

S = 1152                                   # 工作尺寸(最后缩到 576 放进工程)
ASPECT = 1.5                               # 输出里盒面的长宽比。照片上的盒子是细长的(2.16),上下拉到 1.5(和用户拍的那盒盐酸米诺环素胶囊差不多):
                                           # 圆形小图里盒子占得更满,药名那块留白才够大;拉的是整张照片,纸纹和影子看不出变形
FACE_W = 1060                              # 盒面在整张图里的宽度(像素):四角刚好被圆形的小图裁掉一点,盒子占满
HERE = os.path.dirname(os.path.abspath(__file__))
FONT = 'C:\\Windows\\Fonts\\msyh.ttc'

# (名字, 原图文件, 盒面四个角: 左上 / 右上 / 右下 / 左下, 露在外面的侧面要不要跟着换色)
TEMPLATES = [
    ('flat', 'box_9227786.jpg', [(133, 338), (956, 338), (956, 718), (133, 718)], False),
    ('tilt', 'box_9227784.jpg', [(347, 647), (1041, 133), (1276, 449), (587, 971)], True)
]
COLOURS = [
    ('blue', (42, 110, 200)), ('green', (38, 150, 96)), ('red', (206, 58, 52)),
    ('orange', (226, 126, 40)), ('purple', (112, 88, 208)), ('teal', (18, 148, 148))
]
DESIGNS = ['side', 'band', 'block']

FINE_1 = '贮藏:遮光,密封,置阴凉干燥处'
FINE_2 = '批号、有效期见盒体侧面'


# 把原图按盒面摆正:输出画布 S×S,盒面落在 rect 里(仿射变换,这两张照片的透视都很小)
def rectify(corners):
    fw = FACE_W
    fh = round(fw / ASPECT)
    x0 = (S - fw) // 2
    y0 = (S - fh) // 2
    tl, tr, br, bl = corners
    a = (tr[0] - tl[0]) / fw
    b = (bl[0] - tl[0]) / fh
    c = tl[0] + PAD - a * x0 - b * y0
    d = (tr[1] - tl[1]) / fw
    e = (bl[1] - tl[1]) / fh
    f = tl[1] + PAD - d * x0 - e * y0
    return (a, b, c, d, e, f), (x0, y0, x0 + fw, y0 + fh)


PAD = 700    # 摆正之前先给原图四周镜像补这么宽的一圈(斜放的那张,画布的角会伸到原图外面)


def load(name):
    src = Image.open(os.path.join(HERE, 'orig', name)).convert('RGB')
    w, h = src.size
    p = PAD
    big = Image.new('RGB', (w + 2 * p, h + 2 * p))
    big.paste(src, (p, p))
    big.paste(src.crop((0, 0, p, h)).transpose(Image.FLIP_LEFT_RIGHT), (0, p))
    big.paste(src.crop((w - p, 0, w, h)).transpose(Image.FLIP_LEFT_RIGHT), (p + w, p))
    big.paste(src.crop((0, 0, w, p)).transpose(Image.FLIP_TOP_BOTTOM), (p, 0))
    big.paste(src.crop((0, h - p, w, h)).transpose(Image.FLIP_TOP_BOTTOM), (p, p + h))
    big.paste(src.crop((0, 0, p, p)).transpose(Image.ROTATE_180), (0, 0))
    big.paste(src.crop((w - p, 0, w, p)).transpose(Image.ROTATE_180), (p + w, 0))
    big.paste(src.crop((0, h - p, p, h)).transpose(Image.ROTATE_180), (0, p + h))
    big.paste(src.crop((w - p, h - p, w, h)).transpose(Image.ROTATE_180), (p + w, p + h))
    return big


# 盒面白色的那一块:纸的颜色(中位数)和光照(亮度沿盒面慢慢变化,拟合一个平面;原来印的字和色块都不算)
def paper_and_light(canvas, rect):
    px = canvas.load()
    x0, y0, x1, y1 = rect
    rs = []
    gs = []
    bs = []
    samples = []
    step = 6
    for y in range(y0 + 6, y1 - 6, step):
        for x in range(x0 + 6, x1 - 6, step):
            r, g, b = px[x, y]
            l = 0.299 * r + 0.587 * g + 0.114 * b
            mx = max(r, g, b)
            mn = min(r, g, b)
            if l > 205 and (mx - mn) < 18:
                rs.append(r)
                gs.append(g)
                bs.append(b)
                samples.append(((x - x0) / (x1 - x0), (y - y0) / (y1 - y0), l))
    rs.sort()
    gs.sort()
    bs.sort()
    n = len(rs) // 2
    paper = (rs[n], gs[n], bs[n])
    # 最小二乘: l = k0 + k1*u + k2*v
    s00 = s01 = s02 = s11 = s12 = s22 = 0.0
    t0 = t1 = t2 = 0.0
    for u, v, l in samples:
        s01 += u
        s02 += v
        s11 += u * u
        s12 += u * v
        s22 += v * v
        t0 += l
        t1 += l * u
        t2 += l * v
    s00 = float(len(samples))
    m = [[s00, s01, s02, t0], [s01, s11, s12, t1], [s02, s12, s22, t2]]
    k = solve3(m)
    return paper, k, paper[0] * 0.299 + paper[1] * 0.587 + paper[2] * 0.114


def solve3(m):
    # 三元一次方程(克莱姆法则)
    def det(a):
        return (a[0][0] * (a[1][1] * a[2][2] - a[1][2] * a[2][1])
                - a[0][1] * (a[1][0] * a[2][2] - a[1][2] * a[2][0])
                + a[0][2] * (a[1][0] * a[2][1] - a[1][1] * a[2][0]))
    a = [[r[0], r[1], r[2]] for r in m]
    da = det(a)
    out = []
    for i in range(3):
        b = [row[:] for row in a]
        for r in range(3):
            b[r][i] = m[r][3]
        out.append(det(b) / da)
    return out


# 光照图:盒面那一块是"亮度 / 纸的亮度",其余是纯白。4×4 的小图放大成平面
def light_image(rect, k, base):
    x0, y0, x1, y1 = rect
    small = Image.new('L', (4, 4))
    px = small.load()
    top = 0.0
    for j in range(4):
        for i in range(4):
            u = i / 3.0
            v = j / 3.0
            top = max(top, k[0] + k[1] * u + k[2] * v)
    for j in range(4):
        for i in range(4):
            u = i / 3.0
            v = j / 3.0
            px[i, j] = int(round(255 * (k[0] + k[1] * u + k[2] * v) / top))
    face = small.resize((x1 - x0, y1 - y0), Image.BICUBIC)
    light = Image.new('L', (S, S), 255)
    light.paste(face, (x0, y0))
    return light


# 盒面的版面:纸色打底 + 色块 + 两行看不清的小字,药名那一块留白。返回 (图, 药名留白在整张图里的位置)
def design(dr, colour, rect, paper):
    x0, y0, x1, y1 = rect
    w = x1 - x0
    h = y1 - y0
    im = Image.new('RGB', (S, S), paper)
    d = ImageDraw.Draw(im)
    if dr == 'side':
        # 左边一块斜的面板,面板上一个白色小圆(牌子标的位置)
        d.polygon([(x0, y0), (x0 + 0.31 * w, y0), (x0 + 0.21 * w, y1), (x0, y1)], fill=colour)
        r = 0.055 * h
        cx = x0 + 0.13 * w
        cy = y0 + 0.24 * h
        d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=(255, 255, 255))
        name = (0.33, 0.07, 0.965, 0.665)
        fine = (0.35, 0.73)
    elif dr == 'band':
        # 上面一条色带,带子右端一个白色小圆
        d.rectangle([x0, y0, x1, y0 + 0.27 * h], fill=colour)
        r = 0.07 * h
        cx = x1 - 0.075 * h - r
        cy = y0 + 0.135 * h
        d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=(255, 255, 255))
        name = (0.05, 0.30, 0.965, 0.735)
        fine = (0.05, 0.80)
    else:
        # 左边一条窄色块,右下一道细线
        d.rectangle([x0, y0, x0 + 0.13 * w, y1], fill=colour)
        d.rectangle([x0 + 0.22 * w, y1 - 0.06 * h, x1, y1], fill=colour)
        name = (0.19, 0.07, 0.965, 0.665)
        fine = (0.22, 0.73)
    # 两行小字(真盒子上的小字):灰、小,缩到 576 以后刚好认不出单个字
    f = ImageFont.truetype(FONT, int(0.042 * h))
    ty = y0 + fine[1] * h
    d.text((x0 + fine[0] * w, ty), FINE_1, font=f, fill=(128, 130, 136))
    d.text((x0 + fine[0] * w, ty + 0.09 * h), FINE_2, font=f, fill=(128, 130, 136))
    return im, ((x0 + name[0] * w) / S, (y0 + name[1] * h) / S, (x0 + name[2] * w) / S, (y0 + name[3] * h) / S)


# 盒子露在外面的侧面原来是深红色(样机自己的设计):换成和版面一样的颜色(只动饱和度高的像素,纸色的侧面和影子不动)
def recolour_sides(canvas, rect, colour):
    x0, y0, x1, y1 = rect
    px = canvas.load()
    th, ts, tv = colorsys.rgb_to_hsv(colour[0] / 255.0, colour[1] / 255.0, colour[2] / 255.0)
    for x in range(x1 - 8, x1 + 40):
        for y in range(y0 - 40, y1 + 40):
            r, g, b = px[x, y]
            h, s, v = colorsys.rgb_to_hsv(r / 255.0, g / 255.0, b / 255.0)
            if s > 0.35:
                nr, ng, nb = colorsys.hsv_to_rgb(th, ts, v)
                px[x, y] = (int(nr * 255), int(ng * 255), int(nb * 255))
    for y in range(y0 - 26, y0 + 9):
        for x in range(x0 - 4, x1 + 5):
            r, g, b = px[x, y]
            h, s, v = colorsys.rgb_to_hsv(r / 255.0, g / 255.0, b / 255.0)
            if s > 0.35:
                nr, ng, nb = colorsys.hsv_to_rgb(th, ts * 0.9, v)
                px[x, y] = (int(nr * 255), int(ng * 255), int(nb * 255))


def build(out_dir):
    os.makedirs(out_dir, exist_ok=True)
    manifest = []
    for tpl in TEMPLATES:
        tname, fname, corners, fix_sides = tpl
        coeffs, rect = rectify(corners)
        src = load(fname)
        canvas = src.transform((S, S), Image.AFFINE, coeffs, resample=Image.BICUBIC)
        paper, k, base = paper_and_light(canvas, rect)
        light = light_image(rect, k, base)
        for dr in DESIGNS:
            for cname, colour in COLOURS:
                im, label = design(dr, colour, rect, paper)
                face = im.crop(rect)
                face = ImageChops.multiply(face, light.crop(rect).convert('RGB'))
                noise = Image.effect_noise((rect[2] - rect[0], rect[3] - rect[1]), 7).convert('RGB')
                face = ImageChops.add(face, noise, 1, -128)
                mask = Image.new('L', face.size, 0)
                ImageDraw.Draw(mask).rectangle([1, 1, face.size[0] - 2, face.size[1] - 2], fill=255)
                mask = mask.filter(ImageFilter.GaussianBlur(0.8))
                out = canvas.copy()
                if fix_sides:
                    recolour_sides(out, rect, colour)
                out.paste(face, (rect[0], rect[1]), mask)
                small = out.resize((576, 576), Image.LANCZOS)
                fn = 'medbox_%s_%s_%s.jpg' % (tname, dr, cname)
                small.save(os.path.join(out_dir, fn), quality=86)
                manifest.append({'file': fn, 'label': [round(v, 4) for v in label]})
                print(fn, os.path.getsize(os.path.join(out_dir, fn)))
    import json
    with open(os.path.join(out_dir, 'manifest.json'), 'w', encoding='utf-8') as fh:
        json.dump(manifest, fh, ensure_ascii=False, indent=1)
    return manifest


if __name__ == '__main__':
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, 'shot')
    build(out)
