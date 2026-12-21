# 四季横图自检:每张左边是整张 960x640(青框 = 轮播实际露出的 960x384 那一条,黑色半透明 = 文字占的最下面三成),右边就是露出来的那一条
import os
from PIL import Image, ImageDraw, ImageFont
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
keys = ['season_chun', 'season_xia', 'season_qiu', 'season_dong']
font = ImageFont.truetype('C:/Windows/Fonts/arialbd.ttf', 15)
W, H = 580, 387
BH = W * 384 // 960
block = H + 34 + BH + 14
sheet = Image.new('RGB', (2 * (W + 8) + 8, 2 * block + 8), (28, 34, 48))
d = ImageDraw.Draw(sheet)
for i, k in enumerate(keys):
    im = Image.open(os.path.join(R, 'final', k + '.jpg')).convert('RGB')
    full = im.resize((W, H), Image.LANCZOS)
    x0 = 8 + (i % 2) * (W + 8); y0 = 8 + (i // 2) * block
    ov = Image.new('RGBA', full.size, (0, 0, 0, 0)); od = ImageDraw.Draw(ov)
    od.rectangle((0, H * 0.2, W, H * 0.8), outline=(0, 255, 255, 255), width=3)
    od.rectangle((0, H * 0.7, W, H), fill=(0, 0, 0, 110))
    full.paste(ov, (0, 0), ov)
    sheet.paste(full, (x0, y0))
    band = im.crop((0, 128, 960, 512)).resize((W, BH), Image.LANCZOS)
    sheet.paste(band, (x0, y0 + H + 34))
    d.text((x0 + 4, y0 + H + 6), k + '  top: full 960x640 (cyan = the strip the carousel keeps)', fill=(255, 255, 255), font=font)
    d.text((x0 + 4, y0 + H + 20), 'bottom: that strip, 960x384', fill=(200, 200, 200), font=font)
sheet.save(os.path.join(R, '_view', 'seasons_check.jpg'), quality=88)
print(sheet.size)
