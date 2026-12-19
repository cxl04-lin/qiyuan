// 蓝牙血压计接入(测血压页"用血压计直接传")。
// 两类血压计、两条路:
//   · 支持标准血压服务的血压计(服务 0x1810,读数特征 0x2A35,比如 A&D UA-651BLE):扫描 → 连接 → 把它对外的服务和特征全部记进日志(标签 BPBLE)
//     → 订阅所有会主动上报的特征 → 测完自动把读数解析成高压 / 低压 / 心率。
//   · 米家智能电子血压计(ihealth.bpm.bpx1):不连接。它蓝牙连上去只有小米私有的加密通道(钥匙绑在小米账号上,2026-12-17 真机上确认过),
//     但测完的一两秒内会把读数用米家信标广播出来;这里一直开着扫描听广播,用绑定时存的密钥解开(解析在 MiBeacon.ets)。
//     平时它每 20–30 秒发一帧心跳,心跳里带设备地址(解密要用),所以听到心跳会先报"已找到"。
// 日志看法:hdc shell hilog -x -T BPBLE(每条一行,带 BPBLE 的都是这里写的)。
import { access, ble, constant } from '@kit.ConnectivityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { abilityAccessCtrl, common, Permissions } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { PermissionUtil } from './PermissionUtil';
import { MI_PID_BPX1, MiDecode, MiFrame, decodeBpx1, keyFromHex, macFromText, macText, miServiceData, parseMiFrame } from './MiBeacon';

const DOMAIN: number = 0x0001;
const TAG: string = 'BPBLE';
const PERM_BT: Permissions = 'ohos.permission.ACCESS_BLUETOOTH';

// 蓝牙 SIG 定义的标准血压服务 / 特征(统一按小写比较)
const SVC_BP: string = '00001810-0000-1000-8000-00805f9b34fb';
const CH_BPM: string = '00002a35-0000-1000-8000-00805f9b34fb';
// 米家生态的蓝牙服务:0xFE95(米家 Mesh 通道)和 mi.miot.ble(小米私有透传通道,UUID 里把名字倒着拼在后面)。
// 米家智能电子血压计(ihealth.bpm.bpx1)2026-12-17 在真机上读过:只有这两个,没有标准的 0x1810,读数走小米的加密通道
const SVC_MI: string = '0000fe95-0000-1000-8000-00805f9b34fb';
const SVC_MIBLE: string = '00000100-0065-6c62-2e74-6f696d2e696d';

// 扫描到的一台设备
export interface BlePeer {
  id: string;        // 蓝牙地址
  name: string;      // 广播里的名字,没有名字时是 ''
  rssi: number;      // 信号强度,越大越近
  std: boolean;      // 广播里带标准血压服务
  mi: boolean;       // 广播里带米家信标
  bpx1: boolean;     // 是米家智能电子血压计(信标里的产品号是 8120)
  likely: boolean;   // 看着像血压计(带标准血压服务、是米家血压计,或名字里有血压计字样)
}

// 一次血压读数
export interface BpReading {
  sys: number;
  dia: number;
  hr: number;             // 0 = 血压计没给心率
  irregular: boolean;     // 血压计提示心律不齐
}

function errText(e: Object): string {
  const be = e as BusinessError;
  return `code=${be.code} ${be.message}`;
}

function hexOf(buf: ArrayBuffer): string {
  const u: Uint8Array = new Uint8Array(buf);
  let s: string = '';
  for (let i = 0; i < u.length; i++) {
    s += (u[i] < 16 ? '0' : '') + u[i].toString(16);
  }
  return s;
}

// 蓝牙医学格式 IEEE-11073 的 16 位 SFLOAT:低 12 位是尾数、高 4 位是 10 的指数,都是补码;0x07FF 那几个是"无效"的特殊值
function sfloat(u: Uint8Array, i: number): number {
  if (i + 1 >= u.length) {
    return NaN;
  }
  const raw: number = u[i] | (u[i + 1] << 8);
  let m: number = raw & 0x0fff;
  const top: number = raw >> 12;
  const e: number = top >= 8 ? top - 16 : top;
  if (m >= 0x0800) {
    m -= 0x1000;
  }
  if (raw === 0x07ff || raw === 0x0800 || raw === 0x07fe || raw === 0x0801 || raw === 0x0802) {
    return NaN;
  }
  return m * Math.pow(10, e);
}

// 标准血压测量特征(0x2A35)的值:1 字节标志 + 高压 / 低压 / 平均压各 2 字节,后面按标志位跟时间戳(7 字节)、心率(2 字节)、用户号、测量状态
export function parseBpm(buf: ArrayBuffer): BpReading | null {
  const u: Uint8Array = new Uint8Array(buf);
  if (u.length < 7) {
    return null;
  }
  const flags: number = u[0];
  let sys: number = sfloat(u, 1);
  let dia: number = sfloat(u, 3);
  let idx: number = 7;
  if ((flags & 0x02) !== 0) {
    idx += 7;
  }
  let hr: number = 0;
  if ((flags & 0x04) !== 0 && idx + 1 < u.length) {
    hr = Math.round(sfloat(u, idx));
    idx += 2;
  }
  // 标志位第 0 位为 1 时单位是 kPa,换成 mmHg
  if ((flags & 0x01) !== 0) {
    sys *= 7.50062;
    dia *= 7.50062;
  }
  if (!(sys > 0) || !(dia > 0)) {
    return null;
  }
  // 人不可能的数(高压 30–300、低压 20–200 以外)说明没解析对,宁可不填
  if (sys < 30 || sys > 300 || dia < 20 || dia > 200) {
    return null;
  }
  const r: BpReading = { sys: Math.round(sys), dia: Math.round(dia), hr: (hr > 0 ? hr : 0), irregular: false };
  return r;
}

// 页面要的回调:扫描结果、状态文字、读到一组血压;下面两个是米家血压计的:从广播里认出了它的地址 / 要先绑定(密钥没有或不对)
export interface BpCbs {
  onFound: (peers: BlePeer[]) => void;
  onStatus: (s: string) => void;
  onReading: (r: BpReading) => void;
  onMac: (mac: string) => void;
  onNeedBind: (reason: string) => void;
}

export class BpBle {
  private static device: ble.GattClientDevice | null = null;
  private static peers: BlePeer[] = [];
  private static scanning: boolean = false;
  private static listening: boolean = false;
  private static scanTimer: number = -1;
  private static auto: boolean = false;      // 扫到看着像血压计的设备就直接连
  private static cbs: BpCbs | null = null;
  private static scanMode: string = '';       // 这次启动扫描用的哪种过滤写法
  // 米家血压计:设备地址(帧里倒序的 6 字节)和密钥(16 字节),由页面在开始扫描前放进来;地址也能从心跳帧里学到
  private static miMac: number[] = [];
  private static miKey: number[] = [];
  private static miSeen: boolean = false;     // 这一轮扫描里听到过它的心跳
  private static miDone: boolean = false;     // 这一轮扫描里已经报过"要绑定",别每帧都报
  // 连上以后的概况(页面显示用)
  static linked: boolean = false;
  static linkedName: string = '';
  static svcCount: number = 0;
  static chCount: number = 0;
  static std: boolean = false;       // 对方带标准血压服务
  static mi: boolean = false;        // 对方是米家生态的设备(带米家的蓝牙服务)
  static rxCount: number = 0;        // 连上以后收到几条上报

  static log(msg: string): void {
    hilog.info(DOMAIN, TAG, '%{public}s', msg);
  }

  private static say(s: string): void {
    BpBle.log('status: ' + s);
    if (BpBle.cbs !== null) {
      BpBle.cbs.onStatus(s);
    }
  }

  // 手机蓝牙开了没有
  static btOn(): boolean {
    try {
      const st = access.getState();
      return st === access.BluetoothState.STATE_ON || st === access.BluetoothState.STATE_BLE_ON;
    } catch (e) {
      BpBle.log('getState 失败 ' + errText(e as Object));
      return false;
    }
  }

  // 蓝牙权限:这个 SDK 里要用户手动同意。已经有了就直接过;没有的弹一次系统授权框
  static hasPerm(ctx: common.UIAbilityContext): boolean {
    try {
      const st = abilityAccessCtrl.createAtManager().checkAccessTokenSync(ctx.applicationInfo.accessTokenId, PERM_BT);
      return st === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED;
    } catch (e) {
      BpBle.log('checkAccessTokenSync 失败 ' + errText(e as Object));
      return false;
    }
  }

  static async ensurePerm(ctx: common.UIAbilityContext): Promise<boolean> {
    if (BpBle.hasPerm(ctx)) {
      return true;
    }
    return PermissionUtil.request(ctx, [PERM_BT]);
  }

  // 米家血压计的绑定信息。mac 平时看到的写法(98:17:1A:80:78:52),key 是 32 位十六进制;哪个不合法就当没有
  static setMiBind(mac: string, key: string): void {
    BpBle.miMac = macFromText(mac);
    BpBle.miKey = keyFromHex(key);
  }

  static miBound(): boolean {
    return BpBle.miKey.length === 16;
  }

  // 设备在列表里的先后:像血压计的 > 有名字的 > 没名字的;同一档里信号强的在前
  private static rank(p: BlePeer): number {
    return p.likely ? 0 : (p.name.length > 0 ? 1 : 2);
  }

  private static list(): BlePeer[] {
    const out: BlePeer[] = BpBle.peers.slice();
    out.sort((a: BlePeer, b: BlePeer): number => {
      const ra: number = BpBle.rank(a);
      const rb: number = BpBle.rank(b);
      if (ra !== rb) {
        return ra - rb;
      }
      return b.rssi - a.rssi;
    });
    return out;
  }

  private static hasStdUuid(res: ble.ScanResult): boolean {
    if (res.serviceUuids !== undefined) {
      for (let i = 0; i < res.serviceUuids.length; i++) {
        if (res.serviceUuids[i].toLowerCase() === SVC_BP) {
          return true;
        }
      }
    }
    return false;
  }

  // 看名字像不像血压计。米家生态的设备不走这条路(米家血压计是听广播的,见 onBpx1),所以名字再像也不算
  private static looksBp(name: string, std: boolean, mi: boolean): boolean {
    if (std) {
      return true;
    }
    if (mi) {
      return false;
    }
    return /ihealth|bpx|bpm|blood|pressure|sphyg|mijia|血压|^bp/i.test(name);
  }

  // 广播数据里有没有米家信标(服务数据,16 位 UUID 是 0xFE95,低位在前)。有就是米家生态的设备
  private static hasMiBeacon(adv: ArrayBuffer): boolean {
    return miServiceData(BpBle.toList(adv)).length > 0;
  }

  private static toList(buf: ArrayBuffer): number[] {
    const u: Uint8Array = new Uint8Array(buf);
    const out: number[] = [];
    for (let i = 0; i < u.length; i++) {
      out.push(u[i]);
    }
    return out;
  }

  private static sameBytes(a: number[], b: number[]): boolean {
    if (a.length !== b.length) {
      return false;
    }
    for (let i = 0; i < a.length; i++) {
      if (a[i] !== b[i]) {
        return false;
      }
    }
    return true;
  }

  private static onFound(results: Array<ble.ScanResult>): void {
    let changed: boolean = false;
    for (let i = 0; i < results.length; i++) {
      // 这一轮已经停了(读到数、要去绑定、或者已经连上别的):后面排着队的帧一律不看
      if (!BpBle.scanning) {
        return;
      }
      const res: ble.ScanResult = results[i];
      const id: string = res.deviceId;
      const std: boolean = BpBle.hasStdUuid(res);
      const sd: number[] = miServiceData(BpBle.toList(res.data));
      const frame: MiFrame | null = sd.length >= 5 ? parseMiFrame(sd) : null;
      const mi: boolean = sd.length > 0;
      const bpx1: boolean = frame !== null && frame.pid === MI_PID_BPX1;
      const name: string = res.deviceName;
      const old: BlePeer | undefined = BpBle.peers.find((q: BlePeer): boolean => q.id === id);
      const p: BlePeer = {
        id: id, name: name, rssi: res.rssi, std: std, mi: mi, bpx1: bpx1,
        likely: BpBle.looksBp(name, std, mi) || bpx1
      };
      if (old === undefined) {
        BpBle.peers.push(p);
        changed = true;
      } else if (old.name !== name || old.rssi !== res.rssi || old.std !== std || old.bpx1 !== bpx1) {
        old.name = name;
        old.rssi = res.rssi;
        old.std = std;
        old.mi = mi;
        old.bpx1 = bpx1;
        old.likely = p.likely;
        changed = true;
      }
      if (old === undefined) {
        // 新出现的设备:地址、名字、信号、广播里的服务、原始广播数据(adv,可以离线慢慢解)都记下来,方便认是哪一台
        let extra: string = '';
        if (res.serviceUuids !== undefined) {
          extra += ' svcs=' + res.serviceUuids.join(',');
        }
        BpBle.log(`found id=${id} name="${name}" rssi=${res.rssi} connectable=${res.connectable} adv=${hexOf(res.data)}${extra}`);
      }
      // 米家智能电子血压计:心跳帧认地址,测量帧解读数
      if (frame !== null && bpx1) {
        BpBle.onBpx1(sd, frame);
      }
    }
    if (BpBle.cbs !== null) {
      BpBle.cbs.onFound(BpBle.list());
    }
    if (changed && BpBle.auto) {
      // 看着最像血压计、信号最强的那一台,直接连
      const all: BlePeer[] = BpBle.list();
      for (let i = 0; i < all.length; i++) {
        if (all[i].likely && !all[i].bpx1) {
          BpBle.auto = false;
          BpBle.stopScan();
          BpBle.connect(all[i].id, all[i].name);
          return;
        }
      }
    }
  }

  // 收到米家智能电子血压计的一帧广播。心跳帧(fc 没有数据位)里带设备地址,记下来;测量帧解出读数就交给页面
  private static onBpx1(sd: number[], f: MiFrame): void {
    if (f.mac.length === 6 && !BpBle.sameBytes(f.mac, BpBle.miMac)) {
      BpBle.miMac = f.mac.slice();
      BpBle.log(`bpx1 mac=${macText(f.mac)}`);
      if (BpBle.cbs !== null) {
        BpBle.cbs.onMac(macText(f.mac));
      }
    }
    if (!f.hasPayload) {
      if (!BpBle.miSeen) {
        BpBle.miSeen = true;
        BpBle.log(`bpx1 heartbeat fc=0x${f.fc.toString(16)} counter=${f.counter} macKnown=${BpBle.miMac.length === 6} bound=${BpBle.miBound()}`);
        if (BpBle.miBound()) {
          BpBle.say('已找到血压计。现在按血压计上的按钮开始测，测完自动填进来');
        } else if (!BpBle.miDone) {
          // 没绑定:听下去也解不开,不如直说
          BpBle.miDone = true;
          BpBle.stopScan();
          BpBle.say('找到了米家血压计，要先绑定一次才能自动读数');
          if (BpBle.cbs !== null) {
            BpBle.cbs.onNeedBind('none');
          }
        }
      }
      return;
    }
    BpBle.log(`bpx1 frame fc=0x${f.fc.toString(16)} counter=${f.counter} encrypted=${f.encrypted} sd=${BpBle.hexList(sd)}`);
    const d: MiDecode = decodeBpx1(sd, BpBle.miMac, BpBle.miKey);
    if (d.reading !== null) {
      // 测完它会连发好几帧一样的,收到第一帧就停
      BpBle.log(`mi reading sys=${d.reading.sys} dia=${d.reading.dia} pulse=${d.reading.pulse} flags=${d.reading.flags}`);
      BpBle.stopScan();
      BpBle.say('收到血压计的读数了，核对后点保存');
      if (BpBle.cbs !== null) {
        const r: BpReading = {
          sys: d.reading.sys, dia: d.reading.dia, hr: d.reading.pulse, irregular: (d.reading.flags & 0x01) !== 0
        };
        BpBle.cbs.onReading(r);
      }
      return;
    }
    BpBle.log(`bpx1 decode: ${d.error}`);
    if (d.error === 'noKey' || d.error === 'decrypt') {
      if (!BpBle.miDone) {
        BpBle.miDone = true;
        BpBle.stopScan();
        BpBle.say(d.error === 'noKey' ? '找到了米家血压计，要先绑定一次才能自动读数' : '收到了血压计的读数，但解不开：密钥不对，请重新绑定');
        if (BpBle.cbs !== null) {
          BpBle.cbs.onNeedBind(d.error);
        }
      }
    } else if (d.error === 'noMac' && !BpBle.miDone) {
      BpBle.miDone = true;
      BpBle.say('听到了血压计，但还不知道它的地址。请确认绑定里填了设备地址');
      if (BpBle.cbs !== null) {
        BpBle.cbs.onNeedBind(d.error);
      }
    } else if (d.error === 'outOfRange') {
      BpBle.say('血压计报的数不像血压，请重新测一次');
    }
  }

  private static hexList(b: number[]): string {
    let s: string = '';
    for (let i = 0; i < b.length; i++) {
      s += (b[i] < 16 ? '0' : '') + b[i].toString(16);
    }
    return s;
  }

  // 扫 seconds 秒。auto = 扫到看着像血压计的就直接连;否则等使用者从列表里点。
  // 绑定了米家血压计时页面会给足够长的时间(它只在测完的一两秒内广播读数),期间一直听着
  static scan(seconds: number, auto: boolean, cbs: BpCbs): void {
    BpBle.stopScan();
    BpBle.disconnect();
    BpBle.peers = [];
    BpBle.auto = auto;
    BpBle.cbs = cbs;
    BpBle.miSeen = false;
    BpBle.miDone = false;
    if (!BpBle.listening) {
      try {
        ble.on('BLEDeviceFind', (results: Array<ble.ScanResult>): void => {
          BpBle.onFound(results);
        });
        BpBle.listening = true;
      } catch (e) {
        BpBle.log('注册扫描回调失败 ' + errText(e as Object));
        BpBle.say('手机蓝牙不可用，请先打开蓝牙');
        return;
      }
    }
    // 过滤条件有几种写法,挨个试,哪种不报错就用哪种(这台 API 26 的真机上空数组 [] 被拒:401;接口文档说"不过滤"要传 null)
    const modes: string[] = ['null', '[]', '[{}]', '[svc]'];
    let used: string = '';
    for (let i = 0; i < modes.length && used === ''; i++) {
      if (BpBle.startWith(modes[i])) {
        used = modes[i];
      }
    }
    if (used === '') {
      BpBle.say('扫描失败，请确认手机蓝牙已打开');
      return;
    }
    BpBle.scanMode = used;
    BpBle.scanning = true;
    BpBle.log(`scan start ${seconds}s mode=${BpBle.scanMode} miBound=${BpBle.miBound()}`);
    BpBle.say(BpBle.miBound() ? `正在等血压计…请开机并按它的按钮开始测（最多等 ${Math.round(seconds / 60)} 分钟）` : '正在找附近的血压计…');
    BpBle.scanTimer = setTimeout(() => {
      BpBle.scanTimer = -1;
      const n: number = BpBle.peers.length;
      BpBle.stopScan();
      BpBle.log(`scan end, ${n} devices, bpx1 seen=${BpBle.miSeen}`);
      if (BpBle.miBound()) {
        BpBle.say('还没收到读数。按血压计上的按钮测一次，再点“连接”');
      } else {
        BpBle.say(n === 0 ? '附近没有搜到设备。请把血压计开机，再点“连接”' : '搜到了这些设备，点你的血压计连接');
      }
    }, seconds * 1000);
  }

  // 用一种写法启动扫描,不报错返回 true。startWith 的名字就是日志里记的那个(mode)
  private static startWith(mode: string): boolean {
    const opts: ble.ScanOptions = {
      interval: 0, dutyMode: ble.ScanDuty.SCAN_MODE_LOW_LATENCY, matchMode: ble.MatchMode.MATCH_MODE_AGGRESSIVE
    };
    try {
      if (mode === 'null') {
        // 接口声明里这个参数不接受 null,只能借 ESObject 传进去
        const none: ESObject = null;
        ble.startBLEScan(none, opts);
      } else if (mode === '[]') {
        ble.startBLEScan([], opts);
      } else if (mode === '[{}]') {
        const any: ble.ScanFilter = {};
        ble.startBLEScan([any], opts);
      } else {
        // 只找带标准血压服务的设备
        const std: ble.ScanFilter = { serviceUuid: SVC_BP };
        ble.startBLEScan([std], opts);
      }
      BpBle.log(`startBLEScan(${mode}) ok`);
      return true;
    } catch (e) {
      BpBle.log(`startBLEScan(${mode}) 失败 ` + errText(e as Object));
      return false;
    }
  }

  static stopScan(): void {
    if (BpBle.scanTimer !== -1) {
      clearTimeout(BpBle.scanTimer);
      BpBle.scanTimer = -1;
    }
    if (BpBle.scanning) {
      BpBle.scanning = false;
      try {
        ble.stopBLEScan();
      } catch (e) {
        BpBle.log('stopBLEScan 失败 ' + errText(e as Object));
      }
    }
    BpBle.auto = false;
  }

  // 完全收工:不扫了、断开、监听也注销(离开测血压页时调)
  static release(): void {
    BpBle.stopScan();
    BpBle.disconnect();
    if (BpBle.listening) {
      try {
        ble.off('BLEDeviceFind');
      } catch (e) {
        BpBle.log('off BLEDeviceFind 失败 ' + errText(e as Object));
      }
      BpBle.listening = false;
    }
    BpBle.cbs = null;
  }

  // 连接一台设备。连上后:列服务和特征、读能读的值、订阅所有会主动上报的特征
  static connect(id: string, name: string): void {
    BpBle.disconnect();
    let dev: ble.GattClientDevice;
    try {
      dev = ble.createGattClientDevice(id);
    } catch (e) {
      BpBle.say('连接失败：' + errText(e as Object));
      return;
    }
    BpBle.device = dev;
    BpBle.linkedName = name;
    BpBle.svcCount = 0;
    BpBle.chCount = 0;
    BpBle.std = false;
    BpBle.mi = false;
    BpBle.rxCount = 0;
    dev.on('BLEConnectionStateChange', (s: ble.BLEConnectionChangeState): void => {
      BpBle.log(`conn ${id} state=${s.state} reason=${s.reason ?? ''} ${s.reasonMessage ?? ''}`);
      if (s.state === constant.ProfileConnectionState.STATE_CONNECTED) {
        BpBle.linked = true;
        BpBle.say('已连接，正在读取它的服务…');
        BpBle.explore(dev).catch((e: Object): void => {
          BpBle.log('explore error ' + errText(e));
          BpBle.say('读取血压计服务失败');
        });
      } else if (s.state === constant.ProfileConnectionState.STATE_DISCONNECTED && BpBle.linked) {
        BpBle.linked = false;
        BpBle.say('血压计已断开，可以再点“连接”');
      }
    });
    dev.on('BLEMtuChange', (mtu: number): void => {
      BpBle.log(`mtu=${mtu}`);
    });
    dev.on('BLECharacteristicChange', (c: ble.BLECharacteristic): void => {
      BpBle.onValue(c);
    });
    BpBle.say('正在连接血压计…');
    try {
      dev.connect();
    } catch (e) {
      BpBle.say('连接失败：' + errText(e as Object));
    }
    // 连接超时:15 秒还没连上就提示
    setTimeout(() => {
      if (BpBle.device === dev && !BpBle.linked) {
        BpBle.say('没连上。请确认血压计已经开机，再试一次');
      }
    }, 15000);
  }

  // 特征支持什么操作:R 读 / W 写 / w 写不等回应 / N 通知 / I 指示
  private static propsText(c: ble.BLECharacteristic): string {
    const p: ble.GattProperties | undefined = c.properties;
    if (p === undefined) {
      return '-';
    }
    let s: string = '';
    if (p.read) {
      s += 'R';
    }
    if (p.write) {
      s += 'W';
    }
    if (p.writeNoResponse) {
      s += 'w';
    }
    if (p.notify) {
      s += 'N';
    }
    if (p.indicate) {
      s += 'I';
    }
    return s.length > 0 ? s : '-';
  }

  // 读一遍对方的服务 / 特征 / 描述符,能读的值都读出来,再订阅所有会主动上报的特征。每一条都进日志。
  private static async explore(dev: ble.GattClientDevice): Promise<void> {
    try {
      try {
        const mtu: number = await dev.setBLEMtu(512);
        BpBle.log(`setBLEMtu -> ${mtu}`);
      } catch (e) {
        BpBle.log('setBLEMtu 失败 ' + errText(e as Object));
      }
      const services: Array<ble.GattService> = await dev.getServices();
      BpBle.svcCount = services.length;
      for (let i = 0; i < services.length; i++) {
        const svc: ble.GattService = services[i];
        if (svc.serviceUuid.toLowerCase() === SVC_BP) {
          BpBle.std = true;
        }
        if (svc.serviceUuid.toLowerCase() === SVC_MI || svc.serviceUuid.toLowerCase() === SVC_MIBLE) {
          BpBle.mi = true;
        }
        BpBle.log(`svc ${svc.serviceUuid} primary=${svc.isPrimary} chars=${svc.characteristics.length}`);
        for (let j = 0; j < svc.characteristics.length; j++) {
          const c: ble.BLECharacteristic = svc.characteristics[j];
          BpBle.chCount++;
          let ds: string = '';
          for (let k = 0; k < c.descriptors.length; k++) {
            const d: ble.BLEDescriptor = c.descriptors[k];
            let dv: string = '';
            try {
              const rd: ble.BLEDescriptor = await dev.readDescriptorValue(d);
              dv = hexOf(rd.descriptorValue);
            } catch (e) {
              dv = '!' + errText(e as Object);
            }
            ds += ` desc=${d.descriptorUuid}=${dv}`;
          }
          let v: string = '';
          if (c.properties !== undefined && c.properties.read) {
            try {
              const rc: ble.BLECharacteristic = await dev.readCharacteristicValue(c);
              v = hexOf(rc.characteristicValue);
            } catch (e) {
              v = '!' + errText(e as Object);
            }
          }
          BpBle.log(`  ch ${c.serviceUuid} / ${c.characteristicUuid} props=${BpBle.propsText(c)} value=${v}${ds}`);
        }
      }
      let subs: number = 0;
      for (let i = 0; i < services.length; i++) {
        for (let j = 0; j < services[i].characteristics.length; j++) {
          const c: ble.BLECharacteristic = services[i].characteristics[j];
          const p: ble.GattProperties | undefined = c.properties;
          if (p === undefined) {
            continue;
          }
          try {
            if (p.notify) {
              await dev.setCharacteristicChangeNotification(c, true);
              subs++;
            }
            if (p.indicate) {
              await dev.setCharacteristicChangeIndication(c, true);
              subs++;
            }
          } catch (e) {
            BpBle.log(`  subscribe 失败 ${c.characteristicUuid} ${errText(e as Object)}`);
          }
        }
      }
      BpBle.log(`gatt done: services=${BpBle.svcCount} chars=${BpBle.chCount} std=${BpBle.std} mi=${BpBle.mi} subscribed=${subs}`);
      if (BpBle.std) {
        BpBle.say('已连接血压计，现在可以开始测，测完会自动填进来');
      } else if (BpBle.mi) {
        // 米家的血压计只跟米家 App 说话:读数走小米的加密通道,钥匙绑在小米账号上,别的软件拿不到,也解不开。
        // 不让人家干等:如实说清楚,然后断开
        BpBle.say('米家血压计只传米家 App，这里读不到。请照屏幕上的数字填在下面');
        BpBle.linked = false;
        setTimeout(() => {
          BpBle.disconnect();
        }, 1500);
      } else {
        BpBle.say(`已连接，服务 ${BpBle.svcCount} 个、特征 ${BpBle.chCount} 个。现在测一次血压`);
      }
    } catch (e) {
      BpBle.log('explore 失败 ' + errText(e as Object));
      BpBle.say('读取血压计服务失败：' + errText(e as Object));
    }
  }

  private static onValue(c: ble.BLECharacteristic): void {
    BpBle.rxCount++;
    const su: string = c.serviceUuid.toLowerCase();
    const cu: string = c.characteristicUuid.toLowerCase();
    BpBle.log(`rx #${BpBle.rxCount} ${su} / ${cu} len=${c.characteristicValue.byteLength} data=${hexOf(c.characteristicValue)}`);
    if (su === SVC_BP && cu === CH_BPM) {
      const r: BpReading | null = parseBpm(c.characteristicValue);
      if (r !== null) {
        BpBle.log(`reading sys=${r.sys} dia=${r.dia} hr=${r.hr}`);
        if (BpBle.cbs !== null) {
          BpBle.cbs.onReading(r);
        }
      } else {
        BpBle.say('血压计报了一次无效读数，请重新测一次');
      }
    }
  }

  static disconnect(): void {
    const dev: ble.GattClientDevice | null = BpBle.device;
    BpBle.device = null;
    BpBle.linked = false;
    if (dev === null) {
      return;
    }
    try {
      dev.off('BLEConnectionStateChange');
      dev.off('BLEMtuChange');
      dev.off('BLECharacteristicChange');
      dev.disconnect();
      dev.close();
    } catch (e) {
      BpBle.log('disconnect 失败 ' + errText(e as Object));
    }
  }
}
