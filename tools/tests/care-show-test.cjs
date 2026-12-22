// 这一份是从开发工作目录同步来的副本,由 tools/sync-tests.cjs 生成;路径按 tests/_proj.cjs 自己找。
// 用法: node tools/tests/care-show-test.cjs
// 养生页"看什么"的逻辑用例(在电脑上跑,不用手机):CareShow(四季轮播选哪四款、视频地址)、CareLesson(做法讲解讲几句、
// 每句显示什么、念什么、配哪个图标)、CarePics(每款茶 / 每个茶类 / 每季都有一张图,图文件真的在工程里)。
// 这三个 .ets 用 DevEco 自带的 TypeScript 转成 JS 后在这里执行。用法: node xy-care-show-test.cjs
'use strict';
const fs = require('fs');
const path = require('path');
const ts = require(require('./_proj.cjs').typescript());
const ROOT = (require('./_proj.cjs').root() + '/entry/src/main/ets');
const MEDIA = (require('./_proj.cjs').root() + '/entry/src/main/resources/base/media');

let pass = 0;
let fail = 0;
function ok(cond, name, detail) {
  if (cond) { pass++; } else { fail++; console.log('  ✗ ' + name + (detail !== undefined ? '  → ' + detail : '')); }
}

// ---------- 把 .ets 转成 JS 并执行($r 换成一个只会记名字的桩) ----------
global.$r = (name) => name;
const cache = {};
function load(rel) {
  if (cache[rel]) { return cache[rel]; }
  const src = fs.readFileSync(path.join(ROOT, rel), 'utf8');
  const out = ts.transpileModule(src, { compilerOptions: { target: ts.ScriptTarget.ES2020, module: ts.ModuleKind.CommonJS } });
  const mod = { exports: {} };
  const req = (name) => {
    if (name === './Model') { return {}; }
    return load(path.posix.join(path.posix.dirname(rel), name) + '.ets');
  };
  new Function('require', 'exports', 'module', out.outputText)(req, mod.exports, mod);
  cache[rel] = mod.exports;
  return mod.exports;
}
const { CareDB } = load('common/CareDB.ets');
const { CareShow } = load('common/CareShow.ets');
const { CareLesson } = load('common/CareLesson.ets');
const { CarePics } = load('common/CarePics.ets');

const teas = CareDB.teas();
const ICONS = ['cup', 'checkc', 'flame', 'clock', 'edit', 'drop', 'plus', 'refresh'];

// ---------- 1) 四季轮播选哪四款 ----------
console.log('1) 四季轮播');
eq(CareShow.SEASONS, ['春', '夏', '秋', '冬'], '四季的顺序');
eq(CareShow.PICKS.length, CareShow.SEASONS.length, '每个季节各一款');
ok(new Set(CareShow.PICKS).size === CareShow.PICKS.length, '四款不重复');
CareShow.SEASONS.forEach((s, i) => {
  const t = CareDB.tea(CareShow.PICKS[i]);
  ok(t !== null, s + ':推荐的茶存在(' + CareShow.PICKS[i] + ')');
  if (t === null) { return; }
  ok(CareDB.inSeason(t, s), s + ':推荐的茶适合这个季节 → ' + t.name, t.seasons.join('/'));
  ok(CareDB.forAudience(t, 'elder') && CareDB.forAudience(t, 'worker'), s + ':老人端和家人端都能看到同一款 → ' + t.name,
    t.audience.join('/'));
  eq(CareShow.pickAt(i), t, s + ':pickAt(' + i + ') 是这一款');
  eq(CareShow.seasonOf(i), s, s + ':seasonOf(' + i + ')');
  eq(CareShow.seasonIndex(s), i, s + ':seasonIndex');
  const pic = CareShow.seasonPic(s);
  ok(typeof pic === 'string' && pic === 'app.media.season_' + ['chun', 'xia', 'qiu', 'dong'][i], s + ':底图是这一季那张 → ' + pic);
  ok(fs.existsSync(path.join(MEDIA, pic.replace('app.media.', '') + '.jpg')), s + ':底图文件在工程里');
});
eq(CareShow.seasonIndex('不存在的季节'), 0, '认不出的季节当春天');
eq(CareShow.pickAt(4), CareDB.tea(CareShow.PICKS[0]), 'pickAt 超出范围绕回来');
eq(CareShow.pickAt(-1), CareDB.tea(CareShow.PICKS[3]), 'pickAt 负数也绕回来');
eq(CareShow.seasonOf(5), '夏', 'seasonOf 超出范围绕回来');
ok(fs.readdirSync(MEDIA).filter((f) => f.startsWith('season_')).length === 4, '季节底图正好 4 张');

// ---------- 2) 教学视频地址 ----------
console.log('2) 教学视频地址');
for (const t of teas) {
  ok(CareShow.videoOf(t.id) === '', t.id + ':现在没有真视频(详情页放做法讲解)');
}

// ---------- 3) 做法讲解 ----------
console.log('3) 做法讲解');
for (const t of teas) {
  const n = t.method.length;
  const where = t.id;
  eq(CareLesson.count(t), n + 2, where + ':开场 + 每步 + 怎么喝');
  const all = [];
  for (let i = 0; i < CareLesson.count(t); i++) {
    const shown = CareLesson.shown(t, i);
    const label = CareLesson.label(t, i);
    const spoken = CareLesson.spoken(t, i);
    const icon = CareLesson.iconOf(t, i);
    all.push(shown, label, spoken);
    ok(shown.length > 0 && label.length > 0 && spoken.length > 0, where + ':第 ' + i + ' 句都有内容');
    ok(ICONS.includes(icon), where + ':第 ' + i + ' 句的图标画得出来 → ' + icon);
    ok(CareLesson.holdMs(spoken) >= 1600 && CareLesson.holdMs(spoken) <= 9000, where + ':第 ' + i + ' 句的时长在范围内');
    if (i === 0) {
      ok(shown.indexOf(t.name) >= 0 && shown.indexOf(String(n)) >= 0, where + ':开场写了茶名和几步 → ' + shown);
      eq(label, '做法讲解', where + ':开场的小标题');
      ok(spoken.indexOf(t.name) >= 0 && spoken.indexOf(String(n)) >= 0, where + ':念的开场写了茶名和几步');
      eq(icon, 'cup', where + ':开场是杯子图标');
    } else if (i <= n) {
      eq(shown, t.method[i - 1], where + ':第 ' + i + ' 句屏幕上就是这一步的原文');
      eq(label, `第 ${i} / ${n} 步`, where + ':第 ' + i + ' 句的小标题');
      ok(spoken === `第 ${i} 步,${t.method[i - 1].split('–').join('到')}。`, where + ':第 ' + i + ' 句念出来带"第几步" → ' + spoken);
    } else {
      eq(shown, t.drink, where + ':最后一句是怎么喝');
      eq(label, '怎么喝', where + ':最后一句的小标题');
      ok(spoken === `好了。${t.drink.split('–').join('到')}。`, where + ':最后念的 → ' + spoken);
      eq(icon, 'checkc', where + ':最后一句是对勾');
    }
    ok(shown.indexOf('undefined') < 0 && spoken.indexOf('undefined') < 0 && spoken.indexOf('NaN') < 0, where + ':第 ' + i + ' 句没有 undefined / NaN');
  }
  ok(CareLesson.seconds(t) >= Math.ceil(CareLesson.count(t) * 1.6), where + ':整段秒数不小于每句最短的时长之和 → ' + CareLesson.seconds(t));
  ok(CareLesson.seconds(t) <= CareLesson.count(t) * 9, where + ':整段秒数不大于每句最长的时长之和 → ' + CareLesson.seconds(t));
}
// 一步做法的图标:按说的动作来
eq(CareLesson.stepIcon('黄芪、红枣放进锅里,加水 500 毫升'), 'drop', '加水 → 水滴');
eq(CareLesson.stepIcon('小火煮 15 分钟(或保温杯开水焖 30 分钟)'), 'flame', '煮 → 火');
eq(CareLesson.stepIcon('开水冲入,盖上焖 10 分钟'), 'clock', '焖 → 时钟');
eq(CareLesson.stepIcon('再冲入开水,泡 3 分钟'), 'clock', '泡 3 分钟 → 时钟');
eq(CareLesson.stepIcon('薏苡仁提前泡 1 小时(不然煮不烂)'), 'clock', '提前泡 → 时钟');
eq(CareLesson.stepIcon('红枣掰开去核,和枸杞一起放进杯里'), 'edit', '掰开去核 → 刀(笔)');
eq(CareLesson.stepIcon('开水先洗一遍茶,倒掉'), 'refresh', '洗茶倒掉 → 换');
eq(CareLesson.stepIcon('等水不烫了再加蜂蜜搅匀'), 'plus', '再加 → 加号');
eq(CareLesson.stepIcon('玫瑰花放进杯里'), 'cup', '放进去 → 杯子');
ok(CareLesson.holdMs('一二三四五六七八九十') > CareLesson.holdMs('一二三'), '字多的句子停得久');
eq(CareLesson.holdMs('长'.repeat(200)), 9000, '再长最多停 9 秒');
ok(CareLesson.spoken(teas[0], -5) === CareLesson.spoken(teas[0], 0), '句号是负数当开场');
ok(CareLesson.shown(teas[0], 999) === teas[0].drink, '句号超出范围当最后一句');

// ---------- 4) 配图对照 ----------
console.log('4) 配图对照');
const files = new Set(fs.readdirSync(MEDIA));
for (const t of teas) {
  const pic = CarePics.tea(t.id);
  ok(pic === 'app.media.tea_' + t.id, t.id + ':对到自己的图 → ' + pic);
  ok(files.has('tea_' + t.id + '.jpg'), t.id + ':图文件在工程里');
}
ok(files.has('tea_' + 'no_such_tea' + '.jpg') === false, '故意留一个没有的');
for (const n of CareDB.needs()) {
  const pic = CarePics.need(n.id);
  ok(pic === 'app.media.need_' + n.id, n.id + ':茶类对到自己的图 → ' + pic);
  ok(files.has('need_' + n.id + '.jpg'), n.id + ':图文件在工程里');
}
eq(CarePics.need(''), 'app.media.need_all', "'' = 全部茶饮那张");
eq(CarePics.need('no_such'), 'app.media.need_all', '认不出的茶类给全部茶饮那张');
ok(CarePics.tea('no_such').indexOf('app.media.') === 0, '认不出的茶也给得出一张图');
ok(files.has('need_all.jpg'), '全部茶饮那张在工程里');
const artTea = files.size; // 只是提醒:以后清理图片时对一下
ok([...files].filter((f) => f.startsWith('tea_')).length === teas.length, '茶图张数 = 茶饮款数 → ' + teas.length);
ok([...files].filter((f) => f.startsWith('need_')).length === CareDB.needs().length + 1, '茶类图张数 = 茶类数 + 全部');

function eq(got, want, name) {
  ok(JSON.stringify(got) === JSON.stringify(want), name, '得到 ' + JSON.stringify(got) + ',应为 ' + JSON.stringify(want));
}

console.log(`\n${pass} 项通过,${fail} 项失败`);
process.exit(fail > 0 ? 1 : 0);
