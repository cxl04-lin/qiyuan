# 从 build.py 的 SQ / WIDE 生成 manifest.json(key → 编号、评级、裁切中心、原图网址)
#   py -3 -I tools/manifest.py
import os, sys, json, io
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build

R = build.R
P = 'https://www.pexels.com/photo/'

# key: (照片页网址, 评级, 一句话中文描述)
META = {
    # 养气血
    'tea_hongzao_gouqi': (P + 'top-view-of-a-cup-of-tea-and-dried-dates-20632734', 'close', '红花纹瓷杯深红茶,姜黄绸布上摆着一颗干红枣;红枣对得上,没有枸杞'),
    'tea_guiyuan_hongzao': (P + 'top-view-of-a-cup-of-tea-and-dried-dates-20632751', 'close', '俯拍白瓷杯深红茶,旁边一小碗和几颗干红枣;红枣对得上,没有桂圆'),
    'tea_huangqi_hongzao': (P + 'apple-and-quince-tea-with-slices-on-checkered-cloth-40380323', 'close', '俯拍白瓷杯,茶里泡着苹果片,周围苹果和榅桲,格子布'),
    'tea_dangshen_hongzao': (P + 'glass-teapot-and-cup-with-herbal-tea-and-spices-38958415', 'close', '玻璃杯红琥珀茶 + 玻璃壶,旁边肉桂棒和八角'),
    'tea_sangshen_gouqi': (P + 'a-glass-of-cranberry-juice-with-rosemary-5742744', 'close', '玻璃杯蔓越莓热饮 + 一枝迷迭香,亚麻布;红果子像桑椹枸杞的色'),
    'tea_hongzao_shengjiang': (P + 'warm-honey-ginger-tea-with-honey-jar-34928356', 'close', '玻璃杯琥珀姜茶 + 蜂蜜罐、蜂蜜搅棒、鲜姜;生姜对得上'),
    'tea_o_huangqi_jupi': (P + 'cup-of-tea-with-lemon-4466915', 'close', '俯拍白瓷杯琥珀茶,茶里泡着干柠檬片;干柑橘片像橘皮'),
    'tea_o_lianzi_baihe_zao': (P + 'petals-in-tea-glass-17250503', 'close', '俯拍玻璃杯琥珀茶,漂着几朵粉白小花,白底'),
    'need_qixue': (P + 'elegant-herbal-tea-in-glass-cup-with-floral-decor-29632044', 'close', '竖纹玻璃杯红棕茶 + 散落的红花瓣,白纱布(竖纹杯系列第 1 张)'),
    # 解疲累
    'tea_huangjing': (P + 'elegant-cup-of-tea-in-morning-light-scene-33489602', 'generic', '碎花瓷杯琥珀茶,晨光斜照在亚麻布上'),
    'tea_xiyangshen_gouqi': (P + 'refreshing-basil-herbal-tea-in-glass-cup-35240989', 'generic', '玻璃杯浅黄绿茶 + 几片绿叶,白底'),
    'tea_dangshen_maidong': (P + 'clear-glass-teapot-set-1362537', 'generic', '玻璃壶 + 玻璃杯浅黄茶,旁边一小盆绿植'),
    'tea_lingzhi_hongzao': (P + 'cozy-morning-tea-with-flowers-and-sunlight-30216010', 'generic', '琥珀色玻璃杯茶放在奶白针织毯上,旁边一瓶小花'),
    'tea_huangqi_gouqi': (P + 'photograph-of-tea-being-poured-into-a-ceramic-cup-7470519', 'generic', '花瓷杯里正倒入带花瓣的茶,米色布'),
    'tea_heye_shanzha': (P + 'ceramic-teapot-with-berries-in-it-and-two-cups-14518597', 'close', '俯拍薄荷绿茶壶 + 两个青瓷杯,壶里和旁边有树莓;绿叶 + 红果子'),
    'tea_bohe_lvcha': (P + 'refreshing-herbal-tea-infusion-in-glass-mug-37454564', 'exact', '俯拍玻璃杯绿茶,里面是薄荷叶和柠檬草'),
    'need_pilao': (P + '34928358', 'close', '玻璃杯琥珀茶 + 蜂蜜搅棒、蜂蜜罐、鲜姜,白底(姜蜜系列第 2 张)'),
    # 眼睛亮
    'tea_gouqi_juhua': (P + 'glass-cup-with-floral-tea-on-white-background-38229262', 'close', '玻璃杯浅黄茶 + 玻璃碟,旁边几朵金黄菊花似的黄花,白底'),
    'tea_o_sangye_juhua': (P + 'elegant-herbal-tea-with-yellow-flowers-38323811', 'close', '俯拍玻璃杯浅茶,漂着一朵黄花,旁边两朵金黄菊花(和上一张同组第 2 张)'),
    'tea_o_gouqi_juhua_jueming': (P + 'cup-of-tea-with-chamomiles-17125156', 'close', '俯拍白瓷杯,茶里漂着几朵白菊似的小雏菊,白纱布'),
    'tea_juemingzi': (P + 'glass-teapot-with-fresh-tea-8329930', 'generic', '玻璃壶金黄茶,里面一朵花茶,浅木底'),
    'need_yanmu': (P + 'chrysanthemum-tea-with-flowers-in-a-basket-29632070', 'close', '竖纹玻璃杯浅黄茶放在藤篮里,周围一圈黄菊花(竖纹杯系列第 2 张)'),
    # 脾胃好
    'tea_jupi_puer': (P + 'clear-glass-cup-with-red-liquid-3522560', 'close', '玻璃杯深红普洱色茶 + 一片干血橙,周围干苹果圈、肉桂、八角'),
    'tea_o_shanzha_juhua_jueming': (P + 'refreshing-hibiscus-tea-with-vibrant-red-flowers-38278291', 'close', '玻璃杯红琥珀茶 + 几朵红花和花瓣,白底'),
    'tea_o_jianpi_yin': (P + 'tea-with-lemon-and-fresh-apples-on-wooden-table-33934671', 'close', '豹纹瓷杯柠檬茶的杯口特写(裁成特写是为了避开木托盘右下角刻着的商标;原图里旁边还有柿子和苹果)'),
    'tea_o_shanyao_fuling': (P + 'close-up-shot-of-a-cup-of-tea-6690220', 'generic', '米色马克杯琥珀茶 + 同色碟,白色针织毯'),
    'tea_o_shanzha_jupi': (P + 'delicious-hot-tea-with-lemon-5946754', 'close', '俯拍白瓷杯红琥珀茶 + 一片柠檬,碎花碟;柑橘片像橘皮'),
    'tea_fuling_shanyao': (P + 'white-ceramic-tea-cup-on-white-ceramic-saucer-6154065', 'generic', '白瓷杯 + 白瓷碟盛着茶,旁边水晶杯,浅色桌布'),
    'tea_jupi_shengjiang': (P + 'cup-of-ginger-tea-with-cinnamon-sticks-6962419', 'close', '俯拍灰蓝瓷杯,茶里插着肉桂棒,旁边鲜姜和肉桂;生姜对得上'),
    'tea_shanzha_maiya': (P + 'tea-and-flower-bouquet-19826004', 'generic', '俯拍玻璃杯琥珀茶 + 一朵白花,上方一束白色小花(和桂圆莲子茶同组第 2 张)'),
    'tea_lianzi_qianshi': (P + 'photo-of-glasses-with-green-tea-11551852', 'generic', '玻璃壶 + 两只小玻璃杯淡茶,编织托盘,大理石白底'),
    'need_wei': (P + 'cup-of-tea-beside-a-ginger-6962415', 'close', '俯拍木托盘:一杯茶 + 鲜姜片和肉桂棒,浅蓝灰底'),
    # 睡得稳
    'tea_suanzaoren_baihe': (P + 'a-cup-of-tea-with-flowers-9184612', 'close', '几何纹瓷杯,茶里漂着洋甘菊,藕粉色亚麻布'),
    'tea_guiyuan_lianzi': (P + '19826009', 'close', '玻璃杯琥珀茶 + 几朵白花,玻璃碟,白底'),
    'tea_baihe_lianzi': (P + 'green-tea-with-blooming-chrysanthemum-near-eucalyptus-on-table-6913383', 'close', '珐琅杯茶里一朵白雏菊,编织杯垫,旁边尤加利'),
    'tea_o_longyan_suanzaoren_qianshi': (P + 'top-view-of-a-cup-of-tea-6691484', 'generic', '俯拍琥珀茶杯放在木板上,条纹针织毯'),
    'need_shuimian': (P + 'a-bouquet-of-lavender-flowers-beside-a-cup-of-tea-14127817', 'close', '俯拍玻璃杯深琥珀茶 + 一束薰衣草,米粉色底'),
    # 嗓子润
    'tea_luohanguo': (P + 'close-up-shot-of-a-cup-of-tea-on-a-saucer-5774650', 'generic', '白瓷杯琥珀茶 + 碎花碟和银勺,浅木桌上'),
    'tea_pangdahai': (P + 'double-walled-glass-cup-with-green-tea-on-wicker-surface-29050880', 'generic', '双层玻璃杯淡黄绿茶,编织垫,后面一罐蜂蜜'),
    'tea_fengmi_ningmeng': (P + 'honey-in-a-jar-on-a-table-18581551', 'exact', '玻璃杯蜂蜜柠檬茶(柠檬片)+ 玻璃碟上的蜂蜜搅棒,后面两罐蜂蜜'),
    'tea_yuzhu_maidong': (P + 'herbal-tea-in-glass-cup-with-rosemary-38348894', 'generic', '玻璃杯浅茶 + 一枝迷迭香,白底'),
    'tea_jinyinhua': (P + '30686038', 'generic', '碎花瓷杯淡茶 + 碎花瓷壶,木托盘上摆着草莓,户外阳光'),
    'tea_juhua_jinyinhua': (P + 'cup-of-aromatic-jasmine-tea-served-on-table-in-garden-7138780', 'close', '玻璃杯琥珀茶 + 几朵白色茉莉,浅木桌,冒着热气'),
    'tea_shihu_maidong': (P + 'moringa-herbal-tea-in-glass-cup-with-leaves-38343375', 'close', '玻璃杯淡茶里泡着绿叶,白底'),
    'tea_baihe_xueli': (P + 'flat-lay-of-tea-with-lemon-and-nuts-on-bamboo-tray-37863108', 'generic', '俯拍竹托盘:一杯柠檬茶 + 核桃、蓝莓、百里香,浅灰底'),
    'tea_wumei': (P + 'teacup-with-tea-905485', 'close', '玻璃杯深红热茶冒着热气,编织垫;乌梅色'),
    'tea_o_jinyinhua_heye': (P + 'aesthetic-flat-lay-of-herbal-tea-with-leaves-32563087', 'close', '俯拍小玻璃杯薄荷茶 + 白瓷壶,旁边一大把绿叶'),
    'need_hou': (P + '36873287', 'close', '玻璃杯淡柠檬茶 + 切开的柠檬和姜,白色桌面'),
    # 心情好
    'tea_meigui': (P + 'minimalistic-herbal-tea-with-purple-flowers-37649546', 'close', '俯拍玻璃杯粉红茶 + 几颗玫瑰花苞似的粉紫小球花,白底'),
    'tea_foshou': (P + 'elegant-tea-set-with-lemon-slice-on-white-linen-34835062', 'close', '灰绿瓷杯淡茶 + 一片柠檬,后面同款瓷壶,白色亚麻布;柑橘对得上'),
    'need_xinqing': (P + 'glass-mug-of-herbal-tea-near-teapot-5389404', 'close', '玻璃壶 + 玻璃杯粉红花茶,白底'),
    # 总卡
    'need_all': (P + 'elegant-floral-herbal-tea-in-china-cup-34967514', 'close', '俯拍青花瓷杯琥珀茶 + 几枝粉白小花,碎花桌布'),
}
WIDE_NOTE = {
    'season_chun': '春 · 枸杞菊花茶 38229262 的横版:杯子在上半部正中(纵向 20%~60%),整只落在轮播露出的横带里,右下角是黄花',
    'season_xia': '夏 · 金银花茶 30686038 的横版:杯子在右上(纵向 21%~55%),整只落在横带里,左边瓷壶、下面草莓',
    'season_qiu': '秋 · 百合雪梨水 37863108 的横版:杯子在右上(纵向 27%~55%),整只落在横带里,左边核桃蓝莓',
    'season_dong': '冬 · 桂圆红枣茶 20632751 的横版:杯子在画面正中(纵向 28%~65%),整只落在横带里,左边红枣和姜黄绸布',
}


def run():
    assert set(META) == set(build.SQ), (set(META) ^ set(build.SQ))
    man = {}
    for key, (idn, cx, cy, z) in build.SQ.items():
        url, rating, note = META[key]
        assert url.rstrip('/').endswith(str(idn)), (key, url)
        man[key] = {
            'id': idn,
            'url': url,
            'src': 'https://images.pexels.com/photos/%d/pexels-photo-%d.jpeg?auto=compress&cs=tinysrgb&w=1400' % (idn, idn),
            'rating': rating,
            'note': note,
            'file': 'final/%s.jpg' % key,
            'size': [576, 576],
            'crop': {'cx': round(cx, 3), 'cy': round(cy, 3), 'zoom': z},
        }
    for key, (idn, top) in build.WIDE.items():
        url, rating, note = META[{'season_chun': 'tea_gouqi_juhua', 'season_xia': 'tea_jinyinhua', 'season_qiu': 'tea_baihe_xueli', 'season_dong': 'tea_guiyuan_hongzao'}[key]]
        man[key] = {
            'id': idn,
            'url': url,
            'src': 'https://images.pexels.com/photos/%d/pexels-photo-%d.jpeg?auto=compress&cs=tinysrgb&w=1400' % (idn, idn),
            'rating': rating,
            'note': WIDE_NOTE[key] + '(和对应那款茶的方图是同一张照片)',
            'file': 'final/%s.jpg' % key,
            'size': [960, 640],
            'crop': {'top': top},
        }
    out = os.path.join(R, 'manifest.json')
    with io.open(out, 'w', encoding='utf-8') as f:
        json.dump(man, f, ensure_ascii=False, indent=1)
    ids = [m['id'] for k, m in man.items() if not k.startswith('season_')]
    from collections import Counter
    dup = [i for i, c in Counter(ids).items() if c > 1]
    ratings = Counter(m['rating'] for k, m in man.items() if not k.startswith('season_'))
    print('manifest:', out, len(man), 'keys; squares', len(ids), 'distinct', len(set(ids)), 'dups', dup, dict(ratings))


if __name__ == '__main__':
    run()
