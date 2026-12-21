// 对方设备在不在线(老人手机 ↔ 家人手机):靠 MQTT 心跳,不靠猜。
// 两台手机连到同一个中转(broker)之后,每隔 15 秒往 yian/presence 报一声"我在";
// 对方 45 秒内没有再报就算离线。App 退到后台被系统冻结、断网、关掉 App,心跳都会停,
// 另一头看到的就是"离线" —— 这是真实状态,不是装出来的。
// 结果写在 AppStorage 里给界面用:
//   peerOnline  对方那一端在不在(当前是老人端 → 看家人端在不在线;反之亦然)
//   peerName    在线的那一台报上来的名字
//   peerLast    对方最后一次报心跳的时刻('' = 这次运行里没见过)
//   peerVoice   在线的那一台(老人端)报上来的"语音提醒开着没":家人点了提醒之后,提示语按它说实话
import { hilog } from '@kit.PerformanceAnalysisKit';
import { UserPrefs } from './UserPrefs';

const DOMAIN: number = 0x0000;
const TAG: string = 'YianPresence';

class Beat {
  id: string = '';
  role: string = '';
  name: string = '';
  ts: number = 0;
  fg: boolean = true;    // 发心跳时 App 在不在前台
  voice: boolean = true; // 老人端:语音提醒开着没(家人端不看这一位)
}

export class Presence {
  static readonly TOPIC: string = 'yian/presence';
  private static readonly BEAT_MS: number = 15000;
  private static readonly OFFLINE_MS: number = 45000;
  private static readonly SWEEP_MS: number = 5000;

  // 由 SyncService 登记(避免这里反向依赖它):把一条报文发到中转上
  private static publisher: ((topic: string, payload: string) => void) | null = null;
  private static linked: boolean = false;
  private static beatTimer: number = -1;
  private static sweepTimer: number = -1;
  private static lastSeen: Map<string, number> = new Map<string, number>();
  private static names: Map<string, string> = new Map<string, string>();
  private static roles: Map<string, string> = new Map<string, string>();
  private static voices: Map<string, boolean> = new Map<string, boolean>();

  static setPublisher(p: ((topic: string, payload: string) => void) | null): void {
    Presence.publisher = p;
  }

  static myId(): string {
    return (AppStorage.get('deviceId') as string) ?? '';
  }

  static myRole(): string {
    return (AppStorage.get('role') as string) ?? 'elder';
  }

  static myName(): string {
    if (Presence.myRole() === 'elder') {
      return (AppStorage.get('elderName') as string) ?? '老人';
    }
    const n: string = ((AppStorage.get('familyName') as string) ?? '').trim();
    return n.length > 0 ? n : '家人';
  }

  // 和中转连上 / 断开(由 SyncService 在连接状态变化时调用)
  static onLink(connected: boolean): void {
    Presence.linked = connected;
    if (connected) {
      Presence.beat();
      Presence.startTimers();
    } else {
      Presence.stopTimers();
      // 自己都不在线了,之前看到的"在线"都不作数
      Presence.lastSeen.clear();
      Presence.refresh();
    }
  }

  // 换了身份(老人端 ↔ 家人端):立刻按新身份报一声,界面上"看的是哪一端"也跟着换
  static roleChanged(): void {
    Presence.refresh();
    if (Presence.linked) {
      Presence.beat();
    }
  }

  private static startTimers(): void {
    if (Presence.beatTimer < 0) {
      Presence.beatTimer = setInterval((): void => {
        Presence.beat();
      }, Presence.BEAT_MS);
    }
    if (Presence.sweepTimer < 0) {
      Presence.sweepTimer = setInterval((): void => {
        Presence.sweep();
      }, Presence.SWEEP_MS);
    }
  }

  private static stopTimers(): void {
    if (Presence.beatTimer >= 0) {
      clearInterval(Presence.beatTimer);
      Presence.beatTimer = -1;
    }
    if (Presence.sweepTimer >= 0) {
      clearInterval(Presence.sweepTimer);
      Presence.sweepTimer = -1;
    }
  }

  private static beat(): void {
    if (!Presence.linked || Presence.publisher === null) {
      return;
    }
    const b: Beat = new Beat();
    b.id = Presence.myId();
    b.role = Presence.myRole();
    b.name = Presence.myName();
    b.ts = Date.now();
    b.fg = (AppStorage.get('appForeground') as boolean) !== false;
    b.voice = Presence.myRole() !== 'elder' || UserPrefs.voiceOn();
    Presence.publisher(Presence.TOPIC, JSON.stringify(b));
  }

  // 收到一条心跳报文(由 SyncService 转过来)
  static onMessage(payload: string): void {
    let b: Beat;
    try {
      b = JSON.parse(payload) as Beat;
    } catch (e) {
      return;
    }
    if (b.id.length === 0 || b.id === Presence.myId()) {
      return;
    }
    Presence.lastSeen.set(b.id, Date.now());
    Presence.names.set(b.id, b.name);
    Presence.roles.set(b.id, b.role);
    // 老版本的 App 心跳里没有这一位:当成开着(按以前的提示语说)
    Presence.voices.set(b.id, b.voice !== false);
    Presence.refresh();
  }

  // 到点复查一遍:对方超过 45 秒没再报心跳的,这时从"在线"改成"离线"
  private static sweep(): void {
    Presence.refresh();
  }

  // 按当前身份算:对方那一端有不在线,写进 AppStorage
  private static refresh(): void {
    const other: string = Presence.myRole() === 'elder' ? 'family' : 'elder';
    const now: number = Date.now();
    let online: boolean = false;
    let name: string = '';
    let last: number = 0;
    let voice: boolean = true;
    Presence.lastSeen.forEach((seen: number, id: string): void => {
      if (Presence.roles.get(id) !== other) {
        return;
      }
      if (seen > last) {
        last = seen;
      }
      if (now - seen <= Presence.OFFLINE_MS) {
        online = true;
        name = Presence.names.get(id) ?? '';
        voice = Presence.voices.get(id) ?? true;
      }
    });
    // 自己没连上中转时,"在线"不作数(心跳早停了,这里再兜一道)
    if (!Presence.linked) {
      online = false;
    }
    AppStorage.setOrCreate('peerOnline', online);
    AppStorage.setOrCreate('peerName', online ? name : '');
    AppStorage.setOrCreate('peerLast', last > 0 ? Presence.hm(last) : '');
    AppStorage.setOrCreate('peerVoice', online ? voice : true);
  }

  // 某一位老人的手机在不在(2026-12-20 加:家人端绑了几位老人时,在线的可能 是另一位老人的手机,
  // 不能把"在线"算到当前查看的这位头上)。老人手机心跳里报的称呼和这位老人对得上才算;
  // 对面是没报称呼的旧版本时,照以前的口径算它在线。页面上要配合订阅着的 peerOnline 一起用,它变了才会重画
  static onlineFor(elderName: string): boolean {
    if (!Presence.linked) {
      return false;
    }
    const who: string = elderName.trim();
    const now: number = Date.now();
    let hit: boolean = false;
    Presence.lastSeen.forEach((seen: number, id: string): void => {
      if (Presence.roles.get(id) !== 'elder' || now - seen > Presence.OFFLINE_MS) {
        return;
      }
      const n: string = (Presence.names.get(id) ?? '').trim();
      if (n.length === 0 || n === who) {
        hit = true;
      }
    });
    return hit;
  }

  private static hm(ts: number): string {
    const d: Date = new Date(ts);
    return `${d.getHours().toString().padStart(2, '0')}:${d.getMinutes().toString().padStart(2, '0')}`;
  }

  // ---------- 给界面用的文字 ----------
  // 对方那一端的称呼:当前是家人端 → "老人端",反之 "家人端"
  static peerTitle(): string {
    return Presence.myRole() === 'elder' ? '家人端' : '老人端';
  }

  static peerOnline(): boolean {
    return (AppStorage.get('peerOnline') as boolean) ?? false;
  }

  // 在线的那一台(老人端)语音提醒开着没
  static peerVoice(): boolean {
    return (AppStorage.get('peerVoice') as boolean) ?? true;
  }

  // "在线" / "离线 · 12:30" / "离线"
  static peerText(): string {
    if (Presence.peerOnline()) {
      return '在线';
    }
    const last: string = (AppStorage.get('peerLast') as string) ?? '';
    return last.length > 0 ? `离线 · ${last}` : '离线';
  }

  static logState(): void {
    hilog.info(DOMAIN, TAG, 'peer %{public}s', Presence.peerText());
  }
}
