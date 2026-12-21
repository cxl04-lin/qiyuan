// 把 boxshot.py 出好的 36 张药盒照(medbox/shot/)装进工程 entry/src/main/resources/base/media/(同名覆盖;--dry 只打印不动文件)。
//   node tools/images/medbox/install-boxshot.cjs          装进工程;被覆盖的旧图先留底到 medbox/backup-before/
//   node tools/images/medbox/install-boxshot.cjs --dry    只看会覆盖哪些
// 装完别忘了跟着更新 MedPics.ets 里的 SHOTS / LABELS(py -3 gen_ets.py),再跑 node tools/run-tests.cjs medpics。
'use strict';
const fs = require('fs');
const path = require('path');
const HERE = __dirname;
const SRC = path.join(HERE, 'shot');
const MEDIA = path.join(HERE, '..', '..', '..', 'entry', 'src', 'main', 'resources', 'base', 'media');   // 从这个文件往上三层是工程根
const BACKUP = path.join(HERE, 'backup-before');
const dry = process.argv.includes('--dry');
if (!fs.existsSync(SRC)) {
  console.log('没有 ' + SRC + ':还没出图(先 py -3 -I boxshot.py;两张底图放 medbox/orig/,编号见 README)');
  process.exit(0);
}
const files = fs.readdirSync(SRC).filter((f) => /\.jpe?g$/i.test(f)).sort();
let copied = 0;
const skipped = [];
for (const f of files) {
  const src = path.join(SRC, f);
  const dst = path.join(MEDIA, f);
  const size = fs.statSync(src).size;
  if (size < 5000) {
    skipped.push(f + '(太小 ' + size + ' 字节,像是没出好)');
    continue;
  }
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
console.log((dry ? '[预演] ' : '') + '药盒照 ' + files.length + ' 张' + (dry ? '' : ',已装进工程 ' + copied + ' 张'));
if (skipped.length > 0) {
  console.log('跳过:' + skipped.join(';'));
}
