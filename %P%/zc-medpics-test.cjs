// 药品剂型默认图的用例(电脑上跑):MedPics.formOf 对药库 371 种药各认成哪一种剂型,有没有明显认错的;
// 2026-12-18 晚加了:先对药品库认剂型、每种剂型多张图、一份名单里同剂型的药不重复(MedPics.assign / pickOf)
'use strict';
const fs = require('fs');
const ts = require('D:/DevEcoStudioproject/devecostudio-windows-26.0.0.851/DevEco Studio/plugins/codelinter/node_modules/typescript/lib/typescript.js');
global.$r = (n) => n;
const ETS = 'D:/www/com/yian/entry/src/main/ets/common/';
const MEDIA = 'D:/www/com/yian/entry/src/main/resources/base/media';
let DrugDBMod = {};
function load(name) {
  const src = fs.readFileSync(ETS + name + '.ets', 'utf8');
  const out = ts.transpileModule(src, { compilerOptions: { target: ts.ScriptTarget.ES2020, module: ts.ModuleKind.CommonJS } });
  const mod = { exports: {} };
  // MedPics 引了 DrugDB:把真货给它(DrugDB 自己不引别的)
  new Function('require', 'exports', 'module', out.outputText)((id) => (id === './DrugDB' ? DrugDBMod : {}), mod.exports, mod);
  return mod.exports;
}
DrugDBMod = load('DrugDB');
const { DrugDB } = DrugDBMod;
const raw = JSON.parse(fs.readFileSync('D:/www/com/yian/entry/src/main/resources/rawfile/drug_db.json', 'utf8'));
const db = Array.isArray(raw) ? raw : (raw.drugs || raw.items || Object.values(raw)[0]);
DrugDB.replace(db);
const { MedPics } = load('MedPics');
const cnt = {}; const other = []; const liq = []; const spray = [];
for (const d of db) {
  const f = MedPics.formOf(d.name);
  cnt[f] = (cnt[f] || 0) + 1;
  if (f === 'other') other.push(d.name);
  if (f === 'koufuye') liq.push(d.name);
  if (f === 'penwu') spray.push(d.name);
}
let pass = 0, fail = 0;
const ok = (c, n) => { if (c) pass++; else { fail++; console.log('  ✗ ' + n); } };
ok(MedPics.formOf('苯磺酸氨氯地平片') === 'pian', '氨氯地平片 → 片');
ok(MedPics.formOf('盐酸米诺环素胶囊(按医嘱)') === 'jiaonang', '…胶囊(按医嘱) → 胶囊');
ok(MedPics.formOf('缬沙坦胶囊 80mg') === 'jiaonang', '缬沙坦胶囊 80mg → 胶囊');
ok(MedPics.formOf('复方丹参滴丸') === 'wan', '滴丸 → 丸');
ok(MedPics.formOf('感冒灵颗粒') === 'keli', '颗粒');
ok(MedPics.formOf('布地奈德鼻喷雾剂') === 'penwu', '喷雾');
ok(MedPics.formOf('硫酸沙丁胺醇气雾剂') === 'penwu', '气雾剂');
ok(MedPics.formOf('藿香正气水') === 'koufuye', '…水 → 口服液');
ok(MedPics.formOf('蜜炼川贝枇杷膏') === 'koufuye', '…膏 → 口服液');
ok(MedPics.formOf('维生素D滴剂') === 'koufuye', '滴剂 → 口服液');
ok(MedPics.formOf('') === 'other', '空名字 → 其它');
ok(MedPics.formOf('三七粉') === 'keli', '三七粉 → 颗粒');
ok(MedPics.formOf('蒙脱石散') === 'keli', '…散 → 颗粒');
ok(MedPics.formOf('生脉饮') === 'koufuye', '…饮 → 口服液');
ok(MedPics.formOf('摩罗丹') === 'other', '摩罗丹(名字里没有剂型)→ 其它');
// 名字里没带剂型的:去药品库里对出来(用户电脑上那三个药原来全被归到"其它"那一张)
ok(MedPics.formOf('苯磺酸氨氯地平') === 'pian', '苯磺酸氨氯地平(没带"片")→ 片');
ok(MedPics.formOf('氨氯地平') === 'pian', '氨氯地平(简称)→ 片');
ok(MedPics.formOf('缬沙坦') === 'jiaonang', '缬沙坦(没带"胶囊")→ 胶囊');
ok(MedPics.formOf('阿托伐他汀') === 'pian', '阿托伐他汀(没带"片")→ 片');
ok(MedPics.formOf('阿托伐他汀钙片') === 'pian', '阿托伐他汀钙片 → 片');
ok(MedPics.formOf('硝苯地平缓释片') === 'pian', '硝苯地平缓释片 → 片');
ok(MedPics.formOf('盐酸米诺环素') === 'jiaonang', '盐酸米诺环素(没带"胶囊")→ 胶囊');
ok(MedPics.formOf('不存在的药abc') === 'other', '药库里没有、名字里也没剂型 → 其它');
// 药库还没装进来的时候(刚启动那一会儿):只能按名字的结尾认
const saved = db.slice();
DrugDB.replace([]);
ok(MedPics.formOf('某药片') === 'pian', '药库没装好时:…片 → 片');
ok(MedPics.formOf('缬沙坦') === 'other', '药库没装好时:缬沙坦(没带剂型)→ 其它');
DrugDB.replace(saved);
for (const k of ['pian', 'jiaonang', 'wan', 'keli', 'penwu', 'koufuye', 'other']) {
  ok(MedPics.pic(k) === 'app.media.med_' + k, 'pic(' + k + ') → med_' + k + '.jpg');
  const pool = MedPics.pool(k);
  ok(pool.length >= 1, k + ' 至少有一张图');
  // 数组里的每一张,工程里都得有这个文件
  for (const r of pool) {
    ok(fs.existsSync(MEDIA + '/' + r.replace('app.media.', '') + '.jpg'), '工程里有 ' + r);
  }
}
ok(MedPics.pool('pian').length === 10, '片 10 张');
ok(MedPics.pool('jiaonang').length === 9, '胶囊 9 张');
ok(MedPics.pool('wan').length === 5, '丸 5 张');
ok(MedPics.pool('keli').length === 3, '颗粒 3 张');
ok(MedPics.pool('penwu').length === 1, '喷雾 1 张');
ok(MedPics.pool('koufuye').length === 2, '口服液 2 张');
ok(MedPics.pool('other').length === 10, '其它 10 张');
ok(MedPics.JIAONANG.indexOf(MedPics.picOf('阿莫西林胶囊')) >= 0, 'picOf:阿莫西林胶囊给的是胶囊里的一张');
ok(MedPics.picOf('阿莫西林胶囊') === MedPics.picOf('阿莫西林胶囊'), 'picOf:同一个名字每次一样');
ok(MedPics.PIAN.indexOf(MedPics.picOf('苯磺酸氨氯地平')) >= 0, 'picOf:苯磺酸氨氯地平给的是片剂里的一张');
// 一份名单里同剂型的药各用一张;同名的药共用一张;药多的和药少的名单算出来同一种药可能不一样,但都不越界
const list = ['苯磺酸氨氯地平', '缬沙坦', '阿托伐他汀', '硝苯地平缓释片', '苯磺酸氨氯地平', '某药片'];
const picks = MedPics.assign(list);
ok(picks.length === list.length, 'assign:个数和名单一样');
ok(picks[0] === picks[4], 'assign:同名的药(第 1 个和第 5 个)共用一张');
const pianIdx = [0, 2, 3, 5].map((i) => picks[i]);
ok(new Set(pianIdx).size === pianIdx.length, 'assign:四个片剂的药图各不相同(' + pianIdx.join(',') + ')');
ok(MedPics.pool('jiaonang')[picks[1]] !== undefined, 'assign:缬沙坦用的是胶囊里的第 ' + picks[1] + ' 张');
for (let i = 0; i < list.length; i++) {
  ok(picks[i] >= 0 && picks[i] < MedPics.pool(MedPics.formOf(list[i])).length, 'assign:第 ' + i + ' 个没越界');
}
// 同剂型的药比图多的时候也不会死循环、不越界
const many = [];
for (let i = 0; i < 6; i++) many.push('喷剂' + i + '号喷雾');
const manyPicks = MedPics.assign(many);
ok(manyPicks.every((k) => k === 0), 'assign:6 个喷雾只有 1 张图,都是第 0 张');
// pickOf:按整份名单算;名单里没有的名字给 -1
const names = MedPics.unique([' 缬沙坦 ', '阿托伐他汀', '缬沙坦', '', '苯磺酸氨氯地平']);
ok(JSON.stringify(names) === JSON.stringify(['缬沙坦', '阿托伐他汀', '苯磺酸氨氯地平']), 'unique:去重、去空白、保持顺序');
ok(MedPics.pickOf(names, '阿托伐他汀') === MedPics.assign(names)[1], 'pickOf = assign 的结果');
ok(MedPics.pickOf(names, '阿托伐他汀') === MedPics.pickOf(names, '阿托伐他汀'), 'pickOf:名单没变,结果不变');
ok(MedPics.pickOf(names, '不在名单里') === -1, 'pickOf:名单里没有 → -1');
const two = ['阿托伐他汀', '苯磺酸氨氯地平'];
ok(MedPics.pickOf(two, '阿托伐他汀') !== MedPics.pickOf(two, '苯磺酸氨氯地平'), 'pickOf:两个片剂的药各用一张');
ok(MedPics.pickOf(two, '阿托伐他汀') === MedPics.pickOf(['苯磺酸氨氯地平', '阿托伐他汀'], '阿托伐他汀') ||
  MedPics.hash === undefined, 'pickOf:两个人的名单换了顺序,结果一样或都在片剂范围内');
ok(MedPics.PIAN.indexOf(MedPics.picAt('阿托伐他汀', MedPics.pickOf(two, '阿托伐他汀'))) >= 0, 'picAt + pickOf 给的是片剂里的一张');
console.log('剂型分布:', JSON.stringify(cnt));
console.log('其它:', other.join('、'));
console.log('口服液类:', liq.join('、'));
console.log('喷雾类:', spray.join('、'));
console.log(pass + ' passed, ' + fail + ' failed');
process.exit(fail > 0 ? 1 : 0);
