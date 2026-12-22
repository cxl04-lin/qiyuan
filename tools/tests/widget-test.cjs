// 这一份是从开发工作目录同步来的副本,由 tools/sync-tests.cjs 生成;路径按 tests/_proj.cjs 自己找。
// 用法: node tools/tests/widget-test.cjs
// 今日养生茶桌面卡片的数据用例(电脑上跑,不开手机):卡片进程里那段逻辑 = CareDB.pickToday(季节, 'elder', 日期, teaAsk)
// 查:每天都推得出一款 / 四季都有得换 / 要避开的不会出现 / 当天都要避开时是 null(卡片有兜底) /
//     推出来的茶在宽卡(约 182vp 宽)和方卡(约 130vp 宽)里文字放不放得下 / 用到的图文件都在工程里
'use strict';
const fs = require('fs');
const path = require('path');
const ts = require(require('./_proj.cjs').typescript());
global.$r = (n) => n;
const ROOT = (require('./_proj.cjs').root() + '/entry/src/main');
function load(rel, stubs) {
  const src = fs.readFileSync(path.join(ROOT, 'ets', rel), 'utf8');
  const out = ts.transpileModule(src, { compilerOptions: { target: ts.ScriptTarget.ES2020, module: ts.ModuleKind.CommonJS } });
  const mod = { exports: {} };
  new Function('require', 'exports', 'module', out.outputText)((name) => {
    if (stubs && stubs[name]) return stubs[name];
    throw new Error(rel + ' 引了 ' + name + '(卡片进程里只能引纯数据模块)');
  }, mod.exports, mod);
  return mod.exports;
}
const CarePicsMod = load('common/CarePics.ets');
const CareDBmod = load('common/CareDB.ets', { './CarePics': CarePicsMod });
const { CareDB } = CareDBmod;
const { CarePics } = CarePicsMod;

let pass = 0, fail = 0;
const ok = (c, n) => { if (c) pass++; else { fail++; console.log('  ✗ ' + n); } };

const all = CareDB.teas ? CareDB.teas() : (CareDB.all ? CareDB.all() : null);
ok(Array.isArray(all) && all.length >= 40, '拿到全部茶饮(' + (all ? all.length : 0) + ' 款)');

// 1. 每一天、每个季节都推得出一款;四季换着来
const seenBySeason = {};
for (let m = 1; m <= 12; m++) {
  const season = CareDB.seasonNow(m);
  for (let d = 0; d < 60; d++) {
    const t = CareDB.pickToday(season, 'elder', d, []);
    ok(t !== null, `${season} 第 ${d} 天推得出茶`);
    if (t !== null) {
      seenBySeason[season] = seenBySeason[season] || new Set();
      seenBySeason[season].add(t.id);
      ok(t.id !== '', '茶的编号不是空的');
    }
  }
}
ok(Object.keys(seenBySeason).length === 4, '四季都有得推(' + Object.keys(seenBySeason).join('/') + ')');
for (const s of Object.keys(seenBySeason)) {
  ok(seenBySeason[s].size >= 3, `${seasonName(s)} 60 天里至少换 3 款(实际 ${seenBySeason[s].size} 款)`);
}
function seasonName(s) { return s; }

// 2. 同一天、同样要避开的 → 推出来的是同一款(App 和卡片一致);要避开的不会出现
for (let d = 0; d < 30; d++) {
  const season = CareDB.seasonNow(new Date().getMonth() + 1);
  const a = CareDB.pickToday(season, 'elder', d, []);
  const b = CareDB.pickToday(season, 'elder', d, []);
  ok(a !== null && b !== null && a.id === b.id, '同一天两次算出来是同一款');
  const pool = all.filter((t) => CareDB.inSeason(t, season) && CareDB.forAudience(t, 'elder'));
  if (pool.length >= 2 && a !== null) {
    const c = CareDB.pickToday(season, 'elder', d, [a.id]);
    ok(c !== null && c.id !== a.id, '把当天那款列进要避开的以后换成别的');
  }
}

// 3. 当季的都列进要避开 → null(卡片显示"今天先喝温开水")
{
  const season = CareDB.seasonNow(new Date().getMonth() + 1);
  const pool = all.filter((t) => CareDB.inSeason(t, season) && CareDB.forAudience(t, 'elder'));
  ok(CareDB.pickToday(season, 'elder', 3, pool.map((t) => t.id)) === null, '全都要避开时是 null');
}

// 4. 文字长度:宽卡文字列约 182vp,方卡约 130vp
let maxName = 0, maxEffect = 0, maxParts = 0; const longOnes = [];
for (const t of all) {
  const n = t.name.length, e = t.effect.length, p = CareDB.partsText(t, true).length;
  maxName = Math.max(maxName, n); maxEffect = Math.max(maxEffect, e); maxParts = Math.max(maxParts, p);
  // 方卡:茶名 20 号字,最 小 15 → 130 / 15 ≈ 8 个字;功效 11 号字两行 → 约 23 个字
  if (n > 8) longOnes.push(t.name + '(名字 ' + n + ' 字)');
  if (e > 23) longOnes.push(t.name + ' 的功效 ' + e + ' 字:"' + t.effect + '"');
  ok(n <= 8, t.name + ':名字 ' + n + ' 字,方卡里放得下(≤8)');
  ok(e <= 23, t.name + ':功效 ' + e + ' 字,方卡两行放得下(≤23)');
  ok(p <= 49, t.name + ':材料 ' + p + ' 字,宽卡三行放得下(≤49)');
}
console.log('最长的:名字 ' + maxName + ' 字,功效 ' + maxEffect + ' 字,材料 ' + maxParts + ' 字');

// 5. 图:每款茶的图、茶类图、兜底图都在工程里
const media = path.join(ROOT, 'resources/base/media');
let missing = 0;
for (const t of all) {
  const r = CarePics.tea(t.id);
  const name = String(r).replace(/^app\.media\./, '');
  const f = [name + '.jpg', name + '.png'].some((x) => fs.existsSync(path.join(media, x)));
  if (!f) { missing++; console.log('  ✗ 没有图:' + t.id + ' → ' + r); }
}
ok(missing === 0, '每款茶的图文件都在');
for (const k of ['', 'qixue', 'pilao', 'shuimian', 'wei', 'hou', 'yanmu', 'xinqing']) {
  const r = CarePics.need(k);
  const name = String(r).replace(/^app\.media\./, '');
  ok([name + '.jpg', name + '.png'].some((x) => fs.existsSync(path.join(media, x))), '茶类图 ' + (k || 'all') + ' 在(' + name + ')');
}
ok(CareDB.dayIndexOf(new Date()) >= 0, '日期序号算得出来');

console.log(pass + ' 项通过,' + fail + ' 项失败');
process.exit(fail ? 1 : 0);
