// 把第五版养生配图(care-photos/round5/final/,已经裁切 + 轻调色的 576 方图)装进工程。
//   node care-photos/install-round5.cjs          final/ 里有的 key 覆盖工程里同名的那张;没有的 key 保持工程里现在的图(第四版)
//   node care-photos/install-round5.cjs --dry    只打印会覆盖哪些,不动文件
// 背景:2026-12-20 用户看了第四版说"有一些茶的图片差不多 颜色也差不多 感觉没区别 显得就是一样的茶 不同名字罢了"。
// 第五版 = 只换看着差不多的 28 款 / 茶类:能看见自己材料的用材料看得见的照片(枸杞、红枣、橘皮、菊花、玫瑰、梨 + 百合、
// 灵芝片、桂圆、芡实…),Pexels 上找不到材料的就换一张颜色 / 杯型 / 底色和别的都不一样的茶杯照;调色比第四版轻,各自的色调保留。
// 被覆盖的第四版原图留底在 care-photos/round5/backup-before/。四季横图(season_*)这一版没动。
// 注意:unify.py 和 install-photos.cjs 会把它们自己那套图写进工程,别再跑;要整体回到第四版跑 node care-photos/install-round4.cjs。
'use strict';
const fs = require('fs');
const path = require('path');
const HERE = __dirname;
const SRC = path.join(HERE, 'round5', 'final');
const MEDIA = path.join(HERE, '..', '..', '..', 'entry', 'src', 'main', 'resources', 'base', 'media');
const BACKUP = path.join(HERE, 'round5', 'backup-before');
const dry = process.argv.includes('--dry');
if (!fs.existsSync(SRC)) {
  console.log('没有 ' + SRC + ':还没出图(先跑 py -3 -I care-photos/round5/tools/build.py)');
  process.exit(0);
}
const files = fs.readdirSync(SRC).filter((f) => /\.jpe?g$/i.test(f)).sort();
let total = 0, copied = 0;
const skipped = [];
for (const f of files) {
  const src = path.join(SRC, f);
  const dst = path.join(MEDIA, f);
  const size = fs.statSync(src).size;
  if (size < 5000) {
    skipped.push(f + '(太小 ' + size + ' 字节,像是没出好)');
    continue;
  }
  total += size;
  if (dry) {
    console.log((fs.existsSync(dst) ? '覆盖 ' : '新增 ') + f + '  ' + Math.round(size / 1024) + 'KB');
    continue;
  }
  if (fs.existsSync(dst) && !fs.existsSync(path.join(BACKUP, f))) {
    fs.mkdirSync(BACKUP, { recursive: true });
    fs.copyFileSync(dst, path.join(BACKUP, f));
  }
  fs.copyFileSync(src, dst);
  copied++;
}
const kinds = { tea: 0, need: 0, season: 0, other: 0 };
for (const f of files) {
  const k = f.split('_')[0].replace(/\.jpg$/i, '');
  kinds[k] = (kinds[k] || 0) + 1;
}
console.log((dry ? '[预演] ' : '') + '第五版 ' + files.length + ' 张(茶 ' + kinds.tea + ' / 茶类 ' + kinds.need + ' / 季节 ' + kinds.season +
  (kinds.other ? ' / 其它 ' + kinds.other : '') + '),共 ' + (total / 1024 / 1024).toFixed(2) + 'MB' +
  (dry ? '' : ';已装进工程 ' + copied + ' 张,被覆盖的第四版留底在 ' + BACKUP));
if (skipped.length > 0) {
  console.log('跳过:' + skipped.join(';'));
}
