// 这一份是从开发工作目录同步来的副本,由 tools/sync-tests.cjs 生成;路径按 tests/_proj.cjs 自己找。
// 用法: node tools/tests/bp-test.cjs
// Logic test for the Bluetooth blood pressure code in common/BleBp.ets of the 颐安守护 app.
// Runs on the PC without a phone: BleBp.ets is transpiled with DevEco's bundled TypeScript and executed in Node against
// a fake BLE stack. The scan packets and the GATT tables used here were recorded from real devices on 2026-12-17
// (米家智能电子血压计 ihealth.bpm.bpx1 = private Xiaomi protocol, no standard blood pressure service).
// Usage: node bp-logic-test.cjs
'use strict';
const fs = require('fs');
const ts = require(require('./_proj.cjs').typescript());
const SRC = (require('./_proj.cjs').root() + '/entry/src/main/ets/common/BleBp.ets');

// ---------- fake BLE stack ----------
const SVC_BP = '00001810-0000-1000-8000-00805F9B34FB';
const CH_BPM = '00002A35-0000-1000-8000-00805F9B34FB';
const CCC = '00002902-0000-1000-8000-00805F9B34FB';
const hex = (s) => { const u = new Uint8Array(s.length / 2); for (let i = 0; i < u.length; i++) { u[i] = parseInt(s.substr(i * 2, 2), 16); } return u; };
const buf = (s) => hex(s).buffer;

const fake = {
  rejectNull: false,     // 装成另一台手机:传 null 也被拒
  rejectEmpty: true,     // 这台 API 26 的真机:空数组 [] 被拒(401)
  factory: null,         // (id) => 假设备
  scans: [], stopped: 0, device: null, listeners: {},
};
const ble = {
  ScanDuty: { SCAN_MODE_LOW_LATENCY: 2, SCAN_MODE_LOW_POWER: 0 }, MatchMode: { MATCH_MODE_AGGRESSIVE: 1 }, PhyType: { PHY_LE_ALL_SUPPORTED: 255 },
  on: (ev, cb) => { fake.listeners[ev] = cb; },
  off: (ev) => { delete fake.listeners[ev]; },
  startBLEScan: (filters, opts) => {
    fake.scans.push({ filters: filters === null ? 'null' : JSON.stringify(filters), opts: opts });
    if ((filters === null && fake.rejectNull) || (Array.isArray(filters) && filters.length === 0 && fake.rejectEmpty)) {
      throw { code: 401, message: 'BussinessError 401: Invalid parameter.' };
    }
  },
  stopBLEScan: () => { fake.stopped++; },
  createGattClientDevice: (id) => { fake.device = fake.factory(id); return fake.device; },
};
const kits = {
  '@kit.ConnectivityKit': { access: { BluetoothState: { STATE_ON: 1, STATE_BLE_ON: 2 }, getState: () => 1 }, ble: ble,
    constant: { ProfileConnectionState: { STATE_DISCONNECTED: 0, STATE_CONNECTING: 1, STATE_CONNECTED: 2 } } },
  '@kit.BasicServicesKit': {},
  '@kit.AbilityKit': { abilityAccessCtrl: {}, Permissions: {} },
  '@kit.PerformanceAnalysisKit': { hilog: { info: () => {} } },
  './PermissionUtil': { PermissionUtil: { request: async () => true } },
};
function req(name) {
  if (kits[name]) { return kits[name]; }
  throw new Error('unexpected import ' + name);
}

// MiBeacon.ets 也是纯逻辑,照样转译后给 BleBp 用
const miCode = ts.transpileModule(fs.readFileSync((require('./_proj.cjs').root() + '/entry/src/main/ets/common/MiBeacon.ets'), 'utf8'), {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
}).outputText;
const miMod = { exports: {} };
new Function('require', 'module', 'exports', miCode)(req, miMod, miMod.exports);
kits['./MiBeacon'] = miMod.exports;

const code = ts.transpileModule(fs.readFileSync(SRC, 'utf8'), {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
}).outputText;
const mod = { exports: {} };
new Function('require', 'module', 'exports', code)(req, mod, mod.exports);
const BpBle = mod.exports.BpBle;
const parseBpm = mod.exports.parseBpm;

// ---------- a fake GATT device ----------
function char(svc, uuid, props, value) {
  return { serviceUuid: svc, characteristicUuid: uuid, characteristicValue: value || new ArrayBuffer(0), descriptors: [], properties: props };
}
function ind(c) { c.descriptors.push({ serviceUuid: c.serviceUuid, characteristicUuid: c.characteristicUuid, descriptorUuid: CCC, descriptorValue: hex('0000').buffer }); return c; }
const P = { read: true, write: false, writeNoResponse: false, notify: false, indicate: false };
const props = (o) => Object.assign({}, P, o);
function fakeDevice(services) {
  const d = { services: services, ev: {}, subs: [], reads: 0, disconnected: false, closed: false };
  d.on = (ev, cb) => { d.ev[ev] = cb; };
  d.off = (ev) => { delete d.ev[ev]; };
  d.connect = () => { setTimeout(() => { if (d.ev.BLEConnectionStateChange) { d.ev.BLEConnectionStateChange({ state: 2, reason: 0 }); } }, 0); };
  d.disconnect = () => { d.disconnected = true; setTimeout(() => { if (d.ev.BLEConnectionStateChange) { d.ev.BLEConnectionStateChange({ state: 0, reason: 0 }); } }, 0); };
  d.close = () => { d.closed = true; };
  d.setBLEMtu = async () => { if (d.ev.BLEMtuChange) { d.ev.BLEMtuChange(247); } return 247; };
  d.getServices = async () => services;
  d.readCharacteristicValue = async (c) => { d.reads++; return c; };
  d.readDescriptorValue = async (x) => x;
  d.setCharacteristicChangeNotification = async (c, on) => { d.subs.push([c.characteristicUuid, 'N', on]); };
  d.setCharacteristicChangeIndication = async (c, on) => { d.subs.push([c.characteristicUuid, 'I', on]); };
  return d;
}
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// 2026-12-17 从米家智能电子血压计(ihealth.bpm.bpx1)上读下来的真实清单
const MI_SERVICES = [
  { serviceUuid: '00001801-0000-1000-8000-00805F9B34FB', isPrimary: true, characteristics: [ind(char('00001801-0000-1000-8000-00805F9B34FB', '00002A05-0000-1000-8000-00805F9B34FB', props({ indicate: true })))] },
  { serviceUuid: '00001800-0000-1000-8000-00805F9B34FB', isPrimary: true, characteristics: [char('00001800-0000-1000-8000-00805F9B34FB', '00002A00-0000-1000-8000-00805F9B34FB', props({}), buf('696865616c74682e62706d2e62707831'))] },
  { serviceUuid: '0000FE95-0000-1000-8000-00805F9B34FB', isPrimary: true, characteristics: [
    char('0000FE95-0000-1000-8000-00805F9B34FB', '00000004-0000-1000-8000-00805F9B34FB', props({}), buf('322e302e315f3030303500000000000000000000')),
    ind(char('0000FE95-0000-1000-8000-00805F9B34FB', '00000010-0000-1000-8000-00805F9B34FB', props({ writeNoResponse: true, notify: true }))),
    ind(char('0000FE95-0000-1000-8000-00805F9B34FB', '00000017-0000-1000-8000-00805F9B34FB', props({ write: true, notify: true }))),
    ind(char('0000FE95-0000-1000-8000-00805F9B34FB', '00000018-0000-1000-8000-00805F9B34FB', props({ writeNoResponse: true, notify: true }))),
    ind(char('0000FE95-0000-1000-8000-00805F9B34FB', '00000019-0000-1000-8000-00805F9B34FB', props({ writeNoResponse: true, notify: true }))),
    ind(char('0000FE95-0000-1000-8000-00805F9B34FB', '0000001A-0000-1000-8000-00805F9B34FB', props({ writeNoResponse: true, notify: true }))),
    ind(char('0000FE95-0000-1000-8000-00805F9B34FB', '0000001B-0000-1000-8000-00805F9B34FB', props({ writeNoResponse: true, notify: true }))),
  ] },
  { serviceUuid: '00000100-0065-6C62-2E74-6F696D2E696D', isPrimary: true, characteristics: [
    char('00000100-0065-6C62-2E74-6F696D2E696D', '00000101-0065-6C62-2E74-6F696D2E696D', props({ write: true })),
    ind(char('00000100-0065-6C62-2E74-6F696D2E696D', '00000102-0065-6C62-2E74-6F696D2E696D', props({ notify: true }))),
  ] },
];
// 一台支持标准血压服务的血压计(A&D UA-651BLE 这一类):0x1810 里读数特征 0x2A35,用"指示"上报
const STD_SERVICES = [
  { serviceUuid: '00001800-0000-1000-8000-00805F9B34FB', isPrimary: true, characteristics: [char('00001800-0000-1000-8000-00805F9B34FB', '00002A00-0000-1000-8000-00805F9B34FB', props({}), buf('4144313233'))] },
  { serviceUuid: SVC_BP, isPrimary: true, characteristics: [
    ind(char(SVC_BP, CH_BPM, props({ indicate: true }))),
    char(SVC_BP, '00002A49-0000-1000-8000-00805F9B34FB', props({}), buf('01')),
  ] },
  { serviceUuid: '0000180F-0000-1000-8000-00805F9B34FB', isPrimary: true, characteristics: [char('0000180F-0000-1000-8000-00805F9B34FB', '00002A19-0000-1000-8000-00805F9B34FB', props({ notify: true }), buf('5a'))] },
];

// 真实的广播包(2026-12-17 手机上扫到的)。ADV_MI_BP 是心跳帧:带设备地址、不带数据
const ADV_MI_BP = '0201060f1695fe3058b81f005278801a1798081109696865616c74682e62706d2e62707831';
const ADV_APPLE = '07ff4c0012020002';
const ADV_EDIFIER = '0201060bffe007c824785684980200030300ad0c094544494649455220424c45';
// 米家血压计的测量帧(开源实现的向量,密钥 KEY_VEC、地址 MAC_VEC)。带地址的那帧帧里有地址,不带的要靠绑定里存的地址
const KEY_VEC = '00112233445566778899aabbccddeeff';
const MAC_VEC = '8C:D0:B2:11:22:33';
// 把一段米家信标包成完整的广播:标志 + 服务数据(长度 = 类型 1 + UUID 2 + 数据)
const miAdv = (sd) => '02011a' + (3 + sd.length / 2).toString(16).padStart(2, '0') + '16' + '95fe' + sd;
const FRAME_MI_MAC = miAdv('5850b81f07332211b2d08cd9937222f85a1b7d6b5fd482a1b2c3124ab447');
const FRAME_MI_NO = miAdv('4850b81f07d9937222f85a1b7d6b5fd482a1b2c3124ab447');
const FRAME_MI_IRR = miAdv('4850b81f07d9937222f85a1b8f6b57ab83a1b2c3fc9a5164');
const FRAME_MI_BAD = miAdv('4850b81f07d9937222f85a1b7d6b5fd482a1b2c3124ab4b8');
const FRAME_MI_HIGH = miAdv('4850b81f07d9937222f85a1b276a5fd482a1b2c34c6a927b');
function result(id, name, rssi, adv, svcs) {
  return { deviceId: id, deviceName: name, rssi: rssi, data: buf(adv), connectable: true, serviceUuids: svcs || [] };
}

// ---------- test helpers ----------
let pass = 0;
let fail = 0;
function eq(actual, expected, label) {
  const a = JSON.stringify(actual);
  const b = JSON.stringify(expected);
  if (a === b) { pass++; console.log('  ok   ' + label); } else { fail++; console.log('  FAIL ' + label + '\n         got      ' + a + '\n         expected ' + b); }
}
async function test(name, fn) {
  console.log('\n== ' + name);
  try { await fn(); } catch (e) { fail++; console.log('  FAIL threw: ' + (e && e.stack ? e.stack.split('\n').slice(0, 4).join(' | ') : e)); }
}
function harness() {
  const h = { found: [], status: [], readings: [], macs: [], binds: [] };
  h.cbs = {
    onFound: (p) => { h.found.push(p.map((q) => q.name || q.id.replace(/:/g, '').slice(-4))); h.last = p; },
    onStatus: (s) => { h.status.push(s); },
    onReading: (r) => { h.readings.push(r); },
    onMac: (m) => { h.macs.push(m); },
    onNeedBind: (why) => { h.binds.push(why); },
  };
  return h;
}
async function connected(services, id, name, cbs) {
  // 走一遍完整的"连上 → 读服务 → 订阅",等它做完。回调平时是 scan() 存进去的,这里直接放进去
  BpBle.cbs = cbs || null;
  fake.factory = () => fakeDevice(services);
  fake.device = null;
  BpBle.connect(id || 'AA:BB:CC:00:00:01', name || '');
  for (let i = 0; i < 40; i++) { await sleep(5); if (BpBle.svcCount > 0) { break; } }
  await sleep(20);
  return fake.device;
}

(async () => {
  await test('标准血压读数(0x2A35)的解析', async () => {
    eq(parseBpm(buf('04780050005a004e00')), { sys: 120, dia: 80, hr: 78, irregular: false }, 'mmHg + 心率:120/80,心率 78');
    eq(parseBpm(buf('00780050005a00')), { sys: 120, dia: 80, hr: 0, irregular: false }, '没有心率时心率记 0');
    eq(parseBpm(buf('0110000b000d00')), { sys: 120, dia: 83, hr: 0, irregular: false }, 'kPa 换算成 mmHg(16.0 kPa = 120,11 kPa ≈ 83)');
    eq(parseBpm(buf('06780050005a00' + 'e907' + '04' + '0f' + '08' + '1e' + '00' + '3200')), { sys: 120, dia: 80, hr: 50, irregular: false }, '带时间戳(2021-04-15 08:30:00)时心率在时间戳后面');
    eq(parseBpm(buf('08780050005a0005')), { sys: 120, dia: 80, hr: 0, irregular: false }, '带用户号、不带心率');
    eq(parseBpm(buf('0078')), null, '数据太短不算');
    eq(parseBpm(buf('0007ff50005a00')), null, '高压是"无效"值不算');
    eq(parseBpm(buf('00000000005a00')), null, '全是 0 不算');
    eq(parseBpm(buf('00c80050005a00')), { sys: 200, dia: 80, hr: 0, irregular: false }, '高压 200 也能表示');
    eq(parseBpm(buf('007d05005900')), null, '高压 1405、低压上亿:人不可能的数不填');
    eq(parseBpm(buf('00140028005a00')), null, '高压 20、低压 40:太低也不填');
  });

  await test('认广播包:米家信标', async () => {
    eq(BpBle.hasMiBeacon(buf(ADV_MI_BP)), true, '米家血压计的广播:有');
    eq(BpBle.hasMiBeacon(buf(ADV_APPLE)), false, '苹果的广播:没有');
    eq(BpBle.hasMiBeacon(buf(ADV_EDIFIER)), false, '漫步者耳机的广播:没有');
    eq(BpBle.hasMiBeacon(buf('021695fe')), false, '只有 UUID、没有信标内容:不算有');
    eq(BpBle.hasMiBeacon(buf('051695fe30')), false, '广播被截断、读不出完整的服务数据:没有,也不报错');
    eq(BpBle.hasMiBeacon(buf('030295fe')), false, '0x02 类型不是服务数据:没有');
    eq(BpBle.hasMiBeacon(buf('')), false, '空广播:没有,也不报错');
  });

  await test('扫描:过滤条件的写法按顺序试', async () => {
    const h = harness();
    fake.scans = []; fake.stopped = 0; fake.rejectNull = false; fake.rejectEmpty = true;
    BpBle.scan(10, false, h.cbs);
    eq(fake.scans.map((s) => s.filters), ['null'], '这台手机:传 null 就能扫,不再往下试');
    eq(h.status[0], '正在找附近的血压计…', '状态:正在找');
    eq(fake.scans[0].opts.dutyMode, 2, '扫描用低延迟模式');
    fake.rejectNull = true;
    BpBle.scan(10, false, h.cbs);
    eq(fake.scans.map((s) => s.filters), ['null', 'null', '[]', '[{}]'], '换成连 null 也拒的手机:接着试 []、再试空条件');
    eq(h.status[h.status.length - 1], '正在找附近的血压计…', '状态:正在找');
    fake.rejectEmpty = false;
    BpBle.scan(10, false, h.cbs);
    eq(fake.scans.slice(-2).map((s) => s.filters), ['null', '[]'], '哪台手机收 [] 就停在 []');
    const orig = ble.startBLEScan;
    ble.startBLEScan = () => { throw { code: 401, message: 'Invalid parameter.' }; };
    BpBle.scan(10, false, h.cbs);
    ble.startBLEScan = orig;
    eq(h.status[h.status.length - 1], '扫描失败，请确认手机蓝牙已打开', '四种写法都被拒:提示扫描失败');
    BpBle.release();
    eq(fake.stopped > 0 && fake.listeners.BLEDeviceFind === undefined, true, '收工:停扫、注销监听');
    fake.rejectNull = false; fake.rejectEmpty = true;
  });

  await test('扫描结果:像血压计的排前面,认出米家的', async () => {
    const h = harness();
    BpBle.setMiBind('', '');
    BpBle.scan(10, false, h.cbs);
    fake.listeners.BLEDeviceFind([
      result('11:22:33:00:00:AA', '', -48, ADV_APPLE),
      result('11:22:33:00:00:BB', 'LAPTOP-E75QMNJV', -85, ADV_EDIFIER),
    ]);
    eq(h.found[0], ['LAPTOP-E75QMNJV', '00AA'], '有名字的在前,没名字的在后');
    fake.listeners.BLEDeviceFind([result('11:22:33:00:00:CC', 'UA-651BLE', -90, ADV_EDIFIER, [SVC_BP.toLowerCase()])]);
    const ua = h.last.find((q) => q.name === 'UA-651BLE');
    eq([ua.std, ua.likely, ua.mi, ua.bpx1], [true, true, false, false], '广播里带标准血压服务的:认成标准协议、像血压计');
    eq(h.last[0].name, 'UA-651BLE', '标准血压计排最前,别的都在后面');
    BpBle.release();
  });

  await test('别的米家设备(从清单里点了去连):如实说读不到,然后断开', async () => {
    const h = harness();
    const dev = await connected(MI_SERVICES, '78:50:39:4F:B1:01', 'ihealth.bpm.bpx1', h.cbs);
    eq(h.status[0], '正在连接血压计…', '状态:正在连接');
    eq(h.status.indexOf('已连接，正在读取它的服务…') >= 0, true, '连上后先读服务');
    eq([BpBle.svcCount, BpBle.chCount, BpBle.std, BpBle.mi], [4, 11, false, true], '读到 4 个服务 11 个特征:不是标准协议,是米家的');
    eq(dev.subs.length, 8, '8 个会上报的特征都订阅了');
    eq(BpBle.linked, false, '不算"已连接"(按钮回到"连接")');
    eq(h.status[h.status.length - 1], '米家血压计只传米家 App，这里读不到。请照屏幕上的数字填在下面', '提示:读不到,照屏幕填');
    eq(h.status.some((s) => s.indexOf('现在测一次血压') >= 0), false, '不会让人白等着去测');
    await sleep(1700);
    eq([dev.disconnected, dev.closed], [true, true], '说完就断开');
    eq(h.status[h.status.length - 1].indexOf('米家血压计') === 0, true, '断开不会把提示盖掉');
    BpBle.cbs = null;
  });

  await test('连上标准血压计:测完自动填', async () => {
    const h = harness();
    const dev = await connected(STD_SERVICES, 'AA:BB:CC:00:00:02', 'UA-651BLE', h.cbs);
    eq([BpBle.svcCount, BpBle.chCount, BpBle.std, BpBle.mi, BpBle.linked], [3, 4, true, false, true], '认出标准血压服务,算已连接');
    eq(dev.subs.map((s) => s[0].slice(4, 8) + s[1]), ['2A35I', '2A19N'], '订阅了读数(指示)和电量(通知)');
    eq(h.status[h.status.length - 1], '已连接血压计，现在可以开始测，测完会自动填进来', '状态:可以开始测');
    dev.ev.BLECharacteristicChange({ serviceUuid: SVC_BP, characteristicUuid: CH_BPM, characteristicValue: buf('048c005a0050005000') });
    eq(h.readings, [{ sys: 140, dia: 90, hr: 80, irregular: false }], '测完:140/90,心率 80 填进来');
    eq(BpBle.rxCount, 1, '记了一条上报');
    dev.ev.BLECharacteristicChange({ serviceUuid: SVC_BP, characteristicUuid: CH_BPM, characteristicValue: buf('000000000000') });
    eq(h.readings.length, 1, '无效读数不填');
    eq(h.status[h.status.length - 1], '血压计报了一次无效读数，请重新测一次', '提示重测');
    dev.ev.BLECharacteristicChange({ serviceUuid: '0000180F-0000-1000-8000-00805F9B34FB', characteristicUuid: '00002A19-0000-1000-8000-00805F9B34FB', characteristicValue: buf('5a') });
    eq(h.readings.length, 1, '别的特征(电量)上报不当成血压');
    BpBle.disconnect();
    await sleep(20);
    eq([dev.disconnected, BpBle.linked], [true, false], '主动断开');
    BpBle.cbs = null;
  });

  const bpx1 = () => BpBle.peers.find((q) => q.bpx1);

  await test('米家血压计(听广播):没绑定时,听到心跳就提示先绑定', async () => {
    const h = harness();
    fake.scans = []; fake.stopped = 0; fake.device = null;
    BpBle.setMiBind('', '');
    BpBle.scan(20, true, h.cbs);
    eq(h.status[0], '正在找附近的血压计…', '没绑定:状态是正在找');
    fake.listeners.BLEDeviceFind([result('11:22:33:00:00:AA', '', -48, ADV_APPLE), result('11:22:33:00:00:BB', 'EDIFIER BLE', -70, ADV_EDIFIER)]);
    eq(fake.device, null, '别的设备再强也不连');
    const before = fake.stopped;
    fake.listeners.BLEDeviceFind([result('78:50:39:4F:B1:01', 'ihealth.bpm.bpx1', -82, ADV_MI_BP)]);
    eq(h.macs, ['98:17:1A:80:78:52'], '从心跳里认出设备地址,交给页面存起来');
    eq(h.binds, ['none'], '告诉页面:要先绑定');
    eq(fake.device, null, '不去连它(连上也读不到)');
    eq(fake.stopped > before, true, '提示绑定时就停扫,不白耗电');
    eq(h.status[h.status.length - 1], '找到了米家血压计，要先绑定一次才能自动读数', '状态:先绑定');
    eq([bpx1().name, bpx1().likely, bpx1().std], ['ihealth.bpm.bpx1', true, false], '清单里认出它是米家血压计');
    fake.listeners.BLEDeviceFind([result('78:50:39:4F:B1:01', 'ihealth.bpm.bpx1', -82, ADV_MI_BP)]);
    eq(h.binds.length, 1, '后面的心跳帧不重复报');
    BpBle.cbs = null;
  });

  await test('米家血压计(听广播):绑定了密钥,测完自动填', async () => {
    const h = harness();
    fake.scans = []; fake.stopped = 0; fake.device = null;
    BpBle.setMiBind('', KEY_VEC);
    BpBle.scan(180, true, h.cbs);
    eq(h.status[0], '正在等血压计…请开机并按它的按钮开始测（最多等 3 分钟）', '绑定了:状态是在等读数');
    fake.listeners.BLEDeviceFind([result('78:50:39:4F:B1:01', 'ihealth.bpm.bpx1', -82, ADV_MI_BP)]);
    eq(h.status[h.status.length - 1], '已找到血压计。现在按血压计上的按钮开始测，测完自动填进来', '心跳:已找到');
    eq(BpBle.scanning, true, '继续听着');
    // 测量帧:它一连发好几帧一样的
    for (let i = 0; i < 3; i++) {
      fake.listeners.BLEDeviceFind([result('78:50:39:4F:B1:01', '', -80, FRAME_MI_MAC)]);
    }
    eq(h.readings, [{ sys: 118, dia: 80, hr: 56, irregular: false }], '读数 118/80,心率 56,只报一次');
    eq(h.status[h.status.length - 1], '收到血压计的读数了，核对后点保存', '状态:收到了');
    eq(BpBle.scanning, false, '收到第一帧就停扫');
    eq(fake.device, null, '全程没有去连它');
    BpBle.cbs = null;
  });

  await test('米家血压计(听广播):地址存过了,没等到心跳也能解', async () => {
    const h = harness();
    fake.device = null;
    BpBle.setMiBind(MAC_VEC, KEY_VEC);
    BpBle.scan(180, true, h.cbs);
    fake.listeners.BLEDeviceFind([result('78:50:39:4F:B1:01', '', -80, FRAME_MI_NO)]);
    eq(h.readings, [{ sys: 118, dia: 80, hr: 56, irregular: false }], '帧里不带地址:用绑定时存的地址解出来');
    BpBle.setMiBind(MAC_VEC, KEY_VEC);
    BpBle.scan(180, true, h.cbs);
    fake.listeners.BLEDeviceFind([result('78:50:39:4F:B1:01', '', -80, FRAME_MI_IRR)]);
    eq(h.readings[1], { sys: 132, dia: 88, hr: 71, irregular: true }, '标志位 bit0 = 心律不齐');
    BpBle.cbs = null;
  });

  await test('米家血压计(听广播):密钥不对 / 没地址 / 数离谱', async () => {
    const h = harness();
    fake.device = null;
    BpBle.setMiBind(MAC_VEC, 'ffeeddccbbaa99887766554433221100');
    BpBle.scan(180, true, h.cbs);
    fake.listeners.BLEDeviceFind([result('78:50:39:4F:B1:01', '', -80, FRAME_MI_NO)]);
    eq(h.readings.length, 0, '密钥不对:不填');
    eq(h.status[h.status.length - 1], '收到了血压计的读数，但解不开：密钥不对，请重新绑定', '密钥不对:提示重新绑定');
    eq(h.binds, ['decrypt'], '告诉页面要重新绑定');
    eq(BpBle.scanning, false, '停扫');
    BpBle.setMiBind('', KEY_VEC);
    BpBle.scan(180, true, h.cbs);
    fake.listeners.BLEDeviceFind([result('78:50:39:4F:B1:01', '', -80, FRAME_MI_NO)]);
    eq(h.readings.length, 0, '不知道地址:不填');
    eq(h.status[h.status.length - 1], '听到了血压计，但还不知道它的地址。请确认绑定里填了设备地址', '不知道地址:提示');
    eq(h.binds, ['decrypt', 'noMac'], '告诉页面去绑定里补地址');
    BpBle.setMiBind(MAC_VEC, KEY_VEC);
    BpBle.scan(180, true, h.cbs);
    fake.listeners.BLEDeviceFind([result('78:50:39:4F:B1:01', '', -80, FRAME_MI_HIGH)]);
    eq(h.readings.length, 0, '收缩压 300:不填');
    eq(h.status[h.status.length - 1], '血压计报的数不像血压，请重新测一次', '提示重测');
    eq(BpBle.scanning, true, '这一帧不算数,接着听下一次测量');
    // 校验值被改过的帧:当成密钥不对
    BpBle.setMiBind(MAC_VEC, KEY_VEC);
    BpBle.scan(180, true, h.cbs);
    fake.listeners.BLEDeviceFind([result('78:50:39:4F:B1:01', '', -80, FRAME_MI_BAD)]);
    eq(h.readings.length, 0, '校验不过:不填,也不猜');
    BpBle.cbs = null;
  });

  await test('米家血压计(听广播):到时间还没读到,提示再测', async () => {
    const h = harness();
    BpBle.setMiBind(MAC_VEC, KEY_VEC);
    BpBle.scan(1, true, h.cbs);
    await sleep(1200);
    eq(h.status[h.status.length - 1], '还没收到读数。按血压计上的按钮测一次，再点“连接”', '状态:再测一次');
    BpBle.release();
    BpBle.setMiBind('', '');
  });

  await test('附近没有血压计:扫完把搜到的列出来', async () => {
    const h = harness();
    fake.device = null;
    BpBle.scan(1, true, h.cbs);
    fake.listeners.BLEDeviceFind([result('11:22:33:00:00:AA', '', -48, ADV_APPLE), result('11:22:33:00:00:BB', 'EDIFIER BLE', -70, ADV_EDIFIER)]);
    await sleep(1200);
    eq(fake.device, null, '不像血压计的:不连');
    eq(h.status[h.status.length - 1], '搜到了这些设备，点你的血压计连接', '提示:点你的血压计');
    BpBle.release();
  });

  await test('附近什么都没有:提示开机再试', async () => {
    const h = harness();
    BpBle.scan(1, true, h.cbs);
    await sleep(1200);
    eq(h.status[h.status.length - 1], '附近没有搜到设备。请把血压计开机，再点“连接”', '提示:开机再点连接');
    BpBle.release();
  });

  await test('不认识的设备(不是标准、也不是米家):照实报服务数', async () => {
    const h = harness();
    const svc = [{ serviceUuid: '0000FFE0-0000-1000-8000-00805F9B34FB', isPrimary: true, characteristics: [ind(char('0000FFE0-0000-1000-8000-00805F9B34FB', '0000FFE1-0000-1000-8000-00805F9B34FB', props({ notify: true })))] }];
    await connected(svc, 'AA:BB:CC:00:00:03', '', h.cbs);
    eq(h.status[h.status.length - 1], '已连接，服务 1 个、特征 1 个。现在测一次血压', '状态里带服务数');
    eq(BpBle.linked, true, '保持连接');
    BpBle.release();
    eq(BpBle.linked, false, '离开页面:断开');
    BpBle.cbs = null;
  });

  console.log(`\n${pass} 项通过,${fail} 项失败`);
  process.exit(fail ? 1 : 0);
})();
