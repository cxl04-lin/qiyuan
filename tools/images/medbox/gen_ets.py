# 把 shot/manifest.json 里的 36 张图和"药名留白"位置写进工程里的 common/MedPics.ets(SHOTS / LABELS 两个数组)。
# 用法: py -3 -I gen_ets.py     (先跑 boxshot.py 出图)
import json, io, os, re
HERE = os.path.dirname(os.path.abspath(__file__))
ETS = os.path.join(HERE, '..', '..', '..', 'entry', 'src', 'main', 'ets', 'common', 'MedPics.ets')   # 从这个文件往上三层是工程根
man = json.load(open(os.path.join(HERE, 'shot', 'manifest.json'), encoding='utf-8'))
assert len(man) == 36, len(man)
res = ["$r('app.media.%s')" % x['file'][:-4] for x in man]
lab = ['[%.4f, %.4f, %.4f, %.4f]' % tuple(x['label']) for x in man]
def rows(ls, per, ind):
    out = []
    for i in range(0, len(ls), per):
        out.append(ind + ', '.join(ls[i:i+per]) + (',' if i + per < len(ls) else ''))
    return '\n'.join(out)
d = io.open(ETS, 'rb').read().decode('utf-8')
d, n1 = re.subn(r'(static readonly SHOTS: Resource\[\] = \[\n).*?(\n  \];)', lambda m: m.group(1) + rows(res, 3, '    ') + m.group(2), d, flags=re.S)
d, n2 = re.subn(r'(static readonly LABELS: number\[\]\[\] = \[\n).*?(\n  \];)', lambda m: m.group(1) + rows(lab, 3, '    ') + m.group(2), d, flags=re.S)
assert n1 == 1 and n2 == 1, (n1, n2)
io.open(ETS, 'wb').write(d.encode('utf-8'))
print('MedPics.ets 已更新:', man[0]['label'], man[1]['label'], man[20]['label'])
