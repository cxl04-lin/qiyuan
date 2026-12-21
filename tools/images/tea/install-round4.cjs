// 把第四版养生配图(care-photos/round4/final/,后台挑好、已经裁切 + 统一调色过的 576 方图 / 960×640 横图)装进工程。
//   node care-photos/install-round4.cjs          final/ 里有的 key 覆盖工程里同名的那张;没有的 key 保持工程里现在的图
//   node care-photos/install-round4.cjs --dry    只打印会覆盖哪些,不动文件
// 背景:2026-12-18 晚用户对茶图的四轮意见 —— ① 画的不行要实拍 ② 第一批实拍太花色要统一 ③ 另一个会话为统一换成同一个玻璃杯
// (unify.py) ④ 用户又说"太过一致了 还是好难看"。第四版 = 同一色调、但杯子 / 角度 / 摆法各不相同的一套。
// 注意:unify.py 和 install-photos.cjs 都会把它们自己那套图写进工程,跑完它们之后要再跑一遍本脚本,否则第四版被覆盖。
'use strict';
const fs = require('fs');
const path = require('path');
const HERE = __dirname;
const SRC = path.join(HERE, 'round4', 'final');
const MEDIA = path.join(HERE, '..', '..', '..', 'entry', 'src', 'main', 'resources', 'base', 'media');
const BACKUP = path.join(HERE, 'round3-backup');
const dry = process.argv.includes('--dry');
if (!fs.existsSync(SRC)) {
  console.log('没有 ' + SRC + ':后台还没挑好');
  process.exit(0);
}
const files = fs.readdirSync(SRC).filter((f) => /\.jpe?g$/i.test(f)).sort();
let total = 0, copied = 0, skipped = [];
for (const f of files) {
  const src = path.join(SRC, f);
  const dst = path.join(MEDIA, f);
  const size = fs.statSync(src).size;
  if (size < 5000) {
    skipped.push(f + '(太小 ' + size + ' 字节,像是没下下来)');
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
console.log((dry ? '[预演] ' : '') + '第四版 ' + files.length + ' 张(茶 ' + kinds.tea + ' / 茶类 ' + kinds.need + ' / 季节 ' + kinds.season +
  (kinds.other ? ' / 其它 ' + kinds.other : '') + '),共 ' + (total / 1024 / 1024).toFixed(2) + 'MB' +
  (dry ? '' : ';已装进工程 ' + copied + ' 张,被覆盖的旧图留底在 ' + BACKUP));
// 工程里有多少款茶还没被第四版覆盖
const have = new Set(files.map((f) => f.replace(/\.jpg$/i, '')));
const missing = fs.readdirSync(MEDIA).filter((f) => /^tea_.*\.jpg$/i.test(f) && !have.has(f.replace(/\.jpg$/i, '')));
if (missing.length > 0) {
  console.log('还没换的茶(' + missing.length + ' 款,仍是上一版的图):' + missing.map((f) => f.replace(/^tea_/, '').replace(/\.jpg$/i, '')).join('、'));
}
if (skipped.length > 0) {
  console.log('跳过:' + skipped.join(';'));
}
