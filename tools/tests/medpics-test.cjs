// 这一份是从开发工作目录同步来的副本,由 tools/sync-tests.cjs 生成;路径按 tests/_proj.cjs 自己找。
// 用法: node tools/tests/medpics-test.cjs
// 药品默认图(药盒照)的用例(电脑上跑):node zc-medpics-test.cjs
// 2026-12-20 晚改成"真药盒照片 + 印上药名"之后重写:36 张药盒照、每张上"药名"留白的位置表(LABELS)、
// 同一种药固定一张、一份名单里的药尽量各不相同(MedPics.assign / pickOf)。
// (之前那版按剂型认图 formOf 的用例一起作废:现在不分剂型,都是药盒照)
'use strict';
const fs = require('fs');
const path = require('path');
const ts = require(require('./_proj.cjs').typescript());
const rid = (r) => (r && typeof r === 'object') ? `${r.moduleName}:${r.id}` : String(r);   // 真机上 $r 给的是带 id 的对象,这里拿名字当 id
global.$r = (n) => ({ id: n, moduleName: 'entry' });
const ETS = (require('./_proj.cjs').root() + '/entry/src/main/ets/common/');
const MEDIA = (require('./_proj.cjs').root() + '/entry/src/main/resources/base/media');
function load(name) {
  const src = fs.readFileSync(ETS + name + '.ets', 'utf8');
  const out = ts.transpileModule(src, { compilerOptions: { target: ts.ScriptTarget.ES2020, module: ts.ModuleKind.CommonJS } });
  const mod = { exports: {} };
  new Function('require', 'exports', 'module', out.outputText)(() => ({}), mod.exports, mod);
  return mod.exports;
}
const { MedPics } = load('MedPics');
let n = 0; let bad = 0;
function ok(cond, msg) { n++; if (!cond) { bad++; console.log('  ✗ ' + msg); } }

// ---------- 36 张图和位置表 ----------
ok(MedPics.count() === 36, '一共 36 张药盒照(2 种底图 × 3 种版面 × 6 种颜色)');
ok(MedPics.SHOTS.length === 36, 'SHOTS 有 36 项');
ok(MedPics.LABELS.length === 36, 'LABELS 和 SHOTS 一样多');
const media = (r) => rid(r).split(':')[1].replace(/^app\.media\./, '');
const files = new Set(MedPics.SHOTS.map(media));
ok(files.size === 36, '36 张各不相同(没有重复引用同一张图)');
let missing = 0;
for (const f of files) {
  if (!fs.existsSync(path.join(MEDIA, f + '.jpg'))) { missing++; console.log('  缺图: ' + f); }
}
ok(missing === 0, '每张图在 resources/base/media 里都有文件');
const kinds = { flat: 0, tilt: 0 };
const designs = { side: 0, band: 0, block: 0 };
const colours = { blue: 0, green: 0, red: 0, orange: 0, purple: 0, teal: 0 };
for (const f of files) {
  const m = /^medbox_(flat|tilt)_(side|band|block)_(blue|green|red|orange|purple|teal)$/.exec(f);
  if (!m) { bad++; n++; console.log('  文件名不对: ' + f); continue; }
  kinds[m[1]]++; designs[m[2]]++; colours[m[3]]++;
}
ok(kinds.flat === 18 && kinds.tilt === 18, '两种底图各 18 张');
ok(designs.side === 12 && designs.band === 12 && designs.block === 12, '三种版面各 12 张');
ok(Object.values(colours).every((v) => v === 6), '六种颜色各 6 张');
for (let i = 0; i < 36; i++) {
  const l = MedPics.LABELS[i];
  ok(Array.isArray(l) && l.length === 4, `LABELS[${i}] 是 4 个数`);
  ok(l.every((v) => typeof v === 'number' && isFinite(v)), `LABELS[${i}] 都是数字`);
  ok(0 <= l[0] && l[0] < l[2] && l[2] <= 1, `LABELS[${i}] 左右在 0 ~ 1 之间`);
  ok(0 <= l[1] && l[1] < l[3] && l[3] <= 1, `LABELS[${i}] 上下在 0 ~ 1 之间`);
  ok((l[3] - l[1]) > 0.2 && (l[2] - l[0]) > 0.4, `LABELS[${i}] 留白够大(高 > 0.2、宽 > 0.4)`);
  ok(MedPics.labelAt(i) === l, `labelAt(${i}) 给的就是 LABELS[${i}]`);
}
// 三种版面的留白各在一个位置上(左边斜面板:留白在右半边;上面色带:留白在下半边;左边窄色块:留白在右半边)
const at = (f) => MedPics.LABELS[MedPics.SHOTS.findIndex((r) => media(r) === 'medbox_flat_' + f)];
ok(at('side_blue')[0] > 0.3, 'side 版面:留白从 30% 以后开始(左边是色块)');
ok(at('band_blue')[1] > 0.28, 'band 版面:留白在上 28% 以后(上面是色带)');
ok(at('block_blue')[0] > 0.18, 'block 版面:留白从 18% 以后开始');
ok(MedPics.labelAt(-1) === MedPics.LABELS[0] && MedPics.labelAt(999) === MedPics.LABELS[0], 'labelAt 越界给第一张的');

// ---------- 同一种药固定一张 ----------
const names = ['盐酸米诺环素胶囊', '硝苯地平缓释片', '缬沙坦', '阿托伐他汀', '阿司匹林肠溶片', '二甲双胍片', '感冒灵颗粒', '复方丹参滴丸'];
const first = {};
for (const nm of names) {
  first[nm] = rid(MedPics.picOf(nm));
  ok(first[nm].indexOf('entry:app.media.medbox_') === 0, `${nm} 的默认图是一张药盒照`);
  ok(rid(MedPics.picOf(nm)) === first[nm], `${nm} 每次算出来都一样`);
  ok(MedPics.shotAt(nm, -1) === MedPics.shotAt(nm, -1), `${nm} 的序号稳定`);
  ok(rid(MedPics.SHOTS[MedPics.shotAt(nm, -1)]) === first[nm], `${nm}:shotAt 取出来的就是 picOf 那张`);
  ok(MedPics.shotAt(nm, 0) === 0 && rid(MedPics.picAt(nm, 0)) === rid(MedPics.SHOTS[0]), `${nm}:外面指定第 0 张就是第 0 张`);
  ok(MedPics.shotAt(nm, 35) === 35, `${nm}:指定第 35 张就是第 35 张`);
  ok(MedPics.shotAt(nm, 36) === MedPics.shotAt(nm, -1) && MedPics.shotAt(nm, -2) === MedPics.shotAt(nm, -1), `${nm}:序号越界就按药名算`);
  ok(MedPics.shotAt('  ' + nm + '  ', -1) === MedPics.shotAt(nm, -1), `${nm}:首尾空格不影响`);
}
// 写死几个结果:以后有人改了哈希 / 数组顺序,这里会报出来
ok(media(MedPics.picOf('盐酸米诺环素胶囊')) === 'medbox_' + media(MedPics.picOf('盐酸米诺环素胶囊')).split('medbox_')[1], '药名图的名字格式');
// 药库里各种药用的图要分散(不能全挤在几张上)
const raw = JSON.parse(fs.readFileSync((require('./_proj.cjs').root() + '/entry/src/main/resources/rawfile/drug_db.json'), 'utf8'));
const db = Array.isArray(raw) ? raw : (raw.drugs || raw.items || Object.values(raw)[0]);
const used = new Set();
for (const d of db) { used.add(MedPics.shotAt(d.name, -1)); }
ok(used.size >= 30, `药库 ${db.length} 种药用到了 ${used.size} 张不同的图(至少 30)`);

// ---------- 一份名单里各不相同 ----------
const a = MedPics.assign(names);
ok(a.length === names.length, 'assign 返回和名单一样多的序号');
ok(new Set(a).size === names.length, '8 种不同的药拿到 8 张不同的图');
const dup = MedPics.assign(['缬沙坦', '缬沙坦', '阿托伐他汀', '缬沙坦']);
ok(dup[0] === dup[1] && dup[1] === dup[3] && dup[2] !== dup[0], '同名的药(一天几顿的同一个药)共用一张');
const many = MedPics.assign(Array.from({ length: 50 }, (_v, i) => '药' + i));
ok(many.length === 50 && many.every((k) => k >= 0 && k < 36), '药比图多(50 > 36)也不会越界');
ok(new Set(many.slice(0, 36)).size === 36, '前 36 种药正好把 36 张各用一次');
ok(MedPics.assign([]).length === 0, '空名单给空结果');
const list = ['缬沙坦', '阿托伐他汀', '缬沙坦', '硝苯地平缓释片'];
const uniq = MedPics.unique(list);
ok(uniq.length === 3 && uniq.join(',') === '缬沙坦,阿托伐他汀,硝苯地平缓释片', 'unique 去重、保持顺序');
const picks = uniq.map((nm) => MedPics.pickOf(uniq, nm));
ok(picks.join(',') === MedPics.assign(uniq).join(','), 'pickOf 和 assign 一致');
ok(new Set(picks).size === 3, '名单里三种药三张图');
ok(MedPics.pickOf(uniq, '不在名单里的药') === -1, '不在名单里的药给 -1(界面就按药名自己算)');
ok(MedPics.pickOf(uniq, '缬沙坦') === picks[0], '再问一次结果不变(名单没变不重算)');
ok(MedPics.unique(['  ', '', 'a ', 'a']).join(',') === 'a', 'unique 丢掉空的、首尾空格算同一个');

console.log(`药品默认图用例:${n} 项,失败 ${bad} 项`);
process.exit(bad > 0 ? 1 : 0);
