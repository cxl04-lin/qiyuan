// 一次跑完 tools/tests 里的全部逻辑用例(不需要手机):每个用例开一个 node 进程,
// 记下退出码和它打印的最后一行(通过 / 失败多少项),最后列一张表。
// 用法: node run-tests.cjs            跑全部
//       node run-tests.cjs dose care  只跑文件名里带这几个词的
// 需要 Node.js 18 以上,以及一份 TypeScript(见 tests/_proj.cjs;没装 DevEco Studio 的话先在 tools/ 里 npm install)
'use strict';
const fs = require('fs');
const path = require('path');
const { spawnSync } = require('child_process');

const HERE = __dirname;
const words = process.argv.slice(2);
const files = fs.readdirSync(path.join(HERE, 'tests'))
  .filter((f) => f.endsWith('-test.cjs'))
  .filter((f) => words.length === 0 || words.some((w) => f.includes(w)))
  .sort();

const rows = [];
for (const f of files) {
  const t0 = Date.now();
  const r = spawnSync(process.execPath, [path.join('tests', f)], { cwd: HERE, encoding: 'utf8', timeout: 180000 });
  const out = (r.stdout || '') + (r.stderr || '');
  const lines = out.split('\n').map((s) => s.trim()).filter((s) => s.length > 0);
  // 最后一行里带数字的那一句就是结果("… 93 passed, 0 failed" / "通过 20 项，失败 0 项" / "全部通过:2098 项…")
  const last = lines.length > 0 ? lines[lines.length - 1] : '';
  rows.push({ name: f, ok: r.status === 0, last, secs: ((Date.now() - t0) / 1000).toFixed(1), out });
}

let bad = 0;
for (const r of rows) {
  if (!r.ok) { bad++; }
}
const w = Math.max(...rows.map((r) => r.name.length));
for (const r of rows) {
  console.log((r.ok ? '  通过  ' : '  失败  ') + r.name.padEnd(w) + '   ' + r.last + '   (' + r.secs + 's)');
  if (!r.ok) {
    console.log(r.out.split('\n').slice(-12).map((s) => '         ' + s).join('\n'));
  }
}
console.log('\n' + rows.length + ' 个用例文件,' + (rows.length - bad) + ' 个全过,' + bad + ' 个有失败');
process.exit(bad > 0 || rows.length === 0 ? 1 : 0);
