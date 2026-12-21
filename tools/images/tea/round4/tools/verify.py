# 最终自检:final/ 的数量 / 尺寸 / 体积 / 原图是否齐全,manifest.json 和 build.py 是否一致,候选索引统计
#   py -3 -I tools/verify.py
# 只读,不写任何文件。
import os, sys, json, re
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from collections import Counter
from PIL import Image, ImageStat
import build

R = build.R
man = json.load(open(os.path.join(R, 'manifest.json'), encoding='utf-8'))
bad = []
if set(man) != set(build.SQ) | set(build.WIDE):
    bad.append(('manifest', 'keys differ from build.py', sorted(set(man) ^ (set(build.SQ) | set(build.WIDE)))))

files = sorted(f for f in os.listdir(os.path.join(R, 'final')) if f.lower().endswith('.jpg'))
expect = sorted(k + '.jpg' for k in set(build.SQ) | set(build.WIDE))
if files != expect:
    bad.append(('final/', 'file list differs from build.py', sorted(set(files) ^ set(expect))))

lums, sq_sizes, wide_sizes = [], [], []
for key in sorted(man):
    m = man[key]
    p = os.path.join(R, m['file'])
    if not os.path.isfile(p):
        bad.append((key, 'no file')); continue
    im = Image.open(p)
    if list(im.size) != m['size']:
        bad.append((key, 'size', im.size))
    sq = key in build.SQ
    want = [576, 576] if sq else [960, 640]
    if list(im.size) != want:
        bad.append((key, 'size not as spec', im.size))
    lim = build.MAX_BYTES if sq else 150 * 1024
    sz = os.path.getsize(p)
    (sq_sizes if sq else wide_sizes).append((sz / 1024.0, key))
    if sz > lim:
        bad.append((key, 'bytes', sz))
    idn = m['id']
    if not os.path.isfile(os.path.join(R, 'tea-orig', '%d.jpg' % idn)):
        bad.append((key, 'no original', idn))
    if not m['url'].rstrip('/').endswith(str(idn)):
        bad.append((key, 'url does not end with id', m['url']))
    if ('%d' % idn) not in m['src']:
        bad.append((key, 'src does not contain id', m['src']))
    src = build.SQ.get(key) or build.WIDE.get(key)
    if src[0] != idn:
        bad.append((key, 'build.py id differs', src[0]))
    if sq:
        cx, cy, z = src[1:]
        if (m['crop']['cx'], m['crop']['cy'], m['crop']['zoom']) != (round(cx, 3), round(cy, 3), z):
            bad.append((key, 'crop differs from build.py', m['crop']))
        mean = ImageStat.Stat(im.convert('L')).mean[0]
        lums.append((mean, key))
    else:
        if m['crop']['top'] != src[1]:
            bad.append((key, 'crop top differs from build.py', m['crop']))

sq_ids = [m['id'] for k, m in man.items() if k in build.SQ]
wide_ids = [m['id'] for k, m in man.items() if k in build.WIDE]
dups = [i for i, c in Counter(sq_ids).items() if c > 1]
if dups:
    bad.append(('squares', 'same photo used twice', dups))
ratings = Counter(m['rating'] for k, m in man.items() if k in build.SQ)

# 每张方图的原图里,裁切后杯子所在位置粗查:输出平均亮度最低 / 最高的几张,方便人工再看
lums.sort()
in_range = sum(1 for v, _ in lums if 155 <= v <= 185)

print('final/: %d 个文件  tea_* %d  need_* %d  season_* %d' % (
    len(files), sum(f.startswith('tea_') for f in files), sum(f.startswith('need_') for f in files),
    sum(f.startswith('season_') for f in files)))
print('manifest: %d 个 key = %d 方图 + %d 横图' % (len(man), len(sq_ids), len(wide_ids)))
print('方图: %d 张,%d 个不同编号,重复 %s' % (len(sq_ids), len(set(sq_ids)), dups))
print('评级: %s' % dict(ratings))
print('generic(%d): %s' % (ratings['generic'], ', '.join(sorted(k for k in man if k in build.SQ and man[k]['rating'] == 'generic'))))
print('exact(%d): %s' % (ratings['exact'], ', '.join(sorted(k for k in man if k in build.SQ and man[k]['rating'] == 'exact'))))
sq_sizes.sort(); wide_sizes.sort()
print('方图体积: %.1f ~ %.1f KB (上限 %d KB);最大的 3 张: %s' % (
    sq_sizes[0][0], sq_sizes[-1][0], build.MAX_BYTES // 1024,
    ', '.join('%s %.1f' % (k, s) for s, k in sq_sizes[-3:])))
print('横图体积(上限 150 KB): %s' % ', '.join('%s %.1f' % (k, s) for s, k in wide_sizes))
print('方图平均亮度: %.0f ~ %.0f,155~185 之间 %d / %d 张' % (lums[0][0], lums[-1][0], in_range, len(lums)))
print('  最暗 5 张: %s' % ', '.join('%s %.0f' % (k, v) for v, k in lums[:5]))
print('  最亮 3 张: %s' % ', '.join('%s %.0f' % (k, v) for v, k in lums[-3:]))

# 候选索引
idx = os.path.join(R, 'tea-cand', 'index.md')
rows = []
for line in open(idx, encoding='utf-8-sig'):
    mm = re.match(r'^(\d+) \| ([^|]+?) \| (.*)$', line.rstrip('\r\n'))
    if mm:
        rows.append(mm.groups())
cand = set(f[:-4] for f in os.listdir(os.path.join(R, 'tea-cand')) if f.lower().endswith('.jpg'))
rej = set(f[:-4] for f in os.listdir(os.path.join(R, '_view', 'rej')) if f.lower().endswith('.jpg'))
orig = set(f[:-4] for f in os.listdir(os.path.join(R, 'tea-orig')) if f.lower().endswith('.jpg'))
idx_ids = set(r[0] for r in rows)
print('候选索引: %d 个编号,%d 个搜索词;tea-cand/ %d 张,_view/rej/ %d 张,tea-orig/ %d 张' % (
    len(rows), len(set(r[1] for r in rows)), len(cand), len(rej), len(orig)))
print('  索引里但没有小图的: %s' % sorted(idx_ids - cand - rej))
print('  有小图但不在索引里的: %s' % sorted((cand | rej) - idx_ids))
print('  最终用的编号不在索引里的: %s' % sorted(set(str(i) for i in sq_ids) - idx_ids))
print('  最终用的编号在 rej/ 里也有小图的: %s' % sorted(set(str(i) for i in sq_ids) & rej))
print('问题: %s' % (bad if bad else '无'))
