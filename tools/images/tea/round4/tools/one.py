# usage: py -3 one.py <out.jpg> <id>   -> 单张原图放大 + 0.1 网格(带刻度), 用来精确量杯子位置
import os, sys
from PIL import Image, ImageDraw, ImageFont
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
out, idn = sys.argv[1], sys.argv[2]
im = Image.open(os.path.join(R, 'tea-orig', idn + '.jpg')).convert('RGB')
W0, H0 = im.size
K = 1100.0 / max(im.size)
im = im.resize((int(round(im.width * K)), int(round(im.height * K))), Image.LANCZOS)
W, H = im.size
pad = 46
sheet = Image.new('RGB', (W + pad + 10, H + pad + 10), (28, 34, 48))
sheet.paste(im, (pad, pad))
d = ImageDraw.Draw(sheet)
font = ImageFont.truetype('C:/Windows/Fonts/arialbd.ttf', 15)
for i in range(0, 21):
    f = i / 20.0
    col = (255, 255, 0) if i % 2 == 0 else (255, 255, 255)
    x = pad + W * f; y = pad + H * f
    if i % 2 == 0:
        d.line((x, pad, x, pad + H), fill=col, width=1)
        d.line((pad, y, pad + W, y), fill=col, width=1)
        d.text((x - 8, 24), '%d' % (i // 2), fill=(255, 255, 0), font=font)
        d.text((8, y - 8), '%.2f' % f, fill=(255, 255, 0), font=font)
        d.text((pad + W + 4, y - 8), '%.2f' % f, fill=(255, 255, 0), font=font)
    else:
        d.line((x, pad, x, pad + H), fill=(255, 255, 255), width=1)
        d.line((pad, y, pad + W, y), fill=(255, 255, 255), width=1)
d.text((pad, 4), '%s  %dx%d' % (idn, W0, H0), fill=(255, 255, 255), font=font)
sheet.save(os.path.join(R, '_view', out), quality=90)
print(sheet.size)
