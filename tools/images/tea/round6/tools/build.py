# round6 出图(2026-12-20 晚,用户说"我希望茶类的所有图片样式都是灵芝红枣茶这样的,然后茶类颜色不要看起来都是统一的 看起来很怪"):
# 这一版全部换成"一杯茶"的实拍照片 —— 杯子是主角、大致在画面中间、明亮的生活场景(灵芝红枣茶那张 30216010 的样子),
# 不再放只有食材 / 干花、一大桌子东西的俯拍;颜色按茶类拉开(养气血红、解疲累琥珀、眼睛亮黄、嗓子润浅色、睡得稳紫、心情好粉…)。
# 调色最轻:只做亮度拉伸 + 曝光往一处靠一点,色彩各自保留(不做白平衡中和、不统一色调)。
#   py -3 -I tools/build.py            出全部 final/
#   py -3 -I tools/build.py KEY ...    只重做这几个 key
# 裁切参数:cx / cy = 杯子在原图里的位置(0~1),z = 正方形边长占原图短边的比例(杯子尽量都占画面宽度的一半左右)。
# 原图:tools/find.py 会按编号在一串目录里找(round6/tea-orig → cand/tea4 → cand/tea5 → 以前的 round4 / round5 / cand/tea1~3),w=1400。
# 做完跑 py -3 -I tools/sheet.py 出对照图看一遍,再 node ../../install-round6.cjs
import os, sys, glob, json
from PIL import Image, ImageEnhance, ImageStat

R = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CAND = os.path.join(os.environ.get('TEMP', '.'), 'ys_work', 'cand')
ORIG_DIRS = [
    os.path.join(R, 'tea-orig'),
    os.path.join(CAND, 'tea4'), os.path.join(CAND, 'tea5'),
    os.path.join(CAND, 'tea1'), os.path.join(CAND, 'tea2'), os.path.join(CAND, 'tea3'),
    os.path.join(os.path.dirname(R), 'round5', 'tea-orig'),
    os.path.join(os.path.dirname(R), 'round4', 'tea-orig'),
]
SQ_DIRS = [os.path.join(R, 'sq'), os.path.join(CAND, 'tea4', 'sq'), os.path.join(CAND, 'tea5', 'sq')]   # 子代理按杯子裁好的方图(用到的 29 张已拷一份到 round6/sq,cand 在临时目录里会没)
OUT = os.path.join(R, 'final')
SQ_SIZE = 576
WIDE_SIZE = (1000, 470)          # 四季横图:和宽屏养生页那张轮播差不多是 2.1 : 1
MAX_BYTES = 110 * 1024

# key: (编号, cx, cy, z)。写成 (编号, 0.5, 0.5, 1.0) 的直接用子代理裁好的方图(sq_<编号>.jpg),只过一遍轻调色;
# 要重新构图的就写真实的 cx / cy / z,从原图裁。没写在这里的 key 保持工程里现在的图(第四版里本来就是"一杯茶"的那些)
SQ = {
    # ---- 养气血:红 / 枣红 ----
    'tea_hongzao_gouqi': (38293153, 0.5, 0.5, 1.0),            # 洛神花鲜红,玻璃杯居中,白布 + 红花
    'tea_dangshen_hongzao': (19826011, 0.5, 0.5, 1.0),         # 橘红茶 + 白色小花,阳光透光
    'tea_huangqi_hongzao': (6154065, 0.5, 0.5, 1.0),           # 白瓷杯红琥珀茶,蕾丝桌布
    'tea_huangqi_gouqi': (33781554, 0.5, 0.5, 1.0),            # 橙红茶,杯口玫瑰花瓣,白色大理石台面
    # ---- 解疲累:金黄 / 琥珀 ----
    'need_pilao': (7303156, 0.5, 0.5, 1.0),                    # 金黄花茶,暖光侧照有影子
    'tea_o_huangqi_jupi': (7138780, 0.5, 0.5, 1.0),            # 户外木桌上的金橙茉莉花茶,有热气
    'tea_o_lianzi_baihe_zao': (7303165, 0.5, 0.5, 1.0),        # 淡金黄,白墙 + 花枝光影
    'tea_dangshen_maidong': (6912919, 0.5, 0.5, 1.0),          # 淡黄茶 + 一朵粉花,竹垫
    # ---- 眼睛亮:黄 / 黄绿 ----
    'need_yanmu': (35240992, 0.5, 0.5, 1.0),                   # 柠檬黄的花草茶,白底 + 绿植
    'tea_o_sangye_juhua': (36228285, 0.5, 0.5, 1.0),           # 黄绿薄荷茶,玻璃杯 + 玻璃碟
    'tea_juemingzi': (34928366, 0.5, 0.5, 1.0),                # 金橙色茶,玻璃杯
    # ---- 脾胃好:金黄 / 橙 / 浅色,山楂那几款偏红 ----
    'need_wei': (34928359, 0.5, 0.5, 1.0),                     # 金琥珀姜茶,蜂蜜棒 + 姜
    'tea_heye_shanzha': (980127, 0.5, 0.5, 1.0),               # 红琥珀果茶(玫瑰果 + 红浆果)
    'tea_o_shanzha_jupi': (38293145, 0.5, 0.5, 1.0),           # 洛神花鲜红,白布 + 红花
    'tea_fuling_shanyao': (7303166, 0.5, 0.5, 1.0),            # 清得近乎透明的茶,纯白底
    'tea_shanzha_maiya': (30216063, 0.5, 0.5, 1.0),            # 红褐姜茶,木板 + 木勺,暖色阳光有窗影
    'tea_lianzi_qianshi': (6912917, 0.5, 0.5, 1.0),           # 淡黄茶 + 粉色野玫瑰
    'tea_o_jinyinhua_heye': (36228284, 0.5, 0.5, 1.0),         # 黄绿薄荷茶,双层玻璃杯
    # ---- 睡得稳:褐 / 紫 ----
    'tea_guiyuan_lianzi': (5360865, 0.5, 0.5, 1.0),            # 棕色陶瓷杯,有热气,旁边薰衣草
    'tea_baihe_lianzi': (34439025, 0.5, 0.5, 1.0),             # 蓝紫蝶豆花茶,杯子大而居中
    'tea_o_longyan_suanzaoren_qianshi': (12865878, 0.5, 0.5, 1.0),  # 琥珀色茶 + 柠檬、青柠,深木桌(龙眼汤的颜色)
    # ---- 嗓子润:浅色 / 黄绿 ----
    'tea_wumei': (40547022, 0.5, 0.5, 1.0),                    # 深红褐色茶,玻璃杯特写(乌梅汤的颜色)
    'tea_foshou': (1417945, 0.5, 0.5, 1.0),                   # 橙色花草茶 + 一片绿叶,粗麻布
    'tea_fengmi_ningmeng': (8329980, 0.5, 0.5, 1.0),           # 白瓷马克杯深琥珀茶 + 一片柠檬,窗边
    'tea_yuzhu_maidong': (35240993, 0.5, 0.5, 1.0),            # 金绿花草茶,白底
    'tea_juhua_jinyinhua': (36228283, 0.5, 0.5, 1.0),          # 黄绿薄荷茶,白底
    'tea_shihu_maidong': (31251481, 0.5, 0.5, 1.0),            # 一碗绿茶,竹木托盘 + 白墙
    'tea_baihe_xueli': (37649540, 0.5, 0.5, 1.0),              # 很淡的粉茶 + 千日红花,白底
    # ---- 心情好:粉 / 玫红 ----
    'need_xinqing': (33781559, 0.5, 0.5, 1.0),                 # 窗台玫瑰茶:橙红茶 + 满杯口玫瑰花瓣,窗外绿树
}
# 四季横图:编号和这一季推荐的那款茶同一张照片(见 common/CareShow)。(编号, 杯子中心 x, 杯子中心 y, 宽 = 窗口宽占原图短边的比例, ax = 杯子在横图里往右挪多少)
# 轮播的字压在左下角、右边三成留给杯子,所以杯子要落在横图偏右的地方(ax ≈ 0.18)
WIDE = {
    'season_chun': (38229262, 0.45, 0.375, 0.80, 0.18),        # 淡黄茶 + 金盏花,杯子在原图偏左上
    'season_xia': (30686038, 0.50, 0.46, 1.10, 0.0),           # 木板上的茶壶 + 一杯茶 + 草莓
    'season_qiu': (37649540, 0.58, 0.47, 0.86, 0.18),         # 很淡的粉茶 + 千日红花
    'season_dong': (20632751, 0.617, 0.46, 1.10, 0.18),        # 红枣 + 一杯深红茶
}


def find(idn, prefer_sq=True):
    dirs = (SQ_DIRS + ORIG_DIRS) if prefer_sq else (ORIG_DIRS + SQ_DIRS)
    for d in dirs:
        for pat in ('%d.jpg' % idn, '*_%d.jpg' % idn):
            hits = glob.glob(os.path.join(d, pat))
            if hits:
                return hits[0]
    raise SystemExit('找不到编号 %d 的原图(找过:%s)' % (idn, '、'.join(dirs)))


def clamp(v, lo, hi):
    return max(lo, min(hi, v))


def square(im, cx, cy, z):
    W, H = im.size
    S = int(round(min(W, H) * z))
    x0 = int(round(clamp(cx * W - S / 2.0, 0, W - S)))
    y0 = int(round(clamp(cy * H - S / 2.0, 0, H - S)))
    return im.crop((x0, y0, x0 + S, y0 + S))


def wide(im, cx, cy, z, ax=0.0):
    # 以 (cx, cy) 为中心、按 WIDE_SIZE 的长宽比裁一块,宽度 = 原图短边 × z;ax = 把窗口往左挪多少(窗口宽的比例),
    # 这样杯子落在横图偏右的地方
    W, H = im.size
    w = min(int(round(min(W, H) * z)), W)
    h = min(int(round(w * WIDE_SIZE[1] / float(WIDE_SIZE[0]))), H)
    x0 = int(round(clamp(cx * W - w / 2.0 - ax * w, 0, W - w)))
    y0 = int(round(clamp(cy * H - h / 2.0, 0, H - h)))
    return im.crop((x0, y0, x0 + w, y0 + h))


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


def grade(im):
    # 轻调:亮度拉伸 → 平均亮度往 176 靠一半(指数 0.5,亮的那种"生活照"的感觉)→ 太暗的抬到 125 以上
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


def run(keys):
    if not os.path.isdir(OUT):
        os.makedirs(OUT)
    only = set(keys) if keys else None
    report = []
    for key, (idn, cx, cy, z) in SQ.items():
        if only is not None and key not in only:
            continue
        im = Image.open(find(idn, (cx, cy, z) == (0.5, 0.5, 1.0))).convert('RGB')
        out = grade(square(im, cx, cy, z)).resize((SQ_SIZE, SQ_SIZE), Image.LANCZOS)
        dst = os.path.join(OUT, key + '.jpg')
        sz, q = save_jpg(out, dst, 82, MAX_BYTES)
        report.append((key, idn, sz, q, ImageStat.Stat(out).mean))
    for key, (idn, cx, cy, z, ax) in WIDE.items():
        if only is not None and key not in only:
            continue
        im = Image.open(find(idn, False)).convert('RGB')
        out = grade(wide(im, cx, cy, z, ax)).resize(WIDE_SIZE, Image.LANCZOS)
        dst = os.path.join(OUT, key + '.jpg')
        sz, q = save_jpg(out, dst, 84, 150 * 1024)
        report.append((key, idn, sz, q, ImageStat.Stat(out).mean))
    for key, idn, sz, q, mean in report:
        print('%-38s %9d  %6.1fKB  q%d  RGB %3.0f %3.0f %3.0f  L=%3.0f' % (
            key, idn, sz / 1024.0, q, mean[0], mean[1], mean[2], 0.299 * mean[0] + 0.587 * mean[1] + 0.114 * mean[2]))


if __name__ == '__main__':
    run(sys.argv[1:])
