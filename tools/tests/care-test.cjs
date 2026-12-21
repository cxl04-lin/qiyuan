// 这一份是从开发工作目录同步来的副本,由 tools/sync-tests.cjs 生成;路径按 tests/_proj.cjs 自己找。
// 用法: node tools/tests/care-test.cjs
// 养生数据的逻辑用例(在电脑上跑,不用手机):common/CareDB.ets、CareCheck.ets、DrugDB.ets 用 DevEco 自带的 TypeScript 转成 JS 后在这里执行。
// 查的是:
//   1) 数据自洽:茶饮引用的材料、需求、出处、季节、人群都存在;没有重复编号;做法步骤齐全
//   2) 材料都在药食同源目录里(名单是 2026-12-18 打开官方页面核对后抄下来的),玫瑰花 / 茶叶 / 水果按普通食物
//   3) 自己搭配的茶,每味用量不超过《中国药典》的用量上限;食养指南原方的用量和官方原方一字不差
//   4) 茶饮 × 在吃的药:常见的老用药,该提醒的茶都提醒到了;"今日一杯"不会推"先问医生"级别的茶;没有用药计划时四季都有得推
// 用法: node care-logic-test.cjs
'use strict';
const fs = require('fs');
const path = require('path');
const ts = require(require('./_proj.cjs').typescript());
const ROOT = (require('./_proj.cjs').root() + '/entry/src/main/ets');

let pass = 0;
let fail = 0;
function ok(cond, name, detail) {
  if (cond) { pass++; } else { fail++; console.log('  ✗ ' + name + (detail !== undefined ? '  → ' + detail : '')); }
}
function eq(got, want, name) { ok(JSON.stringify(got) === JSON.stringify(want), name, '得到 ' + JSON.stringify(got) + ',应为 ' + JSON.stringify(want)); }

// ---------- 把 .ets 转成 JS 并执行 ----------
const cache = {};
function load(rel) {
  if (cache[rel]) { return cache[rel]; }
  const file = path.join(ROOT, rel);
  const src = fs.readFileSync(file, 'utf8');
  const out = ts.transpileModule(src, { compilerOptions: { target: ts.ScriptTarget.ES2020, module: ts.ModuleKind.CommonJS } });
  const mod = { exports: {} };
  const req = (name) => {
    if (name === './Model') { return {}; }
    const target = path.posix.join(path.posix.dirname(rel), name) + '.ets';
    return load(target);
  };
  new Function('require', 'exports', 'module', out.outputText)(req, mod.exports, mod);
  cache[rel] = mod.exports;
  return mod.exports;
}
const { CareDB } = load('common/CareDB.ets');
const { DrugDB } = load('common/DrugDB.ets');
const { CareCheck } = load('common/CareCheck.ets');

// 药库数据(和装进手机里的一样)
const seed = JSON.parse(fs.readFileSync((require('./_proj.cjs').root() + '/entry/src/main/resources/rawfile/drug_db.json'), 'utf8'));
DrugDB.replace(seed.drugs.map((d) => ({
  name: d.name, alias: d.alias, also: d.also, en: d.en, category: d.category, dose: d.dose, usage: d.usage, defaultTime: d.defaultTime,
  remark: d.remark, diet: d.diet, avoidLevel: d.avoidLevel, tags: d.tags
})));

// ---------- 1) 数据自洽 ----------
console.log('1) 数据自洽');
const teas = CareDB.teas();
const herbs = CareDB.herbs();
const needIds = CareDB.needs().map((n) => n.id);
const srcIds = CareDB.sources().map((s) => s.id);
ok(new Set(teas.map((t) => t.id)).size === teas.length, '茶饮编号不重复');
ok(new Set(herbs.map((h) => h.id)).size === herbs.length, '材料编号不重复');
for (const t of teas) {
  const where = t.id;
  ok(t.parts.length >= 1, where + ':至少一味材料');
  for (const p of t.parts) {
    ok(CareDB.herb(p.herb) !== null, where + ':材料 ' + p.herb + ' 存在');
    ok(typeof p.amount === 'string' && p.amount.length > 0, where + ':材料 ' + p.herb + ' 写了用量');
  }
  ok(needIds.includes(t.need), where + ':主需求存在');
  ok(t.need2 === '' || needIds.includes(t.need2), where + ':次需求存在');
  ok(t.seasons.length >= 1 && t.seasons.every((s) => ['春', '夏', '秋', '冬'].includes(s)), where + ':季节合法');
  ok(t.audience.length >= 1 && t.audience.every((a) => ['elder', 'worker'].includes(a)), where + ':人群合法');
  ok(t.tags.every((x) => ['caffeine', 'sugar'].includes(x)), where + ':标签合法');
  ok(t.method.length >= 2 && t.method.every((s) => typeof s === 'string' && s.length >= 4 && s !== 'noop'), where + ':做法步骤齐全');
  for (const k of ['name', 'forText', 'effect', 'drink', 'notFor']) {
    ok(typeof t[k] === 'string' && t[k].length > 0, where + ':' + k + ' 不为空');
  }
  ok(t.method.join('').indexOf('undefined') < 0 && t.drink.indexOf('undefined') < 0, where + ':文字里没有 undefined');
  for (const s of t.sources) { ok(srcIds.includes(s), where + ':出处 ' + s + ' 存在'); }
  if (t.off) { ok(t.official.length > 0 && t.sources.length > 0, where + ':原方写明出自哪份指南'); }
  ok(CareDB.sourcesOf(t).includes('ZD'), where + ':资料依据里有《中国药典》');
  ok([-1, 0, 1].includes(t.warm), where + ':偏温平和偏凉合法');
  for (const id of CareDB.sourcesOf(t)) { ok(CareDB.source(id) !== null, where + ':资料依据 ' + id + ' 都查得到'); }
}
for (const h of herbs) {
  const where = '材料 ' + h.id;
  for (const k of ['name', 'alias', 'nature', 'feel', 'effect', 'amount', 'catalog', 'caution']) {
    ok(typeof h[k] === 'string' && h[k] === 'undefined' ? false : typeof h[k] === 'string' && h[k].length > 0, where + ':' + k + ' 不为空');
  }
  ok(srcIds.includes(h.catalog), where + ':目录依据 ' + h.catalog + ' 存在');
  eq(h.medLv.length, h.medTags.length, where + ':每个药理标签都有级别');
  ok(h.medTags.every((x, i) => h.medLv[i] === 1 || h.medLv[i] === 2), where + ':级别只有 1 / 2');
  ok(h.medTags.length === 0 || h.medNote.length > 0, where + ':有标签就写了提醒的话');
}

// ---------- 2) 材料都在目录里 ----------
console.log('2) 材料都在药食同源目录里');
const ML2002 = '丁香、八角茴香、刀豆、小茴香、小蓟、山药、山楂、马齿苋、乌梢蛇、乌梅、木瓜、火麻仁、代代花、玉竹、甘草、白芷、白果、白扁豆、白扁豆花、龙眼肉、决明子、百合、肉豆蔻、肉桂、余甘子、佛手、杏仁、沙棘、牡蛎、芡实、花椒、赤小豆、阿胶、鸡内金、麦芽、昆布、枣、罗汉果、郁李仁、金银花、青果、鱼腥草、姜、枳椇子、枸杞子、栀子、砂仁、胖大海、茯苓、香橼、香薷、桃仁、桑叶、桑椹、桔红、桔梗、益智仁、荷叶、莱菔子、莲子、高良姜、淡竹叶、淡豆豉、菊花、菊苣、黄芥子、黄精、紫苏、紫苏籽、葛根、黑芝麻、黑胡椒、槐米、槐花、蒲公英、蜂蜜、榧子、酸枣仁、鲜白茅根、鲜芦根、蝮蛇、橘皮、薄荷、薏苡仁、薤白、覆盆子、藿香'.split('、');
const ML2023 = ['党参', '肉苁蓉', '铁皮石斛', '西洋参', '黄芪', '灵芝', '山茱萸', '天麻', '杜仲叶'];
const ML2024 = ['地黄', '麦冬', '天冬', '化橘红'];
ok(ML2002.length === 87, '2002 年名单 87 种(自己数的)', ML2002.length);
const FOOD = { meigui: 'SHIPIN', lvcha: 'SZ', puer: 'SZ', ningmeng: 'SZ', xueli: 'SZ' };
// 目录里的写法和日常叫法不一样的,在这里对一下
const LIST_NAME = { 大枣: '枣', 生姜: '姜', 橘皮: '橘皮' };
ok(ML2002.length === 87, '2002 年名单 87 种(自己数的)', ML2002.length);
for (const h of herbs) {
  if (FOOD[h.id]) { ok(h.catalog === FOOD[h.id], '材料 ' + h.id + ' 按普通食物'); continue; }
  const name = LIST_NAME[h.name] || h.name;
  const inList = ML2002.includes(name) ? 'ML2002' : ML2023.includes(name) ? 'ML2023' : ML2024.includes(name) ? 'ML2024' : '';
  ok(inList !== '', '材料 ' + h.name + ' 在目录里');
  eq(h.catalog, inList, '材料 ' + h.name + ' 的目录批次');
}
// 用到的每味材料都查过
const used = new Set(teas.flatMap((t) => t.parts.map((p) => p.herb)));
for (const id of used) { ok(CareDB.herb(id) !== null, '茶饮用到的材料 ' + id + ' 在材料表里'); }

// ---------- 3) 用量 ----------
console.log('3) 用量');
// 《中国药典》2020 年版一部的用量上限(克 / 天)。按枚、片、个计的不查克数
const MAXG = { gouqi: 12, longyan: 15, huangqi: 30, dangshen: 30, xiyangshen: 6, maidong: 12, lingzhi: 12, suanzaoren: 15, baihe: 12, lianzi: 15,
  fuling: 15, shanzha: 12, juhua: 10, sangye: 10, juemingzi: 15, sangshen: 15, jupi: 10, maiya: 15, shanyao: 30, qianshi: 15, yuzhu: 12,
  jinyinhua: 15, bohe: 6, meigui: 6, heye: 10, foshou: 10, huangjing: 15, yiyiren: 30, juju: 18, gancao: 6 };
const grams = (s) => { const m = /^(\d+(?:\.\d+)?)\s*克/.exec(s); return m ? parseFloat(m[1]) : null; };
for (const t of teas) {
  for (const p of t.parts) {
    const g = grams(p.amount);
    if (g !== null && MAXG[p.herb] !== undefined) {
      ok(g > 0 && g <= MAXG[p.herb], t.id + ':' + p.herb + ' ' + g + ' 克不超过药典上限 ' + MAXG[p.herb]);
    }
    if (g === null) { ok(/\d/.test(p.amount), t.id + ':' + p.herb + ' 的用量里有数字'); }
  }
}
// 食养指南原方:用量和官方 PDF 抄下来的一字不差(克数;枚 / 片单独写)
const OFFICIAL = {
  o_shanzha_juhua_jueming: { shanzha: 9, juhua: 6, juemingzi: 9 },
  o_jianpi_yin: { jupi: 6, heye: 6, shanzha: 3, maiya: 10 },
  o_shanyao_fuling: { shanyao: 9, fuling: 9, yiyiren: 9, baihe: 6, dazao: 3 },
  o_shanzha_jupi: { shanzha: 10, jupi: 3 },
  o_huangqi_jupi: { huangqi: 10, jupi: 5 },
  o_lianzi_baihe_zao: { lianzi: 15, baihe: 12, dazao: 5 },
  o_longyan_suanzaoren_qianshi: { longyan: 6, suanzaoren: 10, qianshi: 12 },
  o_sangye_juhua: { sangye: 3, juhua: 3 },
  o_gouqi_juhua_jueming: { gouqi: 10, juhua: 10, juemingzi: 15 },
  o_jinyinhua_heye: { jinyinhua: 6, heye: 6, juju: 6, yiyiren: 9, gancao: 3 }
};
const offTeas = teas.filter((t) => t.off);
eq(offTeas.length, Object.keys(OFFICIAL).length, '原方茶的数量');
for (const id of Object.keys(OFFICIAL)) {
  const t = CareDB.tea(id);
  ok(t !== null && t.off === true, id + ':标成原方');
  if (t === null) { continue; }
  const got = {};
  for (const p of t.parts) {
    const g = grams(p.amount);
    got[p.herb] = g !== null ? g : parseInt(p.amount, 10);
  }
  eq(got, OFFICIAL[id], id + ':用量和官方原方一致');
}
ok(teas.filter((t) => !t.off).every((t) => t.official === '' && t.sources.length === 0), '自己搭配的茶不冒充原方');

// ---------- 4) 茶饮 × 在吃的药 ----------
console.log('4) 茶饮 × 在吃的药');
const drug = (name) => DrugDB.find(name);
ok(drug('华法林钠片') !== null && drug('阿司匹林肠溶片') !== null && drug('二甲双胍片') !== null, '药库里有华法林、阿司匹林、二甲双胍');
const medOf = (name) => ({ name: name, info: drug(name) });
function levels(medName) {
  const m = medOf(medName);
  const out = {};
  for (const t of teas) { out[t.id] = CareCheck.worst(CareCheck.cautions(t, [m])); }
  return out;
}
ok(drug('华法林钠片') !== null, '找到华法林');
if (drug('华法林钠片') !== null) {
  const lv = levels('华法林钠片');
  eq(lv.xiyangshen_gouqi, 2, '华法林 × 西洋参枸杞茶 = 先问医生(有用药说明)');
  eq(lv.o_gouqi_juhua_jueming, 1, '华法林 × 枸杞菊花决明饮 = 留意(个案报道)');
  ok(lv.hongzao_gouqi === 1, '华法林 × 红枣枸杞茶 = 留意');
  ok(lv.o_shanzha_juhua_jueming === 2, '华法林 × 山楂菊花决明子茶 = 先问医生');
  eq(lv.o_lianzi_baihe_zao, 0, '华法林 × 莲子百合枣羹 = 没有登记的交叉');
}
const dia = Object.keys(seed.drugs).length ? seed.drugs.filter((d) => d.tags.includes('hypoglyc')).map((d) => d.name) : [];
ok(dia.length > 0, '药库里有降糖药', dia.length);
if (dia.length > 0) {
  const lv = levels(dia[0]);
  eq(lv.hongzao_gouqi, 1, '降糖药 × 红枣枸杞茶 = 留意(含糖)');
  eq(lv.fengmi_ningmeng, 1, '降糖药 × 蜂蜜柠檬水 = 留意(含糖)');
}
const sed = seed.drugs.filter((d) => d.tags.includes('sedative')).map((d) => d.name);
ok(sed.length > 0, '药库里有安眠镇静类药', sed.length);
if (sed.length > 0) {
  const lv = levels(sed[0]);
  eq(lv.suanzaoren_baihe, 2, '安眠药 × 酸枣仁百合茶 = 先问医生');
  eq(lv.lingzhi_hongzao, 2, '安眠药 × 灵芝红枣茶 = 先问医生');
  eq(lv.bohe_lvcha, 2, '安眠药 × 薄荷绿茶 = 先问医生(咖啡因)');
}
const thy = seed.drugs.filter((d) => d.tags.includes('caffeine')).map((d) => d.name);
ok(thy.length > 0, '药库里有怕茶和咖啡因的药', thy.length);
if (thy.length > 0) {
  const lv = levels(thy[0]);
  eq(lv.jupi_puer, 2, '左甲状腺素等 × 橘皮普洱茶 = 先问医生');
  eq(lv.hongzao_gouqi, 0, '左甲状腺素等 × 红枣枸杞茶 = 没有交叉');
}
const bpMeds = seed.drugs.filter((d) => d.tags.includes('bp')).map((d) => d.name);
ok(bpMeds.length > 0, '药库里有降压药', bpMeds.length);
if (bpMeds.length > 0) {
  const lv = levels(bpMeds[0]);
  eq(lv.o_jinyinhua_heye, 2, '降压药 × 金银花荷叶茶(里有甘草)= 先问医生');
  eq(lv.juemingzi, 1, '降压药 × 决明子茶 = 留意');
}
// 一种不相关的药(比如维生素):什么茶都不该报"先问医生"
const bland = seed.drugs.filter((d) => d.tags.length === 0).map((d) => d.name)[0];
if (bland) {
  const lv = levels(bland);
  ok(Object.values(lv).every((x) => x === 0), '没有标签的药(' + bland + ')× 任何茶 = 没有交叉');
}

// 今日一杯:没有用药计划时四季都有、老人和上班族都有;按日期轮换;有"先问医生"级别的药时不推那种茶
for (const season of ['春', '夏', '秋', '冬']) {
  for (const aud of ['elder', 'worker']) {
    const picks = new Set();
    for (let d = 0; d < 40; d++) {
      const t = CareCheck.today(season, aud, 20000 + d, []);
      ok(t !== null, season + ' / ' + aud + ':今日一杯有得推');
      if (t) { picks.add(t.id); }
    }
    ok(picks.size >= 3, season + ' / ' + aud + ':40 天里换着推(' + picks.size + ' 款)');
  }
}
const risky = [['华法林钠片'], ['华法林钠片', '地高辛片'], ['艾司唑仑片', '左甲状腺素钠片'], ['硝苯地平控释片', '二甲双胍片', '阿托伐他汀钙片']];
for (const names of risky) {
  const meds = names.map(medOf);
  let bad = 0;
  for (let d = 0; d < 60; d++) {
    const t = CareCheck.today('冬', 'elder', 20000 + d, meds);
    if (t === null || CareCheck.worst(CareCheck.cautions(t, meds)) >= 2) { bad++; }
  }
  ok(bad === 0, '吃 ' + names.join(' + ') + ' 的老人:60 天里推的茶都没有"先问医生"级别的交叉', bad);
}
// 没有收录的药:如实算进"没收录"里
eq(CareCheck.unknownCount([{ name: '某种不存在的药', info: null }, medOf('华法林钠片')]), 1, '没收录的药数对了');

// 忌口页的按食物找药(内存算法那条路)
console.log('5) 药库查询');
ok(DrugDB.size() === seed.drugs.length, '药库条数', DrugDB.size());
ok(DrugDB.suggest('阿司匹林').length >= 1 && DrugDB.suggest('阿司匹林')[0].name.indexOf('阿司匹林') === 0, '打"阿司匹林"能联想出来');
ok(DrugDB.suggest('酒石酸').length >= 1, '打"酒石酸"能联想出酒石酸美托洛尔');
// 忌口页:打"酒""盐""茶"这种字,先当食物查(药名里也可能带"酒"字),所以要先在这里对上
const { DietFoods } = load('common/DietFood.ets');
for (const s of ['酒', '盐', '茶', '咖啡', '西柚', '柚子', '牛奶', '甘草', '绿叶菜', '果汁', '低钠盐', '浓茶、咖啡']) {
  ok(DietFoods.find(s) !== null, '打"' + s + '"认得出是常见食物');
}
eq(DietFoods.find('酒').label, '酒', '打"酒"对上的是酒');
eq(DietFoods.find('茶').label, '浓茶、咖啡', '打"茶"对上的是浓茶咖啡');
ok(DietFoods.find('阿司匹林') === null && DietFoods.find('美托洛尔') === null, '打药名不会被当成食物');
ok(DietFoods.all().every((f) => f.keys.length >= 1 && f.label.length > 0), '每种食物都有名字和叫法');
ok(DrugDB.find('阿司匹林').diet.length > 0, '去掉剂型也能找到:阿司匹林 → 阿司匹林肠溶片');
ok(DrugDB.avoidBrief(drug('华法林钠片'), 3).length > 0, '华法林有忌口摘要');
ok(DrugDB.avoidBrief(DrugDB.blank(), 3) === '', '空白药的忌口摘要是空');
ok(DrugDB.blank().diet.length === 0 && DrugDB.avoidBrief(null, 3) === '', '空白药的忌口是空数组');
eq(DrugDB.dietCount(), seed.drugs.reduce((n, d) => n + d.diet.length, 0), '忌口条数');

// 问助手的规则回答:忌口("忌什么""能喝…吗")和茶饮("熬夜喝什么茶")
console.log('6) 问助手的规则回答');
const { DietAnswer } = load('common/DietFood.ets');
ok(DietAnswer.asks('阿司匹林忌什么') && DietAnswer.asks('吃华法林能喝西柚汁吗') && DietAnswer.asks('吃这个药能喝酒吗') &&
  DietAnswer.asks('华法林饮食上要注意什么'), '问忌口的话认得出来');
ok(!DietAnswer.asks('阿司匹林能吃两片吗') && !DietAnswer.asks('二甲双胍怎么吃') && !DietAnswer.asks('吃二甲双胍血糖还高怎么办'),
  '问剂量、吃法、血糖的话不当成忌口');
eq(DietAnswer.tokens('西柚(葡萄柚)汁、柚子'), ['西柚', '葡萄柚', '汁', '柚子'], '忌口对象拆词');
const warf = drug('华法林钠片');
ok(warf !== null, '药库里有华法林');
if (warf !== null) {
  eq(DietAnswer.foodAsked(warf, '吃华法林能喝西柚汁吗'), '西柚', '问的这样东西:西柚');
  eq(DietAnswer.foodAsked(warf, '吃华法林能喝酒吗'), '酒', '问的这样东西:酒');
  eq(DietAnswer.foodAsked(warf, '华法林忌什么'), '', '没问具体的东西');
  const a1 = DietAnswer.answer('华法林', warf, '华法林忌什么');
  ok(a1.indexOf('华法林钠片') >= 0 && (a1.indexOf('千万不要') >= 0 || a1.indexOf('要忌') >= 0), '"忌什么"答的是总览', a1);
  const a2 = DietAnswer.answer('华法林', warf, '吃华法林能喝酒吗');
  ok(a2.indexOf('酒') >= 0 && a2.length < 260, '"能喝酒吗"答得对、不太长', a2);
  const a3 = DietAnswer.answer('华法林', warf, '华法林能吃西瓜吗');
  ok(a3.indexOf('没有记到') >= 0 && a3.indexOf('西瓜') >= 0 && a3.indexOf('不代表可以随便吃') >= 0, '药库没记到的如实说', a3);
  const hn = CareCheck.herbNote(warf, '吃华法林能喝枸杞茶吗');
  ok(hn.indexOf('枸杞子') >= 0 && hn.indexOf('留意') >= 0, '问到枸杞茶时带上"枸杞子 × 华法林"的提醒', hn);
  eq(CareCheck.herbNote(warf, '吃华法林能喝红茶吗'), '', '没登记交叉的材料不乱提醒');
}
const nodrug = DietAnswer.answer('不存在的药', null, '这药忌什么');
ok(nodrug.indexOf('没有收录') >= 0, '药库没有的药如实说');
const amlod = seed.drugs.find((d) => d.name.indexOf('氨氯地平') >= 0);
if (amlod) {
  const info = drug(amlod.name);
  ok(info !== null && DietAnswer.foodAsked(info, '吃这个药要少盐吗') === '盐', '一个字的也认得:盐');
}
ok(CareCheck.asksTea('最近熬夜好累,喝什么茶好') && CareCheck.asksTea('今天泡点什么养生') && !CareCheck.asksTea('阿司匹林怎么吃'),
  '问茶饮的话认得出来');
eq(CareCheck.needAsked('熬夜好累喝什么茶'), 'pilao', '听得出是"累"');
eq(CareCheck.needAsked('气色不好,想养气血'), 'qixue', '听得出是"气血"');
const t1 = CareCheck.answerTea('熬夜好累喝什么茶', []);
ok(t1.indexOf('解疲累') >= 0 && t1.length < 220, '"熬夜喝什么茶"按解疲累推荐', t1);
const t2 = CareCheck.answerTea('养气血泡什么', []);
ok(t2.indexOf('养气血') >= 0, '"养气血泡什么"按养气血推荐', t2);
const t3 = CareCheck.answerTea('今天喝点什么好', warf ? [medOf('华法林钠片')] : []);
ok(t3.length > 10 && t3.indexOf('西洋参枸杞茶') < 0 && t3.indexOf('山楂菊花决明子茶') < 0, '吃华法林的人不会被推荐"先问医生"级别的茶', t3);
const t4 = CareCheck.answerTea('喝什么茶', [medOf('华法林钠片'), medOf(sed[0] || '华法林钠片'), medOf(thy[0] || '华法林钠片')]);
ok(t4.length > 0, '好几种药都问得出话来', t4);

console.log('\n' + (fail === 0 ? '全部通过' : '有失败') + ':' + pass + ' 项通过,' + fail + ' 项失败');
process.exit(fail === 0 ? 0 : 1);
