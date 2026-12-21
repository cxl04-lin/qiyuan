// 这一份是从开发工作目录同步来的副本,由 tools/sync-tests.cjs 生成;路径按 tests/_proj.cjs 自己找。
// 用法: node tools/tests/medphoto-test.cjs
// 给已经加过的药补照片(Store.setMedPhoto,2026-12-20 晚做的)的逻辑用例,在电脑上跑,不用手机。
// common/Store.ets 用 DevEco 自带的 TypeScript 转成 JS 后在这里执行(别的模块用桩代替,办法同 xy-elder-split-test.cjs)。
// 查的是:
//   1) 给一种药设上照片路径;名字 / 剂量 / 时间 / 今天吃没吃 / 打卡日期 / 备注都原样留着;别的药不动;原来那份名单里的对象不被改
//   2) 再换一张:返回上一张的路径(调用的人拿它去删文件)
//   3) 传 '' = 不用照片了:回到没有 photoUri 的样子,别的字段照样在
//   4) 没这种药(已经删了):返回 '',名单不变
//   5) 照片路径跟着这位老人的存档一起存(切到别的老人再切回来还在)
// 用法: node xiaoyi/xy-medphoto-test.cjs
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
function eq(got, want, name) {
  ok(JSON.stringify(got) === JSON.stringify(want), name, '得到 ' + JSON.stringify(got) + ',应为 ' + JSON.stringify(want));
}

// ---------- AppStorage 的桩 ----------
const mem = new Map();
const AppStorage = {
  get: (k) => (mem.has(k) ? mem.get(k) : undefined),
  set: (k, v) => { mem.set(k, v); },
  setOrCreate: (k, v) => { mem.set(k, v); },
  has: (k) => mem.has(k)
};

// 什么都肯"是"的桩
function anyStub() {
  const fn = function () { return undefined; };
  return new Proxy(fn, {
    get: (_t, p) => (p === Symbol.toPrimitive ? () => '' : anyStub()),
    apply: () => undefined
  });
}
const DrugServer = {
  fetchReports: async () => [],
  fetchElderState: async () => null,
  shareReport: async () => true,
  syncState: () => undefined
};
const Persist = {
  keepLiveAlerts: (l) => l,
  keepLiveSensors: (l) => l,
  chatMentionsRetiredSensor: () => false,
  isRetiredAlert: () => false
};

// ---------- 把 .ets 转成 JS 并执行(只真加载三个纯逻辑文件,别的模块里有 ArkUI 的 struct,一律用桩) ----------
const cache = {};
const REAL = new Set(['common/Store.ets', 'common/SyncService.ets', 'common/Presence.ets']);
function load(rel) {
  if (cache[rel]) { return cache[rel]; }
  const src = fs.readFileSync(ROOT + '/' + rel, 'utf8');
  const out = ts.transpileModule(src, { compilerOptions: { target: ts.ScriptTarget.ES2020, module: ts.ModuleKind.CommonJS } });
  const mod = { exports: {} };
  const req = (name) => {
    if (name === './Model' || name === './Kit') { return {}; }
    if (name === './Persist') { return { Persist }; }
    if (name === './DrugServer') { return { DrugServer }; }
    if (name.startsWith('.')) {
      const target = path.posix.join(path.posix.dirname(rel), name) + '.ets';
      if (REAL.has(target)) { return load(target); }
    }
    return anyStub();
  };
  new Function('require', 'exports', 'module', 'AppStorage', out.outputText)(req, mod.exports, mod, AppStorage);
  cache[rel] = mod.exports;
  return mod.exports;
}
const { SyncService } = load('common/SyncService.ets');
const { Store } = load('common/Store.ets');

// ---------- 一位老人、两种药 ----------
const A = { id: '13800000001', name: '张奶奶', age: 72, phone: '13800000001', liveAlone: true, hasSensor: true };
const NIFE = { id: 1, name: '硝苯地平缓释片', dose: '30mg', times: ['早 8:00'], taken: [true], takenDay: '20261220', note: '早餐后' };
const MINO = { id: 2, name: '盐酸米诺环素胶囊', dose: '100mg', times: ['早 8:00'], taken: [false] };
function reset() {
  mem.clear();
  mem.set('role', 'elder');
  mem.set('boundElders', [A]);
  mem.set('activeElderId', A.id);
  mem.set('elderName', A.name);
  mem.set('elderAge', A.age);
  mem.set('elderLiveAlone', true);
  mem.set('meds', [JSON.parse(JSON.stringify(NIFE)), JSON.parse(JSON.stringify(MINO))]);
  for (const k of ['records', 'logs', 'alerts', 'sensors', 'activities', 'contacts', 'chats', 'messages', 'notifiedMsgIds']) { mem.set(k, []); }
  mem.set('popupMessage', '');
  mem.set('familyName', '女儿 张小雅');
  mem.set('familyRelation', '女儿');
  mem.set('loginPhone', '13900000002');
  mem.set('elderSnapshotsJson', JSON.stringify({ [A.id]: { elderId: A.id, meds: [], records: [], logs: [], alerts: [], sensors: [], activities: [], contacts: [], chats: [], updatedAt: '' } }));
  SyncService.setAlertHandler((id, a) => Store.alertForOtherElder(id, a));
  SyncService.setChatHandler((id, m) => Store.chatForOtherElder(id, m));
}
const meds = () => AppStorage.get('meds');

console.log('1) 给一种药设上照片');
reset();
const before = meds();
const first = Store.setMedPhoto(1, '/data/storage/el2/base/haps/entry/files/box_photos/a.jpg');
eq(first, '', '原来没有照片,返回空串');
eq(meds().length, 2, '还是两种药');
eq(meds()[0], {
  id: 1, name: '硝苯地平缓释片', dose: '30mg', times: ['早 8:00'], taken: [true], takenDay: '20261220',
  note: '早餐后', photoUri: '/data/storage/el2/base/haps/entry/files/box_photos/a.jpg'
}, '第一种药:照片设上了,别的字段原样');
eq(meds()[1], MINO, '第二种药没动(也没有多出照片字段)');
eq(Object.prototype.hasOwnProperty.call(meds()[1], 'photoUri'), false, "第二种药没有 photoUri 这个字段(不是 undefined 值)");
eq(before[0], NIFE, '原来那份名单里的对象没被改(换了一份新的)');
ok(meds() !== before, '名单是换了一份新的,不是原地改');

console.log('2) 再换一张');
const second = Store.setMedPhoto(1, '/data/storage/el2/base/haps/entry/files/box_photos/b.jpg');
eq(second, '/data/storage/el2/base/haps/entry/files/box_photos/a.jpg', '返回上一张的路径');
eq(meds()[0].photoUri, '/data/storage/el2/base/haps/entry/files/box_photos/b.jpg', '换成新的了');
eq(meds()[0].note, '早餐后', '备注还在');
eq(meds()[0].takenDay, '20261220', '打卡日期还在');

console.log('3) 照片跟着这位老人的存档一起存');
const snaps = JSON.parse(AppStorage.get('elderSnapshotsJson'));
ok(snaps[A.id] !== undefined && Array.isArray(snaps[A.id].meds) && snaps[A.id].meds.length === 2 &&
  snaps[A.id].meds[0].photoUri === '/data/storage/el2/base/haps/entry/files/box_photos/b.jpg',
  '存档里第一种药带着照片路径', JSON.stringify(snaps[A.id] && snaps[A.id].meds && snaps[A.id].meds.map((m) => m.photoUri)));

console.log('4) 不用照片了');
const third = Store.setMedPhoto(1, '');
eq(third, '/data/storage/el2/base/haps/entry/files/box_photos/b.jpg', '返回换掉的那张的路径');
eq(meds()[0], NIFE, '回到没有照片的样子,别的字段都在');
eq(meds()[1], MINO, '第二种药还是没动');

console.log('5) 没这种药');
reset();
const none = Store.setMedPhoto(99, '/x.jpg');
eq(none, '', '返回空串');
eq(meds(), [NIFE, MINO], '名单没变');

console.log('6) 给第二种药设照片,第一种不受影响');
const minoOld = Store.setMedPhoto(2, '/box_photos/m.jpg');
eq(minoOld, '', '第二种药原来也没有照片');
eq(meds()[0], NIFE, '第一种药没动');
eq(meds()[1].photoUri, '/box_photos/m.jpg', '第二种药的照片设上了');

console.log(`通过 ${pass} 项，失败 ${fail} 项`);
process.exit(fail > 0 ? 1 : 0);
