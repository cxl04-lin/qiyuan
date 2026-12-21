# round5 出图(2026-12-20 晚,用户说"有一些茶的图片差不多 颜色也差不多 感觉没区别 显得就是一样的茶 不同名字罢了"):
# 这一版只换"看着差不多"的那些茶,换成能看见自己材料、颜色也拉开了的实拍照片;调色比第四版轻得多 ——
# 第四版把每张都往同一个亮度、同一个白平衡上拉,结果全都一个色调。这一版只做亮度拉伸 + 轻微统一曝光,色彩各自保留。
#   py -3 -I tools/build.py            出全部 final/
#   py -3 -I tools/build.py KEY ...    只重做这几个 key
# 裁切参数同第四版:cx / cy = 主体中心在原图里的位置(0~1),z = 正方形边长占原图短边的比例。
# 原图放 tea-orig/<编号>.jpg(w=1400)。做完跑 py -3 -I tools/verify.py,再 node ../install-round5.cjs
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
    # ---- 养气血 ----
    'tea_hongzao_gouqi': (5662253, 0.50, 0.40, 1.0),          # 枸杞饮(俯拍,旁边一碗枸杞)
    'tea_huangqi_hongzao': (39268177, 0.50, 0.50, 1.0),      # 粗陶壶 + 一盘药材干片
    'tea_dangshen_hongzao': (15707370, 0.55, 0.46, 1.0),     # 白底:一小碗红枣 + 一小杯茶
    'tea_huangjing': (7470519, 0.50, 0.58, 1.0),             # 往瓷杯里倒茶
    'tea_o_huangqi_jupi': (8329964, 0.50, 0.50, 1.0),        # 玻璃杯 + 小壶 + 干橘皮、八角
    'tea_o_lianzi_baihe_zao': (16122323, 0.50, 0.50, 1.0),   # 金边红碗甜羹 + 陈皮
    'tea_huangqi_gouqi': (29387141, 0.50, 0.50, 1.0),        # 玻璃罐琥珀茶 + 小碗枸杞、红枣片
    # ---- 解疲累 ----
    'need_pilao': (5389351, 0.50, 0.52, 1.0),                # 两杯粉色花草茶
    # ---- 眼睛亮 ----
    'tea_o_sangye_juhua': (36228288, 0.50, 0.62, 1.0),       # 玻璃壶 + 两杯叶子茶
    'tea_o_gouqi_juhua_jueming': (29632068, 0.50, 0.50, 1.0),  # 一杯菊花茶,四周一片黄菊
    'need_yanmu': (37931437, 0.50, 0.50, 1.0),               # 一簇白菊花
    # ---- 脾胃好 ----
    'tea_jupi_puer': (36873297, 0.50, 0.50, 1.0),            # 红褐色茶 + 橙片、肉桂(夜景)
    'tea_fuling_shanyao': (220693, 0.50, 0.50, 1.0),         # 一根山药 + 一片切面
    'tea_shanzha_maiya': (980127, 0.50, 0.42, 1.0),          # 红棕色果茶 + 红果
    'tea_lianzi_qianshi': (40143319, 0.50, 0.50, 1.0),       # 陶碗里的芡实 / 莲子
    'need_wei': (15707373, 0.50, 0.50, 1.0),                 # 白布上一碗红枣
    # ---- 睡得稳 ----
    'tea_guiyuan_lianzi': (36766999, 0.50, 0.50, 1.0),       # 一串串鲜桂圆
    'tea_baihe_lianzi': (6989863, 0.46, 0.55, 1.0),          # 白瓷盖碗:浅色汤 + 白色瓣状物 + 梨
    'tea_o_longyan_suanzaoren_qianshi': (6989867, 0.50, 0.52, 1.0),  # 两碗热汤(红枣、银耳)
    # ---- 嗓子润 ----
    'tea_luohanguo': (8329970, 0.50, 0.50, 1.0),             # 玻璃碗杯:红褐茶 + 柠檬、肉桂、八角
    'tea_fengmi_ningmeng': (12973240, 0.50, 0.52, 1.0),      # 柠檬水(柠檬片看得见)
    'tea_yuzhu_maidong': (8329280, 0.50, 0.50, 1.0),         # 木板 + 五碗干花干果 + 一壶红褐茶
    'tea_juhua_jinyinhua': (7138778, 0.50, 0.50, 1.0),       # 俯拍玻璃杯:黄绿茶 + 白花
    'tea_shihu_maidong': (8329962, 0.50, 0.50, 1.0),         # 玻璃杯浅绿茶 + 茶滤
    'tea_baihe_xueli': (6148201, 0.50, 0.56, 1.0),           # 两个梨 + 一杯茶 + 一朵百合
    'tea_wumei': (34467117, 0.50, 0.50, 1.0),                # 深紫红色饮品(梅子罐)
    # ---- 心情好 ----
    'tea_meigui': (6912917, 0.46, 0.50, 1.0),                # 玻璃杯 + 粉玫瑰
    'need_xinqing': (16043283, 0.50, 0.62, 1.0),             # 金边杯红琥珀茶 + 玫瑰花瓣
}
# 第五版不动四季横图(它们和春 / 夏 / 秋 / 冬对应那款茶共用一张照片;那四款茶换了图的话横图要跟着重做)
WIDE = {}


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
    # 轻调:亮度拉伸 → 平均亮度往 168 靠一半(指数 0.6)→ 太暗的再抬到 118 以上(缩略图里不能是一团黑);
    # 不做白平衡中和、不降饱和度(第四版那样做会把照片各自的色调抹平,全都一个样)
    im = lum_stretch(im.convert('RGB'))
    m = ImageStat.Stat(im.convert('L')).mean[0]
    f = clamp((168.0 / max(1.0, m)) ** 0.6, 0.86, 1.7)
    im = ImageEnhance.Brightness(im).enhance(f)
    m2 = ImageStat.Stat(im.convert('L')).mean[0]
    if m2 < 118:
        im = ImageEnhance.Brightness(im).enhance(clamp(118.0 / max(1.0, m2), 1.0, 1.6))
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
