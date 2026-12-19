// 把 CareDB.ets 里的茶饮清单导出来(编号 / 名字 / 茶类 / 材料),给找配图用
// 用法:node zc-tea-catalog.cjs   → 同目录 zc-teas.txt
const fs = require('fs');
const path = require('path');
const src = 'D:/www/com/yian/entry/src/main/ets/common/CareDB.ets';
const s = fs.readFileSync(src, 'utf8');

const needs = {};
for (const m of s.matchAll(/\{ id: '([a-z]+)', name: '([^']+)', sub: '([^']+)'/g)) {
  needs[m[1]] = m[2];
}
const herbs = {};
for (const m of s.matchAll(/\{ id: '([a-z0-9]+)', name: '([^']+)', alias:/g)) {
  herbs[m[1]] = m[2];
}
const teas = [];
const head = /[TN]\('([a-z0-9_]+)', '([^']+)', '([a-z]+)', '([a-z]*)'/g;
let m;
while ((m = head.exec(s)) !== null) {
  const seg = s.slice(m.index, m.index + 1200);
  const pEnd = seg.indexOf('], ');
  const parts = [...seg.slice(0, pEnd).matchAll(/herb: '([a-z0-9]+)'/g)].map((x) => herbs[x[1]] || x[1]);
  teas.push({ id: m[1], name: m[2], need: m[3], need2: m[4], parts });
}
const byNeed = {};
for (const t of teas) {
  (byNeed[t.need] = byNeed[t.need] || []).push(t.id);
}
const lines = [];
for (const k of Object.keys(needs)) {
  lines.push(`【${needs[k]} ${k}】 ${byNeed[k].length} 款`);
  for (const t of teas.filter((x) => x.need === k)) {
    lines.push(`  ${t.id} | ${t.name} | ${t.parts.join('、')}`);
  }
}
lines.push('', `共 ${teas.length} 款`);
fs.writeFileSync(path.join(__dirname, 'zc-teas.txt'), lines.join('\n') + '\n', 'utf8');
console.log('teas', teas.length, 'needs', Object.keys(needs).length, 'herbs', Object.keys(herbs).length);
