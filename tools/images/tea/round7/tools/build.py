# round7 出图(2026-12-21 凌晨,xy 会话;用户看了第六版说"茶类的这些图片还是不行 有好几款名字不同 用同样的图片 有些看起来跟毒药一样"):
# 这一版只做两件事,别的不动:
#   1) 56 张(44 款茶 + 7 个茶类 + 全部茶饮 + 四季)每一张用的是不同场景的照片。原来四季横图和当季推荐的那款茶共用一张照片、
#      同一组照片(编号挨着的几张)分给好几款茶,一共 5 对完全一样、七八对看着一样,全部拆开;同一类茶(茶类页里排在一起的那几张)里不许出现相似的照片。
#   2) 深蓝紫、发黑、发浑、水里漂着看不清的东西的图全部换掉。茶汤颜色按材料来:红枣 / 桂圆 / 山楂类偏红或琥珀,菊花类是黄茶带花,
#      莲子 / 百合 / 麦冬类是浅色清茶,薄荷 / 荷叶类偏绿,乌梅 / 洛神花类是透亮的红。
#   py -3 -I tools/build.py            出全部 final/
#   py -3 -I tools/build.py KEY ...    只重做这几个 key
# 裁切参数:cx / cy = 杯子在原图里的位置(0~1),z = 正方形边长占原图短边的比例(杯子占画面宽度一半上下)。四季横图见 WIDE。
# 原图:round7/tea-orig/<编号>.jpg(宽 1400;Pexels 免费实拍照片,照片页 https://www.pexels.com/photo/<编号>/)。
# 做完跑 py -3 -I tools/sheet.py 出对照图看一遍,再 node ../../install-round7.cjs --dry
import os, sys, glob, json
from PIL import Image, ImageEnhance, ImageStat

R = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ORIG = os.path.join(R, 'tea-orig')
OUT = os.path.join(R, 'final')
SQ_SIZE = 576
WIDE_SIZE = (1000, 470)          # 四季横图,和第六版一样 2.1 : 1
MAX_BYTES = 110 * 1024


def find(idn):
    for pat in ('%d.jpg' % idn, '*_%d.jpg' % idn):
        hits = glob.glob(os.path.join(ORIG, pat))
        if hits:
            return hits[0]
    raise SystemExit('找不到编号 %d 的原图(%s)' % (idn, ORIG))


def clamp(v, lo, hi):
    return max(lo, min(hi, v))


def square(im, cx, cy, z):
    W, H = im.size
    S = int(round(min(W, H) * z))
    x0 = int(round(clamp(cx * W - S / 2.0, 0, W - S)))
    y0 = int(round(clamp(cy * H - S / 2.0, 0, H - S)))
    return im.crop((x0, y0, x0 + S, y0 + S))


def wide(im, cx, cy, z, ax=0.0):
    # 以 (cx, cy) 为中心、按横图的长宽比裁一块,宽度 = 原图短边 × z;ax = 把窗口往左挪多少(窗口宽的比例),杯子落在横图偏右
    W, H = im.size
    w = min(int(round(min(W, H) * z)), W)
    h = min(int(round(w * WIDE_SIZE[1] / float(WIDE_SIZE[0]))), H)
    x0 = int(round(clamp(cx * W - w / 2.0 - ax * w, 0, W - w)))
    y0 = int(round(clamp(cy * H - h / 2.0, 0, H - h)))
    return im.crop((x0, y0, x0 + w, y0 + h))


def lum_stretch(im):
    # 只在亮度上找 0.3% / 99.8% 分位,三个通道同一条曲线(不改变色彩平衡)
    h = im.convert('L').histogram()
    n = sum(h)
    lo = 0; acc = 0
    for v in range(256):
        acc += h[v]
        if acc >= n * 0.003:
            lo = v; break
    hi = 255; acc = 0
    for v in range(255, -1, -1):
        acc += h[v]
        if acc >= n * 0.002:
            hi = v; break
    if hi - lo < 40:
        return im
    k = 255.0 / (hi - lo)
    m = [clamp(int(round((i - lo) * k)), 0, 255) for i in range(256)]
    return im.point(m * 3)


def grade(im):
    # 轻调:亮度拉伸 → 平均亮度往 176 靠一半 → 太暗的抬到 125 以上
    im = lum_stretch(im.convert('RGB'))
    m = ImageStat.Stat(im.convert('L')).mean[0]
    f = clamp((176.0 / max(1.0, m)) ** 0.5, 0.9, 1.6)
    im = ImageEnhance.Brightness(im).enhance(f)
    m2 = ImageStat.Stat(im.convert('L')).mean[0]
    if m2 < 125:
        im = ImageEnhance.Brightness(im).enhance(clamp(125.0 / max(1.0, m2), 1.0, 1.5))
    return im


def save_jpg(im, dst, q, max_bytes=None):
    while True:
        im.save(dst, 'JPEG', quality=q, optimize=True, progressive=False)
        sz = os.path.getsize(dst)
        if max_bytes is None or sz <= max_bytes or q <= 60:
            return sz, q
        q -= 2


# key: (编号, cx, cy, z)。没写在这里的 key 保持工程里现在的图
SQ = {
}

# 四季横图:(编号, 杯子中心 x, 杯子中心 y, 窗口宽 = 原图短边 × z, ax = 杯子在横图里往右挪多少)。轮播的字压在左下角、右边留给杯子
WIDE = {
}


def run(keys):
    if not os.path.isdir(OUT):
        os.makedirs(OUT)
    only = set(keys) if keys else None
    report = []
    ids = {}
    for key, (idn, cx, cy, z) in SQ.items():
        if only is not None and key not in only:
            continue
        im = Image.open(find(idn)).convert('RGB')
        out = grade(square(im, cx, cy, z)).resize((SQ_SIZE, SQ_SIZE), Image.LANCZOS)
        dst = os.path.join(OUT, key + '.jpg')
        sz, q = save_jpg(out, dst, 84, MAX_BYTES)
        report.append((key, idn, sz, q, ImageStat.Stat(out).mean))
        ids.setdefault(idn, []).append(key)
    for key, (idn, cx, cy, z, ax) in WIDE.items():
        if only is not None and key not in only:
            continue
        im = Image.open(find(idn)).convert('RGB')
        out = grade(wide(im, cx, cy, z, ax)).resize(WIDE_SIZE, Image.LANCZOS)
        dst = os.path.join(OUT, key + '.jpg')
        sz, q = save_jpg(out, dst, 84, 150 * 1024)
        report.append((key, idn, sz, q, ImageStat.Stat(out).mean))
        ids.setdefault(idn, []).append(key)
    for key, idn, sz, q, mean in report:
        L = 0.299 * mean[0] + 0.587 * mean[1] + 0.114 * mean[2]
        print('%-34s %9d  %6.1fKB  q%d  RGB %3.0f %3.0f %3.0f  L=%3.0f%s' % (
            key, idn, sz / 1024.0, q, mean[0], mean[1], mean[2], L, '  <-- 偏暗' if L < 120 else ''))
    dup = [(i, ks) for i, ks in ids.items() if len(ks) > 1]
    if dup:
        print('!! 同一张照片用在了多个 key 上:', dup)
    with open(os.path.join(OUT, 'manifest.json'), 'w', encoding='utf-8') as fh:
        json.dump({'round': 7, 'date': '2026-12-21', 'source': 'Pexels(免费实拍照片,https://www.pexels.com/photo/<编号>/)',
                   'why': '用户:名字不同的茶用了同样的图片;有些看着像毒药。这一版 56 张各用不同场景的照片,深蓝紫 / 发黑 / 发浑的全部换掉',
                   'square': {k: {'id': v[0], 'cx': v[1], 'cy': v[2], 'z': v[3]} for k, v in SQ.items()},
                   'wide': {k: {'id': v[0], 'cx': v[1], 'cy': v[2], 'z': v[3], 'ax': v[4]} for k, v in WIDE.items()}},
                  fh, ensure_ascii=False, indent=1)
    print('出图 %d 张 -> %s' % (len(report), OUT))


if __name__ == '__main__':
    run(sys.argv[1:])
