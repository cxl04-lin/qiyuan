# round4 出图:从 tea-orig/<编号>.jpg(w=1400 原图)裁成正方形(以茶杯为中心)→ 统一调色 → final/
#   py -3 -I tools/build.py            出全部 final/
#   py -3 -I tools/build.py KEY ...    只重做这几个 key(以及它们的 season 横图)
#
# 裁切参数:cx / cy = 茶杯中心在原图里的位置(0~1),z = 正方形边长占原图短边的比例(默认 1.0);
# 正方形会先按 cx / cy 居中,再被限制在原图范围内。横图(season_*)从同一张原图上裁 3:2,top = 上边在原图高度里的位置(0~1)。
# 调色:只在亮度上做很轻的对比拉伸(不逐通道拉,避免改变色偏)→ 白平衡往中性拉一半(整幅图的平均色往中性靠)→
#       平均亮度往 172 靠 75% → 整体加一点暖(R +2%,B -2.5%)→ 饱和度 -7% → 对比 +2%。
# 输出:方图质量 82、超过 110KB 就每次降 2;横图质量 84、超过 150KB 就每次降 2。
# 做完用 tools/verify.py 自检(数量 / 尺寸 / 体积 / manifest 是否一致)。
import os, sys, json, time
from PIL import Image, ImageEnhance, ImageOps, ImageStat, ImageChops

R = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ORIG = os.path.join(R, 'tea-orig')
OUT = os.path.join(R, 'final')
SQ_SIZE, WIDE_SIZE = 576, (960, 640)
MAX_BYTES = 110 * 1024
TARGET_LUM, LUM_PULL = 172.0, 0.75
WARM_R, WARM_B, SAT, CON = 1.02, 0.975, 0.93, 1.02

# key: (编号, cx, cy, z)
SQ = {
    # 养气血
    'tea_hongzao_gouqi': (20632734, 0.50, 0.385, 1.0),
    'tea_guiyuan_hongzao': (20632751, 0.50, 0.50, 1.0),
    'tea_huangqi_hongzao': (40380323, 0.50, 0.53, 1.0),
    'tea_dangshen_hongzao': (38958415, 0.50, 0.49, 1.0),
    'tea_sangshen_gouqi': (5742744, 0.50, 0.46, 1.0),
    'tea_hongzao_shengjiang': (34928356, 0.50, 0.47, 1.0),
    'tea_o_huangqi_jupi': (4466915, 0.50, 0.48, 1.0),
    'tea_o_lianzi_baihe_zao': (17250503, 0.50, 0.62, 0.90),
    'need_qixue': (29632044, 0.50, 0.63, 1.0),
    # 解疲累
    'tea_huangjing': (33489602, 0.50, 0.45, 1.0),
    'tea_xiyangshen_gouqi': (35240989, 0.50, 0.25, 1.0),
    'tea_dangshen_maidong': (1362537, 0.45, 0.50, 1.0),
    'tea_lingzhi_hongzao': (30216010, 0.50, 0.47, 1.0),
    'tea_huangqi_gouqi': (7470519, 0.50, 0.60, 1.0),
    'tea_heye_shanzha': (14518597, 0.50, 0.45, 1.0),
    'tea_bohe_lvcha': (37454564, 0.50, 0.50, 1.0),
    'need_pilao': (34928358, 0.50, 0.46, 1.0),
    # 眼睛亮
    'tea_gouqi_juhua': (38229262, 0.50, 0.375, 1.0),
    'tea_o_sangye_juhua': (38323811, 0.50, 0.31, 1.0),
    'tea_o_gouqi_juhua_jueming': (17125156, 0.50, 0.47, 1.0),
    'tea_juemingzi': (8329930, 0.50, 0.37, 1.0),
    'need_yanmu': (29632070, 0.505, 0.50, 1.0),
    # 脾胃好
    'tea_jupi_puer': (3522560, 0.50, 0.50, 1.0),
    'tea_o_shanzha_juhua_jueming': (38278291, 0.49, 0.35, 1.0),
    # 收紧到杯口特写(2026-12-19 02:4x):整幅裁的时候木托盘右下角有一枚刻上去的商标("lala" + 一片叶子),详情页大图上看得见;
    # 商标紧贴杯子右下、躲不开,所以让杯子右侧出画。窗口右边不超过原图 x≈667 就裁掉了
    'tea_o_jianpi_yin': (33934671, 0.276, 0.514, 0.60),
    'tea_o_shanyao_fuling': (6690220, 0.50, 0.27, 1.0),
    'tea_o_shanzha_jupi': (5946754, 0.50, 0.40, 1.0),
    'tea_fuling_shanyao': (6154065, 0.50, 0.53, 1.0),
    'tea_jupi_shengjiang': (6962419, 0.30, 0.50, 1.0),
    'tea_shanzha_maiya': (19826004, 0.50, 0.62, 1.0),
    'tea_lianzi_qianshi': (11551852, 0.50, 0.44, 1.0),
    'need_wei': (6962415, 0.50, 0.50, 1.0),
    # 睡得稳
    'tea_suanzaoren_baihe': (9184612, 0.50, 0.42, 1.0),
    'tea_guiyuan_lianzi': (19826009, 0.50, 0.46, 1.0),
    'tea_baihe_lianzi': (6913383, 0.60, 0.60, 1.0),
    'tea_o_longyan_suanzaoren_qianshi': (6691484, 0.50, 0.46, 1.0),
    'need_shuimian': (14127817, 0.50, 0.61, 1.0),
    # 嗓子润
    'tea_luohanguo': (5774650, 0.43, 0.40, 1.0),
    'tea_pangdahai': (29050880, 0.50, 0.53, 1.0),
    'tea_fengmi_ningmeng': (18581551, 0.50, 0.58, 1.0),
    'tea_yuzhu_maidong': (38348894, 0.50, 0.37, 1.0),
    'tea_jinyinhua': (30686038, 0.60, 0.38, 1.0),
    'tea_juhua_jinyinhua': (7138780, 0.42, 0.60, 1.0),
    'tea_shihu_maidong': (38343375, 0.50, 0.63, 1.0),
    'tea_baihe_xueli': (37863108, 0.60, 0.39, 1.0),
    'tea_wumei': (905485, 0.50, 0.56, 1.0),
    'tea_o_jinyinhua_heye': (32563087, 0.40, 0.64, 0.786),
    'need_hou': (36873287, 0.50, 0.30, 1.0),
    # 心情好
    'tea_meigui': (37649546, 0.50, 0.50, 1.0),
    'tea_foshou': (34835062, 0.50, 0.50, 1.0),
    'need_xinqing': (5389404, 0.30, 0.50, 1.0),
    # 总卡
    'need_all': (34967514, 0.50, 0.57, 0.85),
}
# key: (编号, 横图上边在原图高度里的位置)。四季横图和对应那款茶的方图是同一张照片;
# 轮播只露出正中那条 960×384,杯子要整只落在这条带里(纵向 20%~80%)、尽量在上半部。
WIDE = {
    'season_chun': (38229262, 0.175),    # 春 · 枸杞菊花茶
    'season_xia': (30686038, 0.0),       # 夏 · 金银花茶
    'season_qiu': (37863108, 0.0),       # 秋 · 百合雪梨水
    'season_dong': (20632751, 0.0),      # 冬 · 桂圆红枣茶
}


def clamp(v, lo, hi):
    return max(lo, min(hi, v))


def square(im, cx, cy, z):
    W, H = im.size
    S = int(round(min(W, H) * z))
    x0 = int(round(clamp(cx * W - S / 2.0, 0, W - S)))
    y0 = int(round(clamp(cy * H - S / 2.0, 0, H - S)))
    return im.crop((x0, y0, x0 + S, y0 + S))


def wide(im, top):
    W, H = im.size
    h = int(round(W * WIDE_SIZE[1] / float(WIDE_SIZE[0])))
    y0 = int(round(clamp(top * H, 0, H - h)))
    return im.crop((0, y0, W, y0 + h))


def lut(k):
    return [min(255, max(0, int(round(i * k)))) for i in range(256)]


def lum_stretch(im):
    # 只在亮度上找 0.3% / 99.8% 分位,三个通道用同一条曲线(不改变色彩平衡)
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


def white_ref(im):
    # 画面里最亮的 15% 里不艳的像素(S <= 0.18)当作白色参考;不够 2% 就返回 None
    small = im.resize((192, 192), Image.BILINEAR)
    L = small.convert('L')
    h = L.histogram(); n = 192 * 192
    thr = 255; acc = 0
    for v in range(255, -1, -1):
        acc += h[v]
        if acc >= n * 0.15:
            thr = v; break
    mask = Image.eval(L, lambda p: 255 if p >= thr else 0)
    smask = Image.eval(small.convert('HSV').getchannel('S'), lambda p: 255 if p <= 46 else 0)
    mask = ImageChops.multiply(mask, smask)
    if mask.histogram()[255] < n * 0.02:
        return None
    return ImageStat.Stat(small, mask=mask).mean


def grade(im):
    im = lum_stretch(im.convert('RGB'))
    small = im.resize((192, 192), Image.BILINEAR)
    r, g, b = ImageStat.Stat(small).mean
    lum = 0.299 * r + 0.587 * g + 0.114 * b
    kr = (lum / max(1.0, r)) ** 0.5
    kg = (lum / max(1.0, g)) ** 0.5
    kb = (lum / max(1.0, b)) ** 0.5
    # 单通道增益别太猛(保留各自的氛围)
    kr, kg, kb = (clamp(k, 0.78, 1.28) for k in (kr, kg, kb))
    im = Image.merge('RGB', (
        im.getchannel('R').point(lut(kr * WARM_R)),
        im.getchannel('G').point(lut(kg)),
        im.getchannel('B').point(lut(kb * WARM_B)),
    ))
    m = ImageStat.Stat(im.convert('L')).mean[0]
    f = clamp((TARGET_LUM / max(1.0, m)) ** LUM_PULL, 0.85, 1.45)
    im = ImageEnhance.Brightness(im).enhance(f)
    im = ImageEnhance.Color(im).enhance(SAT)
    im = ImageEnhance.Contrast(im).enhance(CON)
    return im


def save_jpg(im, dst, q, max_bytes=None):
    while True:
        im.save(dst, 'JPEG', quality=q, optimize=True, progressive=False)
        sz = os.path.getsize(dst)
        if max_bytes is None or sz <= max_bytes or q <= 60:
            return sz, q
        q -= 2


def run(keys):
    if not os.path.isdir(OUT):
        os.makedirs(OUT)
    only = None
    if keys:
        only = set(keys)
    report = []
    for key, (idn, cx, cy, z) in SQ.items():
        if only is not None and key not in only:
            continue
        src = os.path.join(ORIG, '%d.jpg' % idn)
        im = Image.open(src).convert('RGB')
        out = grade(square(im, cx, cy, z)).resize((SQ_SIZE, SQ_SIZE), Image.LANCZOS)
        dst = os.path.join(OUT, key + '.jpg')
        sz, q = save_jpg(out, dst, 82, MAX_BYTES)
        st = ImageStat.Stat(out)
        report.append((key, idn, sz, q, st.mean))
    for key, (idn, top) in WIDE.items():
        if only is not None and key not in only:
            continue
        src = os.path.join(ORIG, '%d.jpg' % idn)
        im = Image.open(src).convert('RGB')
        out = grade(wide(im, top)).resize(WIDE_SIZE, Image.LANCZOS)
        dst = os.path.join(OUT, key + '.jpg')
        sz, q = save_jpg(out, dst, 84, 150 * 1024)   # 横图没有硬性体积要求, 只别超过 150KB
        report.append((key, idn, sz, q, ImageStat.Stat(out).mean))
    for key, idn, sz, q, mean in report:
        print('%-38s %9d  %6.1fKB  q%d  RGB %3.0f %3.0f %3.0f  L=%3.0f' % (key, idn, sz / 1024.0, q, mean[0], mean[1], mean[2], 0.299 * mean[0] + 0.587 * mean[1] + 0.114 * mean[2]))


if __name__ == '__main__':
    run(sys.argv[1:])
