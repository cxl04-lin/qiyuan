// 这一份是从开发工作目录同步来的副本,由 tools/sync-tests.cjs 生成;路径按 tests/_proj.cjs 自己找。
// 用法: node tools/tests/elder-split-test.cjs
// 家人端"切换老人后数据不混杂"的逻辑用例(在电脑上跑,不用手机):common/Store.ets 和 common/SyncService.ets 用 DevEco 自带的
// TypeScript 转成 JS 后在这里执行(别的模块都用桩代替),查的是 2026-12-20 做的"消息 / 告警 / 对话按老人分开":
//   1) 发出去的消息带着"说的是哪位老人"(elderId);旧存档里没带的按发件人 / 正文里的称呼认,认不出来算第一位老人的
//   2) 家人端消息中心、未读数、进页面时弹的横幅只算当前查看的这一位老人;老人端全算
//   3) 标已读、重判周报时不会把别的老人的消息弄丢,也不会把"哪位老人"弄丢
//   4) 另一台设备发来的告警 / 助手对话,说的是别的老人时记到那位老人自己的快照里,不进当前这位老人的数据
//   5) 另一台设备发来的吃药打卡 / 提醒,正看着别的老人时只留档不弹横幅;紧急呼救 / 来电照弹
//   6) 后台拉回来的周报只收当前这位老人的;没写老人名字的旧周报只在只绑了一位老人时收
//   7) "老人手机在线"和点"提醒吃药"后的回执按当前查看的这位老人算(Presence.onlineFor):在线的是另一位老人的手机时不算
// 用法: node xy-elder-split-test.cjs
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

// 什么都肯"是"的桩:取它的任何属性还是它,调用不报错
function anyStub() {
  const fn = function () { return undefined; };
  return new Proxy(fn, {
    get: (_t, p) => (p === Symbol.toPrimitive ? () => '' : anyStub()),
    apply: () => undefined
  });
}

// ---------- 周边的桩(只写用例用得到的那几个) ----------
let reportsOnServer = [];
const DrugServer = {
  fetchReports: async () => reportsOnServer.slice(),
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

// ---------- 把 .ets 转成 JS 并执行 ----------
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
      // 相对路径按"引用它的那个文件"所在的目录算(common/Store.ets 里的 './SyncService' 是 common/SyncService.ets)。
      // 只真加载这两个文件;别的模块里有 ArkUI 的 struct / 装饰器,普通的 TypeScript 转不了,一律用桩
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

// ---------- 两位老人 ----------
const A = { id: '13800000001', name: '张奶奶', age: 72, phone: '13800000001', liveAlone: true, hasSensor: true };
const B = { id: 'elder_李爷爷', name: '李爷爷', age: 75, phone: '', liveAlone: true, hasSensor: true };
function snap(id) {
  return { elderId: id, meds: [], records: [], logs: [], alerts: [], sensors: [], activities: [], contacts: [], chats: [], updatedAt: '2026-12-20 10:00' };
}
function reset(role, active, elders) {
  mem.clear();
  mem.set('role', role);
  mem.set('boundElders', elders);
  mem.set('activeElderId', active.id);
  mem.set('elderName', active.name);
  mem.set('elderAge', active.age);
  mem.set('elderLiveAlone', true);
  mem.set('meds', []);
  mem.set('records', []);
  mem.set('logs', []);
  mem.set('alerts', []);
  mem.set('sensors', []);
  mem.set('activities', []);
  mem.set('contacts', []);
  mem.set('chats', []);
  mem.set('messages', []);
  mem.set('popupMessage', '');
  mem.set('familyName', '女儿 张小雅');
  mem.set('familyRelation', '女儿');
  mem.set('loginPhone', '13900000002');
  const map = {};
  for (const e of elders) { map[e.id] = snap(e.id); }
  mem.set('elderSnapshotsJson', JSON.stringify(map));
  mem.set('notifiedMsgIds', []);
  // Store.init 里登记的两条(这里不调 init,免得它去连 MQTT / 读药库)
  SyncService.setAlertHandler((id, a) => Store.alertForOtherElder(id, a));
  SyncService.setChatHandler((id, m) => Store.chatForOtherElder(id, m));
}
const ids = (list) => list.map((m) => m.id);
const msgIds = () => ids(Store.messages());
const shownIds = () => ids(Store.elderMessages());
function rawMsg(id, elderId, fromRole, toRole, fromName, text, read) {
  const m = { id: id, kind: 'chat', fromRole: fromRole, toRole: toRole, fromName: fromName, text: text, time: '2026-12-20 14:00', read: read, status: 'sent' };
  if (elderId !== null) { m.elderId = elderId; }
  return m;
}
function event(type, payload, elderId) {
  const ev = { id: 'ev_' + Math.random(), from: 'other-phone', role: 'elder', type: type, ts: Date.now(), payload: JSON.stringify(payload) };
  if (elderId !== null) { ev.elderId = elderId; }
  return ev;
}
async function run() {
  const dbg = (tag) => { if (process.env.XY_DEBUG) { console.log('  [debug] ' + tag + ' → ' + JSON.stringify(Store.messages().map((m) => [m.id, m.kind, m.elderId])) + '  popup=' + mem.get('popupMessage')); } };
  // ===== 1. 发出去的消息带着老人编号 =====
  reset('family', A, [A, B]);
  Store.sendMessage('reminder', '该吃药了,请按时服药和打卡');
  dbg('1 发出提醒');
  Store.sendAiChat('今天怎么样', '挺好的');
  Store.raiseAlert('sos', '紧急', '张奶奶主动发起紧急呼救');
  dbg('1 问答 + 紧急');
  const sent = Store.messages();
  eq(sent.every((m) => m.elderId === A.id), true, '1.1 看着张奶奶时发出去的提醒 / 问答 / 紧急消息都记成张奶奶的');
  await Store.switchElder(B.id);
  dbg('1 切到李爷爷');
  Store.sendMessage('reminder', '该吃药了,请按时服药和打卡');
  dbg('1 李爷爷发出提醒');
  eq(Store.messages()[0].elderId, B.id, '1.2 切到李爷爷以后发出去的提醒记成李爷爷的');
  eq(msgIds().length, 4, '1.3 两位老人的消息都在,一条没丢');

  // ===== 2. 消息中心 / 未读数 / 横幅只算当前这位老人 =====
  // 旧存档:没带老人编号的两条
  const oldA = rawMsg('old_a', null, 'elder', 'family', '张奶奶', '14:20 已吃药：氨氯地平', false);
  const oldB = rawMsg('old_b', null, 'elder', 'family', '李爷爷', '李爷爷晚间血压 144/90 偏高', false);
  const oldNoName = rawMsg('old_n', null, 'elder', 'family', '张奶奶', '该吃药了', false);
  Store.messages().length = 0;
  mem.set('messages', [oldA, oldB, oldNoName].concat(Store.messages()));
  eq(Store.msgElderId(oldA), A.id, '2.1 没带编号、发件人是张奶奶 → 张奶奶');
  eq(Store.msgElderId(oldB), B.id, '2.2 没带编号、正文里有李爷爷 → 李爷爷');
  eq(Store.msgElderId(oldNoName), A.id, '2.3 没带编号、认不出来 → 第一位老人(张奶奶)');
  eq(Store.msgElderId(sent[0]), A.id, '2.4 带了编号的按编号');
  const forFamilyB = rawMsg('new_b', B.id, 'elder', 'family', '李爷爷', '15:00 已吃药：硝苯地平', false);
  const forFamilyA = rawMsg('new_a', A.id, 'elder', 'family', '张奶奶', '15:05 已吃药：氨氯地平', false);
  mem.set('messages', [forFamilyB, forFamilyA].concat(Store.messages()));
  // 家人端看李爷爷
  ok(shownIds().indexOf('old_b') >= 0 && shownIds().indexOf('new_b') >= 0, '2.5 看李爷爷时,他的消息都在');
  ok(shownIds().indexOf('old_a') < 0 && shownIds().indexOf('new_a') < 0 && shownIds().indexOf('old_n') < 0,
    '2.6 看李爷爷时,张奶奶的消息(带编号的、按称呼认出来的、认不出来的)都不在列表里 → ' + JSON.stringify(shownIds()));
  Store.checkIncoming();
  const pop1 = JSON.parse(mem.get('popupMessage') || 'null');
  eq(pop1 === null ? '' : pop1.id, 'new_b', '2.7 看李爷爷时进页面弹的是李爷爷的未读,不是张奶奶的');
  eq(Store.unreadCount(), 2, '2.8 未读数只算李爷爷的(旧的一条 + 新的一条)');
  // 切回张奶奶
  await Store.switchElder(A.id);
  ok(shownIds().indexOf('old_a') >= 0 && shownIds().indexOf('new_a') >= 0 && shownIds().indexOf('old_n') >= 0, '2.9 切回张奶奶,他的消息(含认不出来的那条)都回来了');
  ok(shownIds().indexOf('old_b') < 0 && shownIds().indexOf('new_b') < 0, '2.10 切回张奶奶,李爷爷的不在列表里');
  Store.checkIncoming();
  const pop2 = JSON.parse(mem.get('popupMessage') || 'null');
  eq(pop2 === null ? '' : pop2.id, 'new_a', '2.11 切回张奶奶后弹的是张奶奶的未读');
  // 老人端:全算
  mem.set('role', 'elder');
  eq(shownIds().length, Store.messages().length, '2.12 老人端不分老人,消息全在');
  mem.set('role', 'family');

  // ===== 3. 标已读不丢别的老人的消息,也不丢"哪位老人" =====
  await Store.switchElder(B.id);
  const before = msgIds().length;
  Store.markMessageRead('new_b');
  eq(msgIds().length, before, '3.1 标已读后消息总数不变(别的老人的还在)');
  const after = Store.messages().filter((m) => m.id === 'new_b')[0];
  eq([after.read, after.elderId], [true, B.id], '3.2 标已读后"哪位老人"还带着');
  eq(Store.unreadCount(), 1, '3.3 未读数跟着少一');

  // ===== 4. 另一台设备发来的告警 / 对话按老人归档 =====
  reset('family', B, [A, B]);
  const alertA = { id: 1, type: 'health', level: '关注', time: '2026-12-20 15:10', content: '张奶奶晚间血压 144/90 偏高', status: 'pending', handler: '', method: '' };
  const alertB = { id: 2, type: 'health', level: '关注', time: '2026-12-20 15:11', content: '血压 150/95 偏高,建议复测', status: 'pending', handler: '', method: '' };
  SyncService.applyEvent(event('alert', alertA, A.id));
  eq(mem.get('alerts').length, 0, '4.1 张奶奶的告警没进李爷爷的告警列表');
  const snapA = JSON.parse(mem.get('elderSnapshotsJson'))[A.id];
  eq(snapA.alerts.length, 1, '4.2 张奶奶的告警记到了张奶奶自己的快照里');
  SyncService.applyEvent(event('alert', alertB, B.id));
  SyncService.applyEvent(event('alert', { id: 3, type: 'inactivity', level: '关注', time: 'x', content: '超过2小时无活动', status: 'pending', handler: '', method: '' }, null));
  eq(mem.get('alerts').length, 2, '4.3 李爷爷的告警、对面旧版 App 没带编号的告警,照旧记到当前这位(李爷爷)名下');
  const chatA = { role: 'me', text: '张奶奶问:今天吃什么' };
  const chatB = { role: 'me', text: '李爷爷问:血压药怎么吃' };
  SyncService.applyEvent(event('chat', chatA, A.id));
  SyncService.applyEvent(event('chat', chatB, B.id));
  eq(mem.get('chats').map((c) => c.text), ['李爷爷问:血压药怎么吃'], '4.4 张奶奶的对话进了张奶奶的快照,李爷爷的对话留在当前');
  eq(JSON.parse(mem.get('elderSnapshotsJson'))[A.id].chats.length, 1, '4.5 张奶奶快照里有她那段对话');
  eq(Store.alertForOtherElder('not-bound', alertA), false, '4.6 本机没绑的老人:不往任何快照里记,返回 false(调用方照旧记当前)');
  eq(Store.alertForOtherElder(undefined, alertA), false, '4.7 没带编号:返回 false');
  eq(Store.alertForOtherElder(B.id, alertA), false, '4.8 说的就是当前这位:返回 false');
  await Store.switchElder(A.id);
  eq(mem.get('alerts').map((a) => a.content), ['张奶奶晚间血压 144/90 偏高'], '4.9 切到张奶奶,看到的是她自己那条告警(李爷爷的两条不在)');
  eq(mem.get('chats').map((c) => c.text), ['张奶奶问:今天吃什么'], '4.10 切到张奶奶,对话是她自己的');

  // ===== 5. 另一台设备的吃药打卡 / 提醒:正看着别人时只留档不弹;紧急 / 来电照弹 =====
  reset('family', B, [A, B]);
  const takenA = { id: 't_a', kind: 'medTaken', fromRole: 'elder', toRole: 'family', fromName: '张奶奶', text: '14:20 已吃药：氨氯地平', time: '14:20', read: false, status: 'sent', elderId: A.id };
  SyncService.applyEvent(event('message', takenA, A.id));
  dbg('5 张奶奶的打卡');
  eq(mem.get('popupMessage'), '', '5.1 看李爷爷时张奶奶的吃药打卡不弹横幅');
  ok(msgIds().indexOf('t_a') >= 0, '5.2 但是留档了(切到张奶奶能看到)');
  const remA = { id: 'r_a', kind: 'reminder', fromRole: 'elder', toRole: 'family', fromName: '张奶奶', text: '该吃药了', time: '14:30', read: false, status: 'sent' };
  SyncService.applyEvent(event('message', remA, A.id));
  eq(mem.get('popupMessage'), '', '5.3 对面旧版 App 没带编号的提醒,靠同步事件上的编号认出来是张奶奶的,不弹');
  eq(Store.messages().filter((m) => m.id === 'r_a')[0].elderId, A.id, '5.4 旧版发来的消息补上了老人编号');
  const takenB = { id: 't_b', kind: 'medTaken', fromRole: 'elder', toRole: 'family', fromName: '李爷爷', text: '14:40 已吃药：硝苯地平', time: '14:40', read: false, status: 'sent', elderId: B.id };
  mem.set('popupMessage', '');
  SyncService.applyEvent(event('message', takenB, B.id));
  eq(JSON.parse(mem.get('popupMessage') || 'null').id, 't_b', '5.5 李爷爷自己的吃药打卡照弹');
  const sosA = { id: 's_a', kind: 'sos', fromRole: 'elder', toRole: 'family', fromName: '张奶奶', text: '张奶奶主动发起紧急呼救', time: '14:50', read: false, status: 'incoming', elderId: A.id };
  mem.set('popupMessage', '');
  SyncService.applyEvent(event('message', sosA, A.id));
  eq(JSON.parse(mem.get('popupMessage') || 'null').id, 's_a', '5.6 张奶奶的紧急呼救:虽然正看着李爷爷,照弹');
  const callA = { id: 'c_a', kind: 'call', fromRole: 'elder', toRole: 'family', fromName: '张奶奶', text: '电话呼叫', time: '14:51', read: false, status: 'incoming', elderId: A.id };
  mem.set('popupMessage', '');
  SyncService.applyEvent(event('message', callA, A.id));
  eq(JSON.parse(mem.get('popupMessage') || 'null').id, 'c_a', '5.7 张奶奶的来电:照弹');
  const legacyNoId = { id: 'l_a', kind: 'medTaken', fromRole: 'elder', toRole: 'family', fromName: '张奶奶', text: '已吃药', time: '14:52', read: false, status: 'sent' };
  mem.set('popupMessage', '');
  SyncService.applyEvent(event('message', legacyNoId, null));
  eq(JSON.parse(mem.get('popupMessage') || 'null').id, 'l_a', '5.8 完全认不出是哪位老人的旧消息:照旧弹(宁多勿漏)');

  // ===== 6. 后台的周报只收当前这位老人的 =====
  reset('family', B, [A, B]);
  const rep = (id, elder) => ({ id: id, fromPhone: '13900000009', fromName: '儿子 张志强', toFamily: '女儿 张小雅', elderName: elder, summary: '本周平均 138/85', detail: '…', time: '2026-12-20 09:00' });
  reportsOnServer = [rep('rep_a', '张奶奶'), rep('rep_b', '李爷爷'), rep('rep_x', '')];
  await Store.pullSharedReports();
  eq(Store.messages().map((m) => m.id), ['rep_b'], '6.1 看李爷爷:只收李爷爷的周报,张奶奶的和没写名字的都不收');
  eq(Store.messages()[0].elderId, B.id, '6.2 收进来的周报带着李爷爷的编号');
  await Store.switchElder(A.id);
  await Store.pullSharedReports();
  ok(msgIds().indexOf('rep_a') >= 0 && msgIds().indexOf('rep_x') < 0, '6.3 切到张奶奶:收张奶奶的;绑了两位老人时没写名字的那份还是不收 → ' + JSON.stringify(msgIds()));
  reset('family', A, [A]);
  await Store.pullSharedReports();
  ok(msgIds().indexOf('rep_x') >= 0, '6.4 只绑了一位老人(张奶奶)时,没写名字的旧周报就是他的,收');

  // ===== 7. "老人手机在不在"按当前查看的这位老人算 =====
  const { Presence } = load('common/Presence.ets');
  Presence.linked = true;
  Presence.lastSeen.clear();
  Presence.roles.clear();
  Presence.names.clear();
  Presence.lastSeen.set('peerA', Date.now());
  Presence.roles.set('peerA', 'elder');
  Presence.names.set('peerA', '张奶奶');
  eq(Presence.onlineFor('张奶奶'), true, '7.1 张奶奶的手机在线 → 看张奶奶时算在线');
  eq(Presence.onlineFor('李爷爷'), false, '7.2 看李爷爷时不算在线(在线的是张奶奶的手机)');
  Presence.lastSeen.set('peerOld', Date.now());
  Presence.roles.set('peerOld', 'elder');
  Presence.names.set('peerOld', '');
  eq(Presence.onlineFor('李爷爷'), true, '7.3 对面是没报称呼的旧版本:照旧算在线');
  Presence.lastSeen.delete('peerOld');
  Presence.lastSeen.set('peerFam', Date.now());
  Presence.roles.set('peerFam', 'family');
  Presence.names.set('peerFam', '女儿 张小雅');
  eq(Presence.onlineFor('李爷爷'), false, '7.4 在线的是家人手机:不算');
  Presence.lastSeen.delete('peerFam');
  Presence.linked = false;
  eq(Presence.onlineFor('张奶奶'), false, '7.5 自己没连上中转:不算');
  Presence.linked = true;
  reset('family', A, [A, B]);
  ok(Store.remindHint().indexOf('已送到') === 0, '7.6 看张奶奶、张奶奶的手机在线:点提醒后的回执说已送到 → ' + Store.remindHint());
  reset('family', B, [A, B]);
  ok(Store.remindHint().indexOf('不在线') >= 0, '7.7 看李爷爷、只有张奶奶的手机在线:回执说老人手机不在线 → ' + Store.remindHint());

  console.log(`\n家人端按老人分数据:通过 ${pass} 项,失败 ${fail} 项`);
  process.exit(fail === 0 ? 0 : 1);
}
run().catch((e) => { console.log('用例自己出错了:', e && e.stack ? e.stack : e); process.exit(2); });
