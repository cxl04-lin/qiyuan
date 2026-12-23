// 这一份是从开发工作目录同步来的副本,由 tools/sync-tests.cjs 生成;路径按 tests/_proj.cjs 自己找。
// 用法: node tools/tests/dose-test.cjs
// Logic test for the per-dose ("一顿") medication code in Store.ets / FormSync.ets of the 颐养四季 app.
// Runs on the PC without a phone: the .ets files are transpiled with DevEco's bundled TypeScript and executed in Node
// against a fake AppStorage, a controllable clock and no-op stand-ins for sync / speech / notification.
// Usage: node test.cjs
'use strict';
const fs = require('fs');
const path = require('path');
const ts = require(require('./_proj.cjs').typescript());
const ROOT = (require('./_proj.cjs').root() + '/entry/src/main/ets');

// ---------- clock: only hours / minutes are faked, the date is the real today ----------
const clock = { h: 8, m: 0 };
const at = (h, m) => { clock.h = h; clock.m = m; };
class FakeDate extends Date {
  constructor(...a) { if (a.length === 0) { super(); } else { super(...a); } }
  getHours() { return clock.h; }
  getMinutes() { return clock.m; }
}

// ---------- stand-ins ----------
const log = { msgs: [], spoken: [], notes: [], published: [], synced: 0, formPush: 0 };
const handler = {
  get(t, p) {
    if (p === '__esModule') { return true; }
    if (p === 'then' || p === Symbol.toPrimitive) { return undefined; }
    return stub;
  },
  apply() { return stub; },
  construct() { return stub; },
};
const stub = new Proxy(function () {}, handler);
const stubs = {
  './SyncService': { SyncService: {
    currentRole: () => 'elder',
    otherRole: () => 'family',
    getDeviceId: () => 'dev1',
    publish: (k) => log.published.push(k),
    sendMessage: (m) => log.msgs.push({ kind: m.kind, text: m.text, io: 'io' }),
  } },
  './FormSync': { FormSync: { pushAll: () => { log.formPush++; } } },
  './SpeechPlayer': { SpeechPlayer: { speakLines: (lines) => log.spoken.push(lines.join('|')) } },
  './Notice': { Notice: { systemNotify: (t, x) => log.notes.push(x), hostUi: () => null, toast: () => {} } },
  './UserPrefs': { UserPrefs: { voiceOn: () => true } },
  './Presence': { Presence: { peerOnline: () => true } },
  './Persist': { Persist: { isRetiredAlert: () => false } },
  './Phone': { Phone: { canDial: () => true }, PhoneResult: {} },
  './DrugDB': { DrugDB: {
    all: () => [], match: () => [], suggest: () => [],
    // 语音提醒里的忌口(2026-12-20 起 medReminderLine 会念"严禁 / 重要"那两档):find / avoidRows 查下面这个假药,默认药库里没有
    find: (name) => (fakeDb.info !== null && fakeDb.info.name === name ? fakeDb.info : null),
    avoidRows: (info, level) => (info !== null && info.avoid ? info.avoid.filter((r) => r.kind === 'avoid' && r.level === level) : []),
  }, DrugInfo: {} },
  // 2026-12-18 Store.ask 多了两步:带着药名问忌口(DietAnswer)、问茶饮养生(CareCheck)。这里问的都不是,给"不认"的桩
  // (不给的话会落到下面的万能 stub 上,asks() 返回一个对象、真值,回答就成了对象)。忌口和茶饮本身的用例在 yangsheng/care-logic-test.cjs
  './DietFood': { DietAnswer: { asks: () => false, answer: () => '', foodAsked: () => '' } },
  './CareCheck': { CareCheck: { asksTea: () => false, answerTea: () => '', herbNote: () => '', medsOf: () => [] } },
  './DrugServer': { DrugServer: {}, RemoteElderState: {}, ServerElderItem: {}, SharedReport: {} },
};
const model = { exports: {} };
function req(name) {
  if (name === './Model') { return model.exports; }
  return stubs[name] || stub;
}

const kv = new Map();
const fakeDb = { info: null };   // 语音提醒念忌口用的假药({ name, avoid: DietRow[] });null = 药库里没收录
const appStorage = {
  get: (k) => (kv.has(k) ? kv.get(k) : undefined),
  set: (k, v) => { kv.set(k, v); },
  setOrCreate: (k, v) => { kv.set(k, v); },
  has: (k) => kv.has(k),
};

function load(rel) {
  const src = fs.readFileSync(path.join(ROOT, rel), 'utf8');
  const code = ts.transpileModule(src, { compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 } }).outputText;
  const mod = { exports: {} };
  new Function('require', 'module', 'exports', 'AppStorage', 'Date', code)(req, mod, mod.exports, appStorage, FakeDate);
  return mod.exports;
}

// ---------- test helpers ----------
let pass = 0;
let fail = 0;
function eq(actual, expected, label) {
  const a = JSON.stringify(actual);
  const b = JSON.stringify(expected);
  if (a === b) { pass++; console.log('  ok   ' + label); } else { fail++; console.log('  FAIL ' + label + '\n         got      ' + a + '\n         expected ' + b); }
}
function ok(cond, label) { eq(cond ? true : false, true, label); }
async function test(name, fn) {
  console.log('\n== ' + name);
  try { await fn(); } catch (e) { fail++; console.log('  FAIL threw: ' + (e && e.stack ? e.stack.split('\n').slice(0, 4).join(' | ') : e)); }
}
function med(id, name, dose, times) {
  return { id: id, name: name, dose: dose, times: times.slice(), taken: times.map(() => false) };
}
function reset(meds) {
  kv.clear();
  for (const k of Object.keys(log)) { if (Array.isArray(log[k])) { log[k].length = 0; } else { log[k] = 0; } }
  kv.set('elderName', '张奶奶');
  kv.set('elderAge', 72);
  kv.set('meds', meds || []);
  kv.set('activities', []);
  kv.set('alerts', []);
  kv.set('chats', []);
  kv.set('records', []);
  kv.set('logs', []);
  kv.set('contacts', []);
  at(8, 0);
}

// ---------- load the code under test ----------
const Store = load('common/Store.ets').Store;
Store.sendMessage = (kind, text) => { log.msgs.push({ kind: kind, text: text, io: 'app' }); };
Store.syncToServer = () => { log.synced++; };
const FormSync = load('common/FormSync.ets').FormSync;

const doses = (m) => Store.pendingDoses(m).map((d) => d.medId + ':' + d.idx + '@' + d.time);
const slot = (m) => Store.dueDosesOf(m).map((d) => d.medId + ':' + d.idx);
const isDone = (m, id, idx) => { for (const x of m) { if (x.id === id) { return Store.isDoseTakenToday(x, idx); } } return null; };
const activities = () => (kv.get('activities') || []).map((a) => a.what + (a.count !== undefined ? ' x' + a.count : ''));

(async () => {
  await test('old data: three single-time meds, one slot after another', async () => {
    reset([med(1, '氨氯地平', '5mg', ['早 8:00']), med(2, '缬沙坦', '80mg', ['午 12:00']), med(3, '阿托伐他汀', '20mg', ['晚 18:30'])]);
    ok(Store.isTakenToday(kv.get('meds')[2]) === false, 'nothing taken today');
    at(7, 0);
    eq(doses(kv.get('meds')), ['1:0@早 8:00', '2:0@午 12:00', '3:0@晚 18:30'], '07:00 pending in time order');
    ok(Store.isDueNow(kv.get('meds')[0]) === false, '07:00 morning med not due yet');
    eq(Store.takeDueNow(), '', '07:00 early check-in is allowed (same as before)');
    eq(Store.takenCount() + '/' + Store.totalCount(), '1/3', 'count 1/3');
    eq(Store.dueMedication().id, 2, 'next is the noon med');
    at(12, 30);
    ok(Store.isDueNow(kv.get('meds')[1]) === true, '12:30 noon med is due');
    ok(Store.isDueNow(kv.get('meds')[2]) === false, '12:30 evening med not due');
    Store.takeDueNow();
    eq(Store.dueMedication().id, 3, 'next is the evening med');
    at(19, 0);
    Store.takeDueNow();
    eq(Store.takenCount() + '/' + Store.totalCount(), '3/3', 'count 3/3');
    eq(Store.dueMedication(), null, 'no med left');
    eq(Store.takeDueNow(), '今天的药都吃完了', 'button says all done');
    eq(log.spoken.length, 1, 'praised by voice exactly once (when the last dose was taken)');
    eq(activities().map((a) => a.replace(' x1', '')), ['服药打卡 · 阿托伐他汀', '服药打卡 · 缬沙坦', '服药打卡 · 氨氯地平'], 'one activity per action (newest first), names unchanged for single-time meds');
  });

  await test('same slot: two meds at 8:00 are taken together', async () => {
    reset([med(1, '氨氯地平', '5mg', ['早 8:00']), med(2, '缬沙坦', '80mg', ['早 8:00']), med(3, '阿托伐他汀', '20mg', ['晚 18:30'])]);
    eq(slot(kv.get('meds')), ['1:0', '2:0'], 'slot at 8:00 holds both morning meds');
    Store.takeDueNow();
    eq(Store.takenCount() + '/' + Store.totalCount(), '2/3', '2/3 after one tap');
    eq(activities(), ['服药打卡 · 氨氯地平、缬沙坦 x2'], 'one activity carrying 2 doses');
    eq(log.msgs.filter((m) => m.kind === 'medTaken').map((m) => m.text.replace(/^\d\d:\d\d /, '')), ['已吃药：氨氯地平、缬沙坦'], 'one message to the family');
    eq(Store.dueMedication().id, 3, 'next is the evening med');
  });

  await test('multi-dose: one med morning + evening, plus one morning med', async () => {
    reset([med(4, '二甲双胍', '0.5g', ['早 8:00', '晚 18:30']), med(5, '缬沙坦', '80mg', ['早 8:00'])]);
    eq(doses(kv.get('meds')), ['4:0@早 8:00', '5:0@早 8:00', '4:1@晚 18:30'], 'three doses: morning group first, then the evening dose');
    eq(Store.totalCount(), 3, 'total counts doses (2 + 1)');
    Store.takeDueNow();                                    // 08:00: takes the whole 8:00 slot
    eq(Store.takenCount() + '/' + Store.totalCount(), '2/3', '2/3 after the morning slot');
    eq(doses(kv.get('meds')), ['4:1@晚 18:30'], 'only the evening dose is left');
    ok(Store.isTakenToday(kv.get('meds')[0]) === false, 'twice-a-day med is not "done today" after one dose');
    ok(Store.isTakenToday(kv.get('meds')[1]) === true, 'single med is done');
    eq(activities(), ['服药打卡 · 二甲双胍(早 8:00)、缬沙坦 x2'], 'activity names the dose time for the twice-a-day med');
    eq(Store.dueMedication().id, 4, 'next due med is still the twice-a-day one (its evening dose)');
    at(12, 0);
    ok(Store.isDueNow(kv.get('meds')[0]) === false, '12:00 evening dose not due yet');
    ok(Store.isDueNow(kv.get('meds')[1]) === false, 'med with nothing left is never "due"');
    eq(Store.medReminderLine(''), '张奶奶，晚 18:30 该吃二甲双胍了，每次 0.5克。请按时服药，吃完记得在手机上点“已吃药”。', 'reminder names the evening dose (same word order as before the change)');
    // 2026-12-20 用户要求"语音播报加上忌口啥的":只念"严禁 / 重要"那两档(药库里的 3 级、2 级),每样只念头一个词,最多三样;
    // "少吃"那类(limit)和 1 级的"注意"不念,免得一句提醒太长
    fakeDb.info = { name: '二甲双胍', avoid: [
      { kind: 'avoid', food: '酒精、含酒精的饮料', level: 3, reason: '', src: 'label' },
      { kind: 'limit', food: '盐、酱油', level: 2, reason: '', src: 'label' },
      { kind: 'avoid', food: '西柚(葡萄柚)及果汁、柚子', level: 2, reason: '', src: 'label' },
      { kind: 'avoid', food: '酒精、含酒精的饮料', level: 3, reason: '', src: 'label' },
      { kind: 'avoid', food: '浓茶', level: 1, reason: '', src: 'label' },
    ] };
    eq(Store.medReminderLine(''), '张奶奶，晚 18:30 该吃二甲双胍了，每次 0.5克。注意，服药期间酒精、西柚不要碰。请按时服药，吃完记得在手机上点“已吃药”。', 'reminder speaks the serious warnings before the check-in prompt (level 3 then 2, first word only, no duplicates, limits skipped)');
    fakeDb.info = { name: '二甲双胍', avoid: [{ kind: 'avoid', food: '酒', level: 1, reason: '', src: 'label' }] };
    eq(Store.medReminderLine(''), '张奶奶，晚 18:30 该吃二甲双胍了，每次 0.5克。请按时服药，吃完记得在手机上点“已吃药”。', 'reminder stays short when the drug only has a level-1 note');
    fakeDb.info = null;
    Store.publishMedNotification();
    eq(log.notes, ['张奶奶，该吃 晚 18:30 的 二甲双胍（0.5g） 了，请按时服药并打卡。'], 'system notification names the evening dose');
    at(17, 30);
    Store.markDoseTaken(5, 0);                             // undo path below re-takes; here just mark evening early
    eq(Store.takeDueNow(), '', '18:30 dose can be taken early at 17:30');
    eq(doses(kv.get('meds')), [], 'nothing left');
    eq(Store.takenCount() + '/' + Store.totalCount(), '3/3', '3/3');
    eq(Store.dueMedication(), null, 'all done');
  });

  await test('multi-dose: take and undo one dose at a time (what the medication page does)', async () => {
    reset([med(4, '二甲双胍', '0.5g', ['早 8:00', '晚 18:30']), med(5, '缬沙坦', '80mg', ['早 8:00'])]);
    Store.markDoseTaken(4, 0);                             // only the morning dose of the twice-a-day med
    eq(Store.takenCount() + '/' + Store.totalCount(), '1/3', '1/3');
    ok(isDone(kv.get('meds'), 4, 0) === true && isDone(kv.get('meds'), 4, 1) === false, 'morning done, evening not');
    eq(doses(kv.get('meds')), ['5:0@早 8:00', '4:1@晚 18:30'], 'morning dose of the other med is now first');
    Store.markDoseTaken(5, 0);
    eq(Store.takenCount() + '/' + Store.totalCount(), '2/3', '2/3');
    eq(Store.dueDose().time, '晚 18:30', 'home card would show 下一次用药 · 晚 18:30');
    Store.undoDoseTaken(4, 0);                             // undo only the morning dose
    eq(doses(kv.get('meds')), ['4:0@早 8:00', '4:1@晚 18:30'], 'undo puts only that dose back');
    eq(Store.takenCount() + '/' + Store.totalCount(), '1/3', '1/3 again');
    ok(isDone(kv.get('meds'), 5, 0) === true, 'the other med is untouched by the undo');
    eq(activities()[0], '撤销打卡 · 二甲双胍(早 8:00)(误触保护)', 'undo names the dose');
    Store.markDoseTaken(4, 0);
    Store.markDoseTaken(4, 0);                             // tapping a taken dose again changes nothing
    eq(Store.takenCount() + '/' + Store.totalCount(), '2/3', 'still 2/3, no double count');
    eq(activities().filter((a) => a.indexOf('服药打卡') === 0).length, 3, 'no extra activity for the repeat tap');
    at(19, 0);
    Store.markDoseTaken(4, 1);
    eq(Store.takenCount() + '/' + Store.totalCount(), '3/3', '3/3');
    eq(log.spoken.length, 1, 'praised by voice when the last dose is taken');
  });

  await test('multi-dose: three doses at irregular times stay in time order', async () => {
    reset([med(6, '降糖药', '1片', ['晚 18:30', '早 7:30', '午 12:00'])]);
    eq(doses(kv.get('meds')), ['6:1@早 7:30', '6:2@午 12:00', '6:0@晚 18:30'], 'sorted by time, index kept');
    Store.markTaken(6);                                    // "吃药了" without saying which dose: the first pending one
    ok(isDone(kv.get('meds'), 6, 1) === true, 'first pending = 7:30 (index 1)');
    eq(Store.takenCount() + '/' + Store.totalCount(), '1/3', '1/3');
  });

  await test('addMedication keeps one entry per time and never saves an empty list', async () => {
    reset([]);
    Store.addMedication('A', '1片', ['早 8:00', '晚 18:30', '早 8:00', ' ']);
    eq(kv.get('meds')[0].times, ['早 8:00', '晚 18:30'], 'duplicates / blanks dropped');
    eq(kv.get('meds')[0].taken, [false, false], 'one flag per time');
    Store.addMedication('B', '1片', []);
    eq(kv.get('meds')[1].times, ['早 8:00'], 'empty list falls back to 早 8:00');
    eq(Store.totalCount(), 3, 'totals by doses');
  });

  await test('midnight: yesterday\'s check-ins do not count today', async () => {
    reset([med(4, '二甲双胍', '0.5g', ['早 8:00', '晚 18:30'])]);
    Store.markDoseTaken(4, 0);
    eq(Store.takenCount(), 1, '1 taken');
    kv.set('meds', kv.get('meds').map((m) => Object.assign({}, m, { takenDay: '20000101' })));   // as if the day changed
    eq(Store.takenCount(), 0, 'yesterday\'s flag is ignored');
    eq(doses(kv.get('meds')), ['4:0@早 8:00', '4:1@晚 18:30'], 'both doses pending again');
    const before = log.formPush;
    ok(Store.rollMedDay() === true, 'rollMedDay clears the stale flags');
    eq(kv.get('meds')[0].taken, [false, false], 'flags cleared');
    eq(log.formPush, before + 1, 'desktop card refreshed');
  });

  await test('agent: "吃药了" and the one-tap button on a proactive message', async () => {
    reset([med(4, '二甲双胍', '0.5g', ['早 8:00', '晚 18:30']), med(5, '缬沙坦', '80mg', ['早 8:00'])]);
    // "吃药了" on its own is not one of the trigger words of this tool block (it needs 吃了 / 服药 / 打卡 / 已服);
    // the assistant layer maps the spoken phrase onto it. Here use a sentence the block itself recognises.
    const r = await Store.runAgent('我吃了药', 'elder');
    ok(r.reply.indexOf('「缬沙坦」') >= 0 || r.reply.indexOf('「二甲双胍」') >= 0, 'reply names the med: ' + r.reply);
    eq(r.actionBadge, '1/3 次', 'badge counts doses');
    const n = Store.proactiveCheck('elder');                // 08:00, something is still pending and due
    ok(n !== null && n.proactive === 'med', 'proactive nudge appears');
    eq(n.buttons[0].target, '5:0', 'button target = med:dose (' + (n && n.buttons[0].target) + ')');
    kv.set('chats', [n]);                                  // mark it as said
    ok(Store.proactiveCheck('elder') === null, 'the same dose is not nudged twice');
    const again = await Store.runNudgeButton({ label: '一键打卡', act: 'taken', target: '4:0' });   // dose already taken
    eq(Store.takenCount(), 1, 'an already taken dose is not counted twice');
    ok(again.reply === '「二甲双胍」早 8:00 这一顿已经打过卡了，不用重复记。今天还剩 2 顿没吃：早 8:00 缬沙坦、晚 18:30 二甲双胍。', 'reply says which dose is done and what is left: ' + again.reply);
    eq(again.actionBadge, '1/3 次', 'badge is unchanged');
    const old = await Store.runNudgeButton({ label: '一键打卡', act: 'taken', target: '5' });   // old message format
    eq(Store.takenCount(), 2, 'old-format target (med id only) takes the med\'s first pending dose');
    at(19, 0);
    const eve = await Store.runAgent('二甲双胍吃了', 'elder');
    eq(Store.takenCount(), 3, 'named twice-a-day med: its pending evening dose is taken');
    ok(eve.reply.indexOf('「二甲双胍」晚 18:30 这一顿') >= 0, 'reply says which dose: ' + eve.reply);
    const done = await Store.runAgent('缬沙坦吃了', 'elder');
    ok(done.reply.indexOf('全部服完') >= 0, 'nothing left at all: ' + done.reply);
  });

  await test('agent: a named med that is already taken is not swapped for another med', async () => {
    reset([med(4, '二甲双胍', '0.5g', ['早 8:00', '晚 18:30']), med(5, '缬沙坦', '80mg', ['早 8:00'])]);
    Store.markDoseTaken(5, 0);                             // 缬沙坦 done, 二甲双胍 still pending
    const r = await Store.runAgent('缬沙坦吃了', 'elder');
    eq(Store.takenCount(), 1, 'the pending 二甲双胍 doses are left alone');
    eq(r.reply, '「缬沙坦」今天已经打过卡了，不用重复记。今天还剩 2 顿没吃：早 8:00 二甲双胍、晚 18:30 二甲双胍。', 'says it is already taken: ' + r.reply);
    const noname = await Store.runAgent('打卡', 'elder');
    eq(Store.takenCount(), 2, 'no med named: takes the current slot (二甲双胍 morning)');
    ok(noname.reply.indexOf('「二甲双胍」早 8:00 这一顿') >= 0, 'reply names the dose: ' + noname.reply);
  });

  await test('agent: evening nudge has its own key, so it is asked again', async () => {
    reset([med(4, '二甲双胍', '0.5g', ['早 8:00', '晚 18:30'])]);
    Store.markDoseTaken(4, 0);                             // morning taken, so only the evening can be nudged
    at(19, 0);
    const n = Store.proactiveCheck('elder');
    ok(n !== null, 'nudge for the evening dose');
    eq(n.buttons[0].target, '4:1', 'points at dose index 1');
    ok(n.text.indexOf('晚 18:30') >= 0, 'text names the time: ' + n.text);
  });

  await test('rule answers and context describe doses', async () => {
    reset([med(4, '二甲双胍', '0.5g', ['早 8:00', '晚 18:30']), med(5, '缬沙坦', '80mg', ['早 8:00'])]);
    Store.markDoseTaken(4, 0);
    const q = Store.ask('今天吃药了吗');
    ok(q.indexOf('已服药 1/3') >= 0, 'progress counts doses: ' + q);
    ok(q.indexOf('二甲双胍(早 8:00)') >= 0, 'taken dose carries its time');
    ok(q.indexOf('晚 18:30 二甲双胍') >= 0 && q.indexOf('早 8:00 缬沙坦') >= 0, 'pending doses listed with time');
    const how = Store.ask('二甲双胍怎么吃');
    ok(how.indexOf('每天 2 次，早 8:00、晚 18:30 服用') >= 0, 'how-to-take lists every time: ' + how);
    const ctx = Store.elderContext();
    ok(ctx.indexOf('今日用药:1/3次') >= 0 && ctx.indexOf('二甲双胍(早 8:00)') >= 0, 'context for the cloud model: ' + ctx);
  });

  await test('weekly stats: by doses, undo subtracts one', async () => {
    reset([med(4, '二甲双胍', '0.5g', ['早 8:00', '晚 18:30']), med(5, '缬沙坦', '80mg', ['早 8:00'])]);
    Store.takeDueNow();
    Store.markDoseTaken(4, 1);
    Store.undoDoseTaken(5, 0);
    const w = Store.medWeek();
    eq(w.taken, 2, '2 doses net (3 taken - 1 undone)');
    eq(w.expected, 3, 'expected = doses per day x 1 day');
  });

  await test('desktop card snapshot (separate process, own copy of the rule)', async () => {
    reset([med(4, '二甲双胍', '0.5g', ['早 8:00', '晚 18:30']), med(5, '缬沙坦', '80mg', ['早 8:00'])]);
    at(9, 0);
    let s = FormSync.buildSnapshotFromApp();
    eq([s.takenCount, s.totalCount, s.allTaken, s.dueNow, s.dueMedName, s.dueMedTime], [0, 3, false, true, '二甲双胍 0.5g', '当前该吃 · 早 8:00'], 'morning slot');
    kv.set('meds', kv.get('meds').map((m) => Object.assign({}, m, { taken: m.times.map(() => true), takenDay: Store.todayKey() })));
    s = FormSync.buildSnapshotFromApp();
    eq([s.takenCount, s.totalCount, s.allTaken, s.dueMedName, s.dueMedTime], [3, 3, true, '今日药品已服完', '全部完成'], 'everything taken');
    const partial = [med(4, '二甲双胍', '0.5g', ['早 8:00', '晚 18:30']), med(5, '缬沙坦', '80mg', ['早 8:00'])];
    partial[0].taken = [true, false];
    partial[0].takenDay = Store.todayKey();
    partial[1].taken = [true];
    partial[1].takenDay = Store.todayKey();
    kv.set('meds', partial);
    at(17, 0);
    s = FormSync.buildSnapshotFromApp();
    eq([s.takenCount, s.totalCount, s.allTaken, s.dueNow, s.dueMedName, s.dueMedTime], [2, 3, false, false, '二甲双胍 0.5g', '下一次 · 晚 18:30'], 'between doses: next one is the evening dose');
    at(19, 0);
    s = FormSync.buildSnapshotFromApp();
    eq([s.dueNow, s.dueMedTime], [true, '当前该吃 · 晚 18:30'], 'evening dose is due');
  });

  console.log('\n' + pass + ' passed, ' + fail + ' failed');
  process.exit(fail > 0 ? 1 : 0);
})();
