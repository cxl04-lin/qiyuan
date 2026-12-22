// 全局状态仓:mock数据 + 全部动作(打卡/录入/告警引擎/处理留痕/重置)
// 数据经 AppStorage 分发,@StorageLink 的页面间自动同步(老人端↔家人端)
import { Alert, ActivityEvent, ChatButton, ChatMsg, CmdMessage, Contact, DayLog, Dose, ElderProfile, ElderSnapshot, GuardSettings, HealthRecord, Medication, MedWeek, SensorState } from './Model';
import { Persist } from './Persist';
import { SyncService } from './SyncService';
import { DrugServer, RemoteElderState, ServerElderItem, SharedReport } from './DrugServer';
import { DrugDB, DrugInfo } from './DrugDB';
import { DrugRepo } from './DrugRepo';
import { DietAnswer } from './DietFood';
import { CareCheck } from './CareCheck';
import { FormSync } from './FormSync';
import { SpeechPlayer } from './SpeechPlayer';
import { Notice } from './Notice';
import { UserPrefs } from './UserPrefs';
import { Presence } from './Presence';
import { Phone, PhoneResult } from './Phone';
import { UIContext } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';

// 高风险动作执行前的确认卡内容(发周报/家人端SOS):runAgent 没拿到确认时原样返回、不执行,
// 界面弹卡让操作者看清"目标设备/接收人"后,再带 confirmed=true 重跑同一条指令
export interface AgentConfirm {
  tool: string;         // ack / report / sos
  title: string;        // 动作名
  targetLabel: string;  // 目标一栏的名称:目标设备 / 接收人 / 首要联系人
  target: string;       // 具体目标
  effect: string;       // 确认后会发生什么
}

export interface AgentResult {
  reply: string;
  actionTitle?: string;
  actionBadge?: string;
  actionKind?: string;
  actionDetail?: string;
  voice?: boolean;    // true = 这次回复要朗读出来(工具本身就是一条语音提醒)
  confirm?: AgentConfirm;   // 非空 = 高风险动作待确认,这次还没有执行
}

export class Store {
  // ---------- 初始化(幂等,任何页面/Ability 都可反复调用) ----------
  // 全部数据经 Persist(PersistentStorage)落盘:改了即保存、重启自动恢复。
  // 不使用"只初始化一次"的标志位——persistProp 本身幂等(有存档则恢复,无则播种),
  // 这样单页预览/router 跳转/Ability 启动哪条路径进来都保证已落盘。
  static init(): void {
    Persist.ensure();
    // 药库(本机关系型数据库,见 common/DrugRepo):第一次启动把包里的药品和忌口导进去,读进内存后把 drugDbReady 置真,
    // 等着药库的页面(用药、养生)会重画。异步,不耽误下面的事
    DrugRepo.ensure().then((ok: boolean): void => {
      AppStorage.setOrCreate('drugDbReady', ok);
      // 药库读出来之前算不出"哪些茶要避开",读出来之后把桌面卡片的那份快照重推一次(今日养生茶卡才和 App 里一致)
      FormSync.pushAll();
    });
    // 桌面「今日养生茶」卡:告诉它"在吃的药"要避开哪几款茶(卡片进程自己按同一算法算今天喝什么,见 FormSync / CareDB.pickToday)
    FormSync.setTeaAskProvider((): string[] => {
      return CareCheck.askTeas(CareCheck.medsOf((AppStorage.get('meds') as Medication[]) ?? []));
    });
    Store.migrateContactPhones();   // 旧存档里的打码号码改成可真实拨号的完整号码(幂等)
    Store.migrateElderSensors();    // 居家传感所有老人都绑:旧存档里没绑的老人一并补上(幂等)
    Store.migrateDropWater();       // 水位传感器已下线:各位老人快照里它的旧记录一并清掉(幂等)
    Store.pruneHandledAlerts();     // 已处理告警每类只留最新 5 条,更早的删掉(幂等)
    Store.rollMedDay();             // 昨天的服药打卡不算今天:过了半夜第一次进来时清掉(幂等)
    // Display keys are restored from shadow keys by Persist.ensure(); only seed when absent.
    // NOTE: setOrCreate overwrites an existing value, so guard with has() to keep the logged-in name.
    if (!AppStorage.has('elderName') || (AppStorage.get('elderName') as string) === '') {
      AppStorage.setOrCreate('elderName', `${Store.ELDER_SURNAME}\u5976\u5976`);
    }
    if (!AppStorage.has('elderAge') || (AppStorage.get('elderAge') as number) <= 0) {
      AppStorage.setOrCreate('elderAge', 72);
    }
    // 启动跨设备同步(MQTT),幂等——多次调用只会真正初始化一次
    SyncService.init();
    // 两台真机:家人手机上的改动经 MQTT 推过来时,由这里落到老人手机的数据里
    SyncService.setContactsHandler((list: Contact[]): void => {
      Store.applyRemoteContacts(list);
    });
    SyncService.setAlertDoneHandler((a: Alert): void => {
      Store.applyRemoteAlertDone(a);
    });
    SyncService.setGuardHandler((s: GuardSettings): void => {
      Store.applyRemoteGuard(s);
    });
    // 另一台设备发来的告警 / 助手对话:说的是别的老人时记到那位老人自己的快照里,不混进当前查看的这位(见 alertForOtherElder)
    SyncService.setAlertHandler((elderId: string | undefined, a: Alert): boolean => Store.alertForOtherElder(elderId, a));
    SyncService.setChatHandler((elderId: string | undefined, m: ChatMsg): boolean => Store.chatForOtherElder(elderId, m));
    // 老人端收到家人发来的用药提醒:不管停在哪个页面都语音播报(见 SyncService.applyEvent)
    SyncService.setReminderVoiceHandler((text: string): void => {
      Store.speakMedReminder(text);
    });
  }

  // ---------- 种子数据 ----------
  // 联系人号码现在存完整号码(用于真实拨号),演示联系人不再预置打码的假号码,留空等待家人填写
  static seedContacts(): Contact[] {
    const list: Contact[] = [
      { name: Store.daughterName(), relation: '女儿', phone: '', primary: true },
      { name: '王阿姨', relation: '网格员', phone: '', primary: false }
    ];
    return list;
  }

  // 旧版把登录家人和演示联系人的号码打码后存进通讯录(138****6688),打码号码拨不出去。
  // 这里一次性修正:登录家人本人的号码恢复成完整登录手机号;其余打码的演示号码清空,等待填写真实号码
  static migrateContactPhones(): void {
    const famName: string = Store.familyName().trim();
    const own: string = Phone.normalize(Store.loginPhone());
    const fix = (c: Contact): Contact => {
      if (c.phone.indexOf('*') < 0) {
        return c;
      }
      const full: string = (c.name === famName && own.length > 0) ? own : '';
      return { name: c.name, relation: c.relation, phone: full, primary: c.primary };
    };
    const contacts: Contact[] = (AppStorage.get('contacts') as Contact[]) ?? [];
    if (contacts.some((c: Contact): boolean => c.phone.indexOf('*') >= 0)) {
      AppStorage.setOrCreate('contacts', contacts.map(fix));
    }
    // 每位老人各有一份通讯录快照(切换老人时恢复),一并修正
    const map: Record<string, ElderSnapshot> = Store.loadSnapshots();
    let changed: boolean = false;
    const keys: string[] = Object.keys(map);
    for (const key of keys) {
      const snap: ElderSnapshot = map[key];
      const list: Contact[] = snap.contacts ?? [];
      if (list.some((c: Contact): boolean => c.phone.indexOf('*') >= 0)) {
        map[key] = {
          elderId: snap.elderId, meds: snap.meds, records: snap.records, logs: snap.logs, alerts: snap.alerts,
          sensors: snap.sensors, activities: snap.activities, contacts: list.map(fix), chats: snap.chats,
          updatedAt: snap.updatedAt, updatedTs: snap.updatedTs
        };
        changed = true;
      }
    }
    if (changed) {
      Store.writeSnapshots(map);
    }
  }

  static seedMeds(): Medication[] {
    const list: Medication[] = [
      { id: 1, name: '苯磺酸氨氯地平', dose: '5mg', times: ['早 8:00'], taken: [true] },
      { id: 2, name: '缬沙坦', dose: '80mg', times: ['午 12:00'], taken: [false] },
      { id: 3, name: '阿托伐他汀', dose: '20mg', times: ['晚 18:30'], taken: [false] }
    ];
    return list;
  }

  // 30天数据:确定性伪随机,埋两段"连续偏高"(第22-23天、第27-29天)
  static seed30(): DayLog[] {
    const list: DayLog[] = [];
    let seed: number = 42;
    for (let d = 1; d <= 30; d++) {
      seed = (seed * 73 + 41) % 97;
      let sys: number = 126 + (seed % 12);        // 126~137
      let dia: number = 78 + (seed % 8);          // 78~85
      if (d >= 22 && d <= 23) { sys = 145 + (seed % 4); dia = 92; }
      if (d >= 27 && d <= 29) { sys = 147 + (seed % 5); dia = 93 + (seed % 4); }
      const hr: number = 72 + (seed % 12);        // 72~83
      const temp: number = 36.3 + (seed % 7) * 0.1;
      const item: DayLog = { day: d, sys: sys, dia: dia, hr: hr, temp: Math.round(temp * 10) / 10 };
      list.push(item);
    }
    return list;
  }

  static seedRecords(): HealthRecord[] {
    const logs: DayLog[] = Store.seed30();
    const last: DayLog = logs[29];
    const list: HealthRecord[] = [
      { id: 1, label: '今天 8:30', sys: 142, dia: 95, hr: 78, abnormal: true },
      { id: 2, label: '昨天 8:35', sys: last.sys, dia: last.dia, hr: last.hr, abnormal: false },
      { id: 3, label: '11-25', sys: logs[28].sys, dia: logs[28].dia, hr: logs[28].hr, abnormal: logs[28].sys >= 140 }
    ];
    return list;
  }

  static seedAlerts(): Alert[] {
    const list: Alert[] = [
      { id: 2, type: 'sos', level: '紧急', time: '10-18 09:10', content: '手动紧急呼救', status: 'done', handler: Store.daughterName(), method: '上门查看' },
      { id: 3, type: 'medMiss', level: '关注', time: '11-25 12:35', content: '缬沙坦未按时服用', status: 'done', handler: Store.daughterName(), method: '电话提醒补服' }
    ];
    return list;
  }

  static seedSensors(): SensorState[] {
    const list: SensorState[] = [
      { type: 'fire', label: '明火', status: '正常' },
      { type: 'gas', label: '燃气', status: '正常' }
    ];
    return list;
  }

  static seedActivities(): ActivityEvent[] {
    const list: ActivityEvent[] = [
      { at: '今天 8:30', what: '测量血压' },
      { at: '今天 8:02', what: '服药打卡 · 苯磺酸氨氯地平' },
      { at: '昨天 21:15', what: '查看健康数据' }
    ];
    return list;
  }

  // ---------- 工具 ----------
  // 默认姓氏:与登录页默认"张桂芳"保持一致,登录后写入的新姓氏优先级更高。
  static readonly ELDER_SURNAME: string = '张';

  static elderName(): string {
    return (AppStorage.get('elderName') as string) ?? `${Store.ELDER_SURNAME}奶奶`;
  }

  // 老人姓氏:取姓名第一个字("张奶奶"→"张"),供"X家"等称呼统一使用
  static surname(): string {
    const n: string = Store.elderName();
    return n.length > 0 ? n.slice(0, 1) : Store.ELDER_SURNAME;
  }

  // 女儿称呼:跟随老人姓("张奶奶"→"张小雅")
  static daughterName(): string {
    return `${Store.surname()}小雅`;
  }

  // 儿子称呼:跟随老人姓("张奶奶"→"张志强"),用于周报分享给其他家人
  static sonName(): string {
    return `${Store.surname()}志强`;
  }

  // ---------- 当前登录的家人身份(与登录手机号绑定) ----------
  static loginPhone(): string {
    return (AppStorage.get('loginPhone') as string) ?? '';
  }

  // 手机号脱敏:138****8000
  static maskedPhone(): string {
    const p: string = Store.loginPhone();
    return p.length === 11 ? `${p.slice(0, 3)}****${p.slice(7)}` : (p.length > 0 ? p : '未绑定');
  }

  // 任意完整号码打码显示(11 位手机号保留前 3 后 4;其它号码原样显示)
  static maskNumber(num: string): string {
    const p: string = num.startsWith('+') ? num.substring(1) : num;
    return p.length === 11 && p.startsWith('1') ? `${p.slice(0, 3)}****${p.slice(7)}` : num;
  }

  // 通讯录里一位联系人的号码显示文本:完整号码打码显示;没填写或旧的打码假号码显示"未填写号码"
  static displayPhone(raw: string): string {
    const num: string = Phone.normalize(raw);
    if (num.length > 0) {
      return Store.maskNumber(num);
    }
    return (raw.trim().length > 0 && raw.indexOf('*') < 0) ? raw.trim() : '未填写号码';
  }

  // ---------- 真实拨号(所有"打电话"按钮统一入口) ----------
  // 拨打一位紧急联系人:先给对方端留一条"来电"记录(消息中心可查),再拉起系统通话
  static dialContact(ui: UIContext | null, p: Contact): void {
    const who: string = `${p.relation} ${p.name}`.trim();
    if (!Phone.canDial(p.phone)) {
      Notice.toast(ui, `「${who}」还没有填写电话号码，请家人在家人端「设置 → 紧急联系人管理」里填写`, 3600);
      return;
    }
    Store.sendMessage('call', `电话呼叫 · ${who},请接听`);
    Phone.dial(p.phone).then((r: PhoneResult): void => {
      if (!r.ok) {
        Notice.toast(ui, r.tip);
      }
    });
  }

  // 家人端"打电话":拨打当前查看老人的号码
  static dialElder(ui: UIContext | null): void {
    const num: string = Phone.elderNumber();
    if (num.length === 0) {
      Notice.toast(ui, '还没有填写老人的电话号码，请先在登录页填写「老人手机号」，或在绑定老人时填写', 3600);
      return;
    }
    Store.sendMessage('call', `电话呼叫 · ${Store.elderName()},请接听`);
    Phone.dial(num).then((r: PhoneResult): void => {
      if (!r.ok) {
        Notice.toast(ui, r.tip);
      }
    });
  }

  // 紧急呼叫会打给谁:通讯录里"填了号码"的联系人(谁有号码打给谁),排在前面的优先;
  // 都没填号码返回 null。所有"打给紧急联系人"的地方(拨号、文案、桌面卡片、智能体)都以这里为准
  static callContactIn(contacts: Contact[]): Contact | null {
    for (const c of contacts) {
      if (Phone.canDial(c.phone)) {
        return c;
      }
    }
    return null;
  }

  static callContact(): Contact | null {
    return Store.callContactIn((AppStorage.get('contacts') as Contact[]) ?? []);
  }

  static contactLabel(c: Contact): string {
    return c.relation.length > 0 ? `${c.relation} ${c.name}` : c.name;
  }

  // 联系人的显示顺序:填了号码的排前面,没填的排后面(各组内保持原有先后)。
  // 只用于显示——存储顺序不动,它要和后台同步的比对保持一致
  static sortedContacts(list: Contact[]): Contact[] {
    const withPhone: Contact[] = [];
    const withoutPhone: Contact[] = [];
    for (const c of list) {
      if (Phone.canDial(c.phone)) {
        withPhone.push(c);
      } else {
        withoutPhone.push(c);
      }
    }
    return withPhone.concat(withoutPhone);
  }

  // 联系人的查找标识:称呼 + 姓名 + 号码。家人端编辑/删除按它找人,不依赖位置
  // (界面上按"有号码的在前"排过序,和存储顺序不一致)
  static contactKey(c: Contact): string {
    return `${c.relation}|${c.name}|${c.phone}`;
  }

  // 家人端"紧急联系人管理"的改 / 增 / 删。replace / remove 返回 false = 没找到这位联系人(列表刚被后台刷新过)
  static replaceContact(key: string, name: string, phone: string): boolean {
    const list: Contact[] = (AppStorage.get('contacts') as Contact[]) ?? [];
    for (let i: number = 0; i < list.length; i++) {
      if (Store.contactKey(list[i]) === key) {
        const target: Contact = list[i];
        list[i] = { name: name, relation: target.relation, phone: phone, primary: target.primary };
        AppStorage.set('contacts', list.slice(0));
        Store.contactsChanged(list.slice(0));
        return true;
      }
    }
    return false;
  }

  static appendContact(name: string, phone: string): void {
    const list: Contact[] = (AppStorage.get('contacts') as Contact[]) ?? [];
    const item: Contact = { name: name, relation: '家人', phone: phone, primary: false };
    const next: Contact[] = list.concat([item]);
    AppStorage.set('contacts', next);
    Store.contactsChanged(next);
  }

  static removeContact(key: string): boolean {
    const list: Contact[] = ((AppStorage.get('contacts') as Contact[]) ?? []).slice(0);
    for (let i: number = 0; i < list.length; i++) {
      if (Store.contactKey(list[i]) === key) {
        list.splice(i, 1);
        AppStorage.setOrCreate('contacts', list);
        Store.contactsChanged(list);
        return true;
      }
    }
    return false;
  }

  // 联系人在家人端改过之后:即时推给老人手机(两台真机时号码在家人端填、拨号在老人端),
  // 再上传一次,后台和其它家人设备也跟着一致
  private static contactsChanged(list: Contact[]): void {
    SyncService.publishContacts(list);
    Store.syncToServer();
  }

  // ---------- 两台真机:老人手机跟着家人手机上的改动走 ----------
  // 收到另一台手机发来的紧急联系人:只有老人端跟着换(通讯录归家人端管,家人端不收老人端发来的名单)。
  // 换掉后记进当前老人的快照,再上传让后台一致
  static applyRemoteContacts(list: Contact[]): void {
    if (SyncService.currentRole() === 'family') {
      return;
    }
    const cur: Contact[] = (AppStorage.get('contacts') as Contact[]) ?? [];
    if (JSON.stringify(cur) === JSON.stringify(list)) {
      return;
    }
    AppStorage.setOrCreate('contacts', list);
    Store.saveCurrentElderSnapshot();
    FormSync.pushAll();
    Store.syncToServer();
  }

  // 收到家人端"已处理"的告警:本地同一条也标成已处理,并带着最新状态上传
  // (不这样做的话,老人端下一次上传会把它翻回"待处理",家人端 4 秒后一拉就又变回来了)
  static applyRemoteAlertDone(a: Alert): void {
    if (Store.markAlertDone(a)) {
      Store.syncToServer();
    }
  }

  // ---------- 守护设置两台手机同步(血压判定标准) ----------
  // 哪一台手机改了都以它为准:带着改动时间即时推给另一台,并随整份状态上传后台;
  // 另一台没收到推送时(退到后台断开了),回到前台或下次轮询时从后台补上。
  //   guardTs      = 本机认账的最后一次改动时间,两台手机比对新旧用
  //   remoteGuardKey = 刚从另一台手机应用过来的那份,用来认出设置页 @Watch 的回声,不再传回去
  private static remoteGuardKey: string = '';
  private static applyingGuard: boolean = false;

  static guardSettings(): GuardSettings {
    return {
      thStd: (AppStorage.get('thStd') as boolean) ?? true,
      ts: (AppStorage.get('guardTs') as number) ?? 0
    };
  }

  private static guardKey(s: GuardSettings): string {
    return `${s.thStd ? 1 : 0}`;
  }

  // 本机改了设置:设置页把新值写进 AppStorage 后由 @Watch 调到这里
  static guardChanged(): void {
    const s: GuardSettings = Store.guardSettings();
    if (Store.applyingGuard || Store.guardKey(s) === Store.remoteGuardKey) {
      return;   // 这是刚从另一台手机应用过来的,不用再传回去
    }
    // 至少比已知的那份新 1 毫秒:两台手机时钟有偏差时,本机刚做的改动也不会被当成旧的
    AppStorage.setOrCreate('guardTs', Math.max(Date.now(), s.ts + 1));
    // 记进日志(hilog 里查 YianGuard):两台手机对不上时靠它看是谁改的、另一台有没有跟上
    hilog.info(0x0000, 'YianGuard', 'local change thStd=%{public}s ts=%{public}d',
      `${s.thStd}`, (AppStorage.get('guardTs') as number) ?? 0);
    SyncService.publishGuardSettings(Store.guardSettings());
    Store.syncToServer();
  }

  static applyRemoteGuard(s: GuardSettings): void {
    Store.adoptRemoteSettings(s);
  }

  // 采用另一台手机的那份设置(比本机认账的那次改动新才采用),返回值 = 有没有变的
  static adoptRemoteSettings(s: GuardSettings | undefined | null): boolean {
    if (s === undefined || s === null || typeof s.ts !== 'number') {
      return false;
    }
    const localTs: number = (AppStorage.get('guardTs') as number) ?? 0;
    if (!(s.ts > localTs)) {
      return false;
    }
    const cur: GuardSettings = Store.guardSettings();
    const next: GuardSettings = {
      thStd: typeof s.thStd === 'boolean' ? s.thStd : cur.thStd,
      ts: s.ts
    };
    const changed: boolean = Store.guardKey(next) !== Store.guardKey(cur);
    // 先记下这份再写值:设置页开着的时候 @Watch 会立刻调 guardChanged,靠它认出这不是本机改的
    const key: string = Store.guardKey(next);
    Store.remoteGuardKey = key;
    Store.applyingGuard = true;
    try {
      AppStorage.setOrCreate('guardTs', s.ts);
      AppStorage.setOrCreate('thStd', next.thStd);
    } finally {
      Store.applyingGuard = false;
    }
    setTimeout((): void => {
      if (Store.remoteGuardKey === key) {
        Store.remoteGuardKey = '';
      }
    }, 800);
    hilog.info(0x0000, 'YianGuard', 'adopted remote thStd=%{public}s ts=%{public}d changed=%{public}s',
      `${next.thStd}`, s.ts, `${changed}`);
    return changed;
  }

  // 老人端对齐家人手机上的改动。MQTT 断开的期间(老人端退到后台)家人端改了联系人、处理了告警,
  // 事件不会推过来,所以老人端回到前台/重新连上时看一眼后台:
  //   通讯录只认家人端传上去的那份;告警里已处理的,本地同一条跟着标成已处理
  private static aligning: boolean = false;

  static async alignWithFamily(): Promise<void> {
    if (Store.aligning || SyncService.currentRole() !== 'elder') {
      return;
    }
    const cur: ElderProfile | null = Store.activeElder();
    if (cur === null) {
      return;
    }
    Store.aligning = true;
    try {
      const remote: RemoteElderState | null = await DrugServer.fetchElderState(cur.id, cur.name, cur.phone);
      if (remote === null) {
        return;
      }
      // 后台这份是本机自己传的,或者看不出是哪台传的(旧版本 App 的快照没带设备标识):
      // 没有确定是另一台手机,就不拿它改本机数据
      const dev: string = remote.deviceId ?? '';
      if (dev.length === 0 || dev === SyncService.getDeviceId()) {
        return;
      }
      // 填了老人手机号时,后台那份必须是同一位老人(按手机号对上)才采用
      if (cur.phone.length > 0 && (remote.elderPhone ?? '') !== cur.phone) {
        return;
      }
      let changed: boolean = false;
      // 家人手机上改过的设置(血压判定标准):退到后台期间没收到推送的,这里补上
      if (Store.adoptRemoteSettings(remote.settings)) {
        changed = true;
      }
      const contacts: Contact[] = (AppStorage.get('contacts') as Contact[]) ?? [];
      if (remote.role === 'family' && remote.contacts !== undefined && remote.contacts.length > 0 &&
          JSON.stringify(remote.contacts) !== JSON.stringify(contacts)) {
        AppStorage.setOrCreate('contacts', remote.contacts);
        changed = true;
      }
      const remoteAlerts: Alert[] = remote.alerts ?? [];
      for (const ra of remoteAlerts) {
        if (ra.status === 'done' && Store.markAlertDone(ra)) {
          changed = true;
        }
      }
      if (changed) {
        Store.saveCurrentElderSnapshot();
        FormSync.pushAll();
        Store.syncToServer();
      }
    } finally {
      Store.aligning = false;
    }
  }

  // 紧急求助:拨打 callContact() 的电话。号码都没填时只提示,不影响已经发出的呼救告警
  // (呼救告警本身已经带着"请立即回电"的通知,这里不再另发一条来电记录)
  static dialPrimaryContact(ui: UIContext | null): void {
    const picked: Contact | null = Store.callContact();
    if (picked === null) {
      Notice.toast(ui, '呼救已通知家人。紧急联系人还没有填写电话号码，请家人在家人端「设置 → 紧急联系人管理」里填写，填写后可一键拨打', 4200);
      return;
    }
    Phone.dial(picked.phone).then((r: PhoneResult): void => {
      if (!r.ok) {
        Notice.toast(ui, r.tip);
      }
    });
  }

  // 一条来电/呼救消息对应的回拨号码 = "对方"的号码:对方是老人(或居家设备) → 老人号码;
  // 对方是家人 → 通讯录里同一位家人的号码;查不到返回 ''
  // "对方"按当前登录的角色判断:别人发来的,对方是发件人;自己发出的,对方是收件人
  // (老人端自己点「呼叫女儿」留下的记录,回拨应该打给女儿,不能打给老人自己)
  static callbackNumber(m: CmdMessage): string {
    const myRole: string = SyncService.currentRole();
    const mine: boolean = m.fromRole === myRole;
    if (m.fromRole === 'sensor') {
      return Phone.elderNumber();
    }
    if (mine ? myRole === 'family' : m.fromRole === 'elder') {
      return Phone.elderNumber();
    }
    const contacts: Contact[] = (AppStorage.get('contacts') as Contact[]) ?? [];
    // 对方的称呼到哪里找:别人发来的看发件人,自己发出的看正文里点到的人
    const where: string = mine ? m.text : m.fromName;
    let primary: string = '';
    for (const c of contacts) {
      if (!Phone.canDial(c.phone) || c.name.length === 0) {
        continue;
      }
      if (where.indexOf(c.name) >= 0) {
        return Phone.normalize(c.phone);
      }
      if (primary.length === 0 && c.primary) {
        primary = Phone.normalize(c.phone);
      }
    }
    return mine ? primary : '';
  }

  // 消息中心/顶部横幅上的"回拨":直接拨回对方的真实号码
  static dialBack(ui: UIContext | null, m: CmdMessage): void {
    const num: string = Store.callbackNumber(m);
    if (num.length === 0) {
      Notice.toast(ui, '对方还没有可拨打的电话号码', 2600);
      return;
    }
    Phone.dial(num).then((r: PhoneResult): void => {
      if (!r.ok) {
        Notice.toast(ui, r.tip);
      }
    });
  }

  static familyRelation(): string {
    return (AppStorage.get('familyRelation') as string) ?? '';
  }

  static familyName(): string {
    return (AppStorage.get('familyName') as string) ?? '';
  }

  // 当前登录家人的显示身份,如"女儿 张小雅";未确认身份时返回空串
  static familyLabel(): string {
    const n: string = Store.familyName();
    if (n.length === 0) {
      return '';
    }
    const r: string = Store.familyRelation();
    return r.length > 0 ? `${r} ${n}` : n;
  }

  // 本账号是否已确认过家人身份(身份与本次登录的手机号一致)
  static isFamilyKnown(): boolean {
    const phone: string = Store.loginPhone();
    const boundPhone: string = (AppStorage.get('familyPhone') as string) ?? '';
    return phone.length > 0 && boundPhone === phone && Store.familyName().length > 0;
  }

  static setFamilyIdentity(relation: string, name: string): void {
    AppStorage.setOrCreate('familyPhone', Store.loginPhone());
    AppStorage.setOrCreate('familyRelation', relation);
    AppStorage.setOrCreate('familyName', name);
    Store.ensureFamilyAsContact(relation, name);
    // 把预置历史告警里未指定具体人名的处理人同步成当前真实录入的家人姓名
    if (name.trim().length > 0) {
      const alerts: Alert[] = (AppStorage.get('alerts') as Alert[]) ?? [];
      let changed: boolean = false;
      const updated: Alert[] = alerts.map((a: Alert): Alert => {
        if (a.status === 'done' && (a.handler === '家人' || a.handler.endsWith('小雅'))) {
          changed = true;
          return { id: a.id, type: a.type, level: a.level, time: a.time, content: a.content, status: a.status, handler: name.trim(), method: a.method };
        }
        return a;
      });
      if (changed) {
        AppStorage.setOrCreate('alerts', updated);
      }
    }
  }

  // 更换守护老人时:恢复该姓氏的2位默认联系人(女儿+网格员),并单独保留/追加当前登录家人
  static resetContactsToCurrentFamily(): void {
    const list: Contact[] = Store.seedContacts();
    const famName: string = Store.familyName().trim();
    const famRel: string = Store.familyRelation().trim();
    const phone: string = Store.loginPhone();   // 存完整号码,联系人才能真实拨号(显示时再打码)
    if (famName.length > 0) {
      const idx: number = list.findIndex((c: Contact): boolean => c.name === famName);
      if (idx >= 0) {
        list[idx] = {
          name: famName,
          relation: famRel.length > 0 ? famRel : list[idx].relation,
          phone: phone.length > 0 ? phone : list[idx].phone,
          primary: list[idx].primary
        };
      } else {
        list.push({
          name: famName,
          relation: famRel.length > 0 ? famRel : '家人',
          phone: phone.length > 0 ? phone : '已绑定账号',
          primary: false
        });
      }
    }
    AppStorage.setOrCreate('contacts', list);
    Store.syncToServer();
  }

  // 后台已登记过该手机号的身份而本地未知时(换机/重装),直接沿用
  static adoptServerFamilyIdentity(relation: string, name: string): void {
    if (name.length === 0 || Store.isFamilyKnown() || Store.loginPhone().length === 0) {
      return;
    }
    Store.setFamilyIdentity(relation, name);
  }

  // 身份候选:来源于当前已录入的登录家人 + 紧急联系人列表
  static familyCandidates(): Contact[] {
    const out: Contact[] = [];
    const curName: string = Store.familyName();
    if (curName.length > 0) {
      out.push({
        name: curName,
        relation: Store.familyRelation().length > 0 ? Store.familyRelation() : '家人',
        phone: Store.maskedPhone(),
        primary: true
      });
    }
    const contacts: Contact[] = (AppStorage.get('contacts') as Contact[]) ?? [];
    for (const c of contacts) {
      if (c.name.length === 0 || out.some((x: Contact): boolean => x.name === c.name)) {
        continue;
      }
      const item: Contact = { name: c.name, relation: c.relation, phone: c.phone, primary: c.primary };
      out.push(item);
    }
    return out;
  }

  // 把登录页填写的家人单独追加到紧急联系人列表(保留原有的2位默认联系人,同名时只更新手机号/关系)
  static ensureFamilyAsContact(relation: string, name: string): void {
    const cleanName: string = name.trim();
    if (cleanName.length === 0) {
      return;
    }
    const cleanRel: string = relation.trim().length > 0 ? relation.trim() : '家人';
    const phone: string = Store.loginPhone();   // 存完整号码,联系人才能真实拨号(显示时再打码)
    const contacts: Contact[] = (AppStorage.get('contacts') as Contact[]) ?? [];
    const idx: number = contacts.findIndex((c: Contact): boolean => c.name === cleanName);
    if (idx >= 0) {
      const updated: Contact[] = contacts.slice(0);
      updated[idx] = {
        name: cleanName,
        relation: cleanRel,
        phone: phone.length > 0 ? phone : updated[idx].phone,
        primary: updated[idx].primary
      };
      AppStorage.setOrCreate('contacts', updated);
      return;
    }
    const hasPrimary: boolean = contacts.some((c: Contact): boolean => c.primary);
    const added: Contact = {
      name: cleanName,
      relation: cleanRel,
      phone: phone.length > 0 ? phone : '已绑定账号',
      primary: !hasPrimary
    };
    AppStorage.setOrCreate('contacts', contacts.concat([added]));
  }

  // 紧急求助时"会被通知并拨打"的那位:有填了号码的联系人就是他(同 callContact);
  // 都没填号码时是当前登录的家人(告警会通知到家人端),再没有就说"家人"。
  // 以前这里直接取通讯录第 1 位,没填号码的联系人也会被写成"并拨打其电话",和实际拨打的人对不上
  static primaryContactLabel(): string {
    const c: Contact | null = Store.callContact();
    if (c !== null) {
      return Store.contactLabel(c);
    }
    const fam: string = Store.familyLabel();
    return fam.length > 0 ? fam : '家人';
  }

  // 紧急求助确认框的说明:有可拨号码时写明打给谁,都没有时如实说暂时打不了
  static sosConfirmText(): string {
    const c: Contact | null = Store.callContact();
    if (c !== null) {
      return `将立即通知${Store.contactLabel(c)}，并拨打其电话，确认发起紧急求助?`;
    }
    return '将立即通知家人。紧急联系人还没有填写电话号码，暂时无法自动拨打，确认发起紧急求助?';
  }

  // 求助页"一键紧急呼叫"按钮下方的说明。带 contacts 参数的版本给页面渲染用(传页面订阅的 this.contacts,
  // 另一台设备改了通讯录才会重新渲染;见 takenCountOf 的说明)
  static sosSubtitleOf(contacts: Contact[]): string {
    const c: Contact | null = Store.callContactIn(contacts);
    if (c !== null) {
      return `按下后立即通知家人，并拨打${Store.contactLabel(c)}的电话`;
    }
    return '按下后立即通知家人（联系人还没填电话号码，暂时无法自动拨打）';
  }

  static sosSubtitle(): string {
    return Store.sosSubtitleOf((AppStorage.get('contacts') as Contact[]) ?? []);
  }

  // 周报可分享的其他家人(排除自己,仅来自已录入联系人/其他已登录账号)
  static shareCandidateLabels(): string[] {
    const self: string = Store.familyName();
    const out: string[] = [];
    for (const c of Store.familyCandidates()) {
      if (c.name.length === 0 || c.name === self) {
        continue;
      }
      out.push(c.relation.length > 0 ? `${c.relation} ${c.name}` : c.name);
    }
    return out;
  }

  // 最近 N 天血压日志(兼容不足7天或空白档案)
  static recentLogs(count: number): DayLog[] {
    const logs: DayLog[] = (AppStorage.get('logs') as DayLog[]) ?? [];
    if (logs.length <= count) {
      return logs;
    }
    return logs.slice(logs.length - count);
  }

  // 姓氏联动:登录设置姓名后调用,把已落盘的联系人/告警里的女儿称呼同步成当前姓
  static applySurname(): void {
    const dname: string = Store.daughterName();
    const contacts: Contact[] = (AppStorage.get('contacts') as Contact[]) ?? [];
    const newContacts: Contact[] = contacts.map((c: Contact): Contact => {
      if (c.relation === '女儿' && c.name.endsWith('小雅')) {
        return { name: dname, relation: c.relation, phone: c.phone, primary: c.primary };
      }
      return c;
    });
    AppStorage.set('contacts', newContacts);

    const alerts: Alert[] = (AppStorage.get('alerts') as Alert[]) ?? [];
    const newAlerts: Alert[] = alerts.map((a: Alert): Alert => {
      if (a.handler.endsWith('小雅')) {
        return { id: a.id, type: a.type, level: a.level, time: a.time, content: a.content, status: a.status, handler: dname, method: a.method };
      }
      return a;
    });
    AppStorage.set('alerts', newAlerts);
  }

  static nowHM(): string {
    const d: Date = new Date();
    const hh: string = d.getHours().toString().padStart(2, '0');
    const mm: string = d.getMinutes().toString().padStart(2, '0');
    return `${hh}:${mm}`;
  }

  static nowFull(): string {
    const d: Date = new Date();
    const mm: string = (d.getMonth() + 1).toString().padStart(2, '0');
    const dd: string = d.getDate().toString().padStart(2, '0');
    return `${mm}-${dd} ${Store.nowHM()}`;
  }

  static greeting(name?: string): string {
    const h: number = new Date().getHours();
    const n: string = name ?? Store.elderName();
    if (h >= 5 && h < 12) { return `早上好,${n}`; }
    if (h >= 12 && h < 14) { return `中午好,${n}`; }
    if (h >= 14 && h < 18) { return `下午好,${n}`; }
    if (h >= 18 && h < 23) { return `晚上好,${n}`; }
    return `夜深了,${n}`;
  }

  static abnormal(sys: number, dia: number): boolean {
    const std: boolean = (AppStorage.get('thStd') as boolean) ?? true;
    return std ? (sys >= 140 || dia >= 90) : (sys >= 135 || dia >= 85);
  }

  static pendingAlerts(): Alert[] {
    const all: Alert[] = (AppStorage.get('alerts') as Alert[]) ?? [];
    return all.filter(a => a.status === 'pending');
  }

  // ---------- 动作 ----------
  // count = 这件事里有几种药(服药打卡用:同一顿几种药算几次,一周打卡率按它加;不传就是不涉及)
  static heartbeat(what: string, count?: number): void {
    const list: ActivityEvent[] = (AppStorage.get('activities') as ActivityEvent[]) ?? [];
    // ts = 发生时刻(算"最近 7 天打卡了几次"要用);老数据没有 ts,只当展示用
    const item: ActivityEvent = { at: `今天 ${Store.nowHM()}`, what: what, ts: Date.now() };
    if (count !== undefined) {
      item.count = count;
    }
    // 多留一些(200 条):7 天 × 每天几次打卡,再加测量、发消息这些事,50 条不够算一周
    AppStorage.set('activities', [item].concat(list).slice(0, 200));
  }

  // ---------- 用药打卡:按天清零、按时间排序 ----------
  // 今天的日期串(yyyyMMdd)。taken 只在 takenDay 等于它时才算"今天吃过",过了半夜自动回到"没吃"
  static todayKey(): string {
    const now: Date = new Date();
    const p = (n: number): string => n < 10 ? '0' + n.toString() : n.toString();
    return `${now.getFullYear()}${p(now.getMonth() + 1)}${p(now.getDate())}`;
  }

  // 这种药今天的每一顿都吃过了 = 这种药今天吃完了(一天几次的药,吃过一顿还不算)
  static isTakenToday(m: Medication): boolean {
    if (m.times.length === 0 || m.takenDay !== Store.todayKey()) {
      return false;
    }
    for (let i: number = 0; i < m.times.length; i++) {
      if (!Store.isDoseTakenToday(m, i)) {
        return false;
      }
    }
    return true;
  }

  // 某一顿(这种药的第几个时间点)今天吃过没有
  static isDoseTakenToday(m: Medication, idx: number): boolean {
    return m.takenDay === Store.todayKey() && idx >= 0 && idx < m.taken.length && m.taken[idx];
  }

  // 把不是今天打的卡清掉(过了半夜、或者改过系统日期之后第一次进来)。幂等,返回有没有改动
  static rollMedDay(): boolean {
    const meds: Medication[] = (AppStorage.get('meds') as Medication[]) ?? [];
    const today: string = Store.todayKey();
    let changed: boolean = false;
    const out: Medication[] = [];
    for (const m of meds) {
      if (m.takenDay === today || !m.taken.some((v: boolean): boolean => v)) {
        out.push(m);
        continue;
      }
      changed = true;
      const cleared: Medication = {
        id: m.id, name: m.name, dose: m.dose, times: m.times,
        taken: m.taken.map((): boolean => false), takenDay: ''
      };
      if (m.photoUri !== undefined) { cleared.photoUri = m.photoUri; }
      if (m.note !== undefined) { cleared.note = m.note; }
      out.push(cleared);
    }
    if (changed) {
      AppStorage.set('meds', out);
      FormSync.pushAll();   // 桌面用药卡片跟着回到"还没吃"
    }
    return changed;
  }

  // 给某种药打卡,没说是哪一顿:记它今天最先该吃的那一顿
  static markTaken(id: number): void {
    const meds: Medication[] = (AppStorage.get('meds') as Medication[]) ?? [];
    for (const d of Store.pendingDoses(meds)) {
      if (d.medId === id) {
        Store.markDoses([d]);
        return;
      }
    }
  }

  // 给某一顿打卡(用药页那一行的"已吃药")
  static markDoseTaken(id: number, idx: number): void {
    Store.markDoses([{ medId: id, idx: idx, time: '' }]);
  }

  // 一次打卡"现在这一顿":和最先该吃的那一顿同一时间、还没吃的药一起记上
  // (首页的"已吃药"主按钮 / 吃药提醒条上的按钮用)。返回 '' = 打卡成功,否则是没打卡的原因
  static takeDueNow(): string {
    Store.rollMedDay();
    const meds: Medication[] = (AppStorage.get('meds') as Medication[]) ?? [];
    if (Store.dueDoseOf(meds) === null) {
      return meds.length > 0 ? '今天的药都吃完了' : '还没有添加用药计划';
    }
    Store.markDoses(Store.dueDosesOf(meds));
    return '';
  }

  // ---------- 按"顿"看今天的药(一顿 = 某种药的第几个时间点;只有一个时间点的药就是一顿) ----------
  // "早 8:00" → 480(当天的第几分钟);写得不认识的返回 -1
  static timeMinutes(time: string): number {
    const at: RegExpMatchArray | null = time.match(/(\d{1,2}):(\d{2})/);
    if (at === null) {
      return -1;
    }
    return Number(at[1]) * 60 + Number(at[2]);
  }

  // 现在到了这个时间没有(时间写得不认识的当作到了)
  static timeDueNow(time: string): boolean {
    const t: number = Store.timeMinutes(time);
    if (t < 0) {
      return true;
    }
    const now: Date = new Date();
    return now.getHours() * 60 + now.getMinutes() >= t;
  }

  // 今天所有的顿,按时间从早到晚(时间不认识的排在最后),同一时间按添加顺序
  static doseList(meds: Medication[]): Dose[] {
    const out: Dose[] = [];
    for (const m of meds) {
      for (let i: number = 0; i < m.times.length; i++) {
        const d: Dose = { medId: m.id, idx: i, time: m.times[i] };
        out.push(d);
      }
    }
    out.sort((a: Dose, b: Dose): number => {
      const ta: number = Store.timeMinutes(a.time);
      const tb: number = Store.timeMinutes(b.time);
      if (ta < 0 && tb >= 0) {
        return 1;
      }
      if (tb < 0 && ta >= 0) {
        return -1;
      }
      return ta - tb;
    });
    return out;
  }

  // 这一顿对应的那种药
  static medOf(d: Dose, meds: Medication[]): Medication | null {
    for (const m of meds) {
      if (m.id === d.medId) {
        return m;
      }
    }
    return null;
  }

  // 今天还没吃的顿,按时间从早到晚
  static pendingDoses(meds: Medication[]): Dose[] {
    const out: Dose[] = [];
    for (const d of Store.doseList(meds)) {
      const m: Medication | null = Store.medOf(d, meds);
      if (m !== null && !Store.isDoseTakenToday(m, d.idx)) {
        out.push(d);
      }
    }
    return out;
  }

  // 下一顿 = 今天还没吃、按时间排最先的那一顿(都吃完了是 null)。
  // 还没到点也会返回它,首页据此写"下一次用药";到没到点用 timeDueNow 判断
  static dueDoseOf(meds: Medication[]): Dose | null {
    const p: Dose[] = Store.pendingDoses(meds);
    return p.length > 0 ? p[0] : null;
  }

  // 现在这一顿里同一时间的所有药(几种药一起吃时,首页主卡一起列出来、一键一起打卡)
  static dueDosesOf(meds: Medication[]): Dose[] {
    const due: Dose | null = Store.dueDoseOf(meds);
    if (due === null) {
      return [];
    }
    const out: Dose[] = [];
    for (const d of Store.pendingDoses(meds)) {
      if (d.time === due.time) {
        out.push(d);
      }
    }
    return out;
  }

  // 同上,直接读 AppStorage(给不订阅界面的地方用:消息条 / 桌面卡片提醒 / 智能体)。先把过期的打卡清掉
  static dueDose(): Dose | null {
    Store.rollMedDay();
    return Store.dueDoseOf((AppStorage.get('meds') as Medication[]) ?? []);
  }

  // 给这几顿打卡(首页"已吃药"一次打的是同一顿的几种药:算一次动作、记一条动态、给家人发一条消息)。已经吃过的不重复记
  private static markDoses(doses: Dose[]): void {
    Store.rollMedDay();
    const meds: Medication[] = (AppStorage.get('meds') as Medication[]) ?? [];
    // 打卡前还有没吃的药:用来认出"这一下正好吃完最后一顿"
    const hadDue: boolean = Store.dueDoseOf(meds) !== null;
    const today: string = Store.todayKey();
    const names: string[] = [];
    const lines: string[] = [];
    const out: Medication[] = [];
    for (const m of meds) {
      let item: Medication = m;
      for (const d of doses) {
        if (d.medId !== m.id || d.idx < 0 || d.idx >= m.times.length || Store.isDoseTakenToday(item, d.idx)) {
          continue;
        }
        // 换了一天、或者标记和时间点对不上:先把旧标记清掉,再记这一顿
        const tk: boolean[] = (item.takenDay === today && item.taken.length === item.times.length)
          ? item.taken.slice() : item.times.map((): boolean => false);
        tk[d.idx] = true;
        const time: string = item.times[d.idx];
        item = { id: item.id, name: item.name, dose: item.dose, times: item.times, taken: tk, takenDay: today };
        if (m.photoUri !== undefined) { item.photoUri = m.photoUri; }
        if (m.note !== undefined) { item.note = m.note; }
        // 一天几次的药带上时间,免得分不清记的是哪一顿
        names.push(item.times.length > 1 ? `${item.name}(${time})` : item.name);
        lines.push(`${item.name} ${item.dose} · ${time}`);
      }
      out.push(item);
    }
    if (names.length === 0) {
      return;
    }
    AppStorage.set('meds', out);
    Store.heartbeat(`服药打卡 · ${names.join('、')}`, names.length);
    // 打卡这一下顺手告诉家人:家人端顶部会出现"用药打卡 · 12:35 已吃药:…"
    if (SyncService.currentRole() === 'elder') {
      Store.sendMessage('medTaken', `${Store.nowHM()} 已吃药：${lines.length === 1 ? lines[0] : names.join('、')}`);
    }
    Store.syncToServer();
    // 最后一顿打卡完成的这一下,直接语音播报"今天的药都吃完了,真棒"(首页圆钮 / 用药页 / 智能体打卡共用)
    if (hadDue && Store.dueDoseOf(out) === null) {
      Store.speakAllTaken();
    }
  }

  // 撤销某一顿的打卡(用药页点绿勾):只把这一顿改回"没吃",今天吃过的其他顿不动
  static undoDoseTaken(id: number, idx: number): void {
    const meds: Medication[] = (AppStorage.get('meds') as Medication[]) ?? [];
    const out: Medication[] = [];
    let undoneName: string = '';
    for (const m of meds) {
      if (m.id !== id) {
        out.push(m);
        continue;
      }
      const tk: boolean[] = (m.takenDay === Store.todayKey() && m.taken.length === m.times.length)
        ? m.taken.slice() : m.times.map((): boolean => false);
      if (idx >= 0 && idx < tk.length) {
        tk[idx] = false;
      }
      undoneName = m.times.length > 1 && idx >= 0 && idx < m.times.length ? `${m.name}(${m.times[idx]})` : m.name;
      const item: Medication = { id: m.id, name: m.name, dose: m.dose, times: m.times, taken: tk, takenDay: m.takenDay };
      if (m.photoUri !== undefined) { item.photoUri = m.photoUri; }
      if (m.note !== undefined) { item.note = m.note; }
      out.push(item);
    }
    AppStorage.set('meds', out);
    Store.heartbeat(`撤销打卡 · ${undoneName}(误触保护)`);
    Store.syncToServer();
  }

  static removeMedication(id: number): void {
    const meds: Medication[] = (AppStorage.get('meds') as Medication[]) ?? [];
    const out: Medication[] = meds.filter(m => m.id !== id);
    AppStorage.set('meds', out);
    Store.syncToServer();
  }

  // 给已经加过的药补一张药盒照片(2026-12-20 用户说:早先加的药没有照片、默认图不好看,后面加的能用自己拍的照片)。
  // 在"我的药品"里点药的小图 → 拍一张 / 从相册选(见 MedView.photoSheet)。path 传 '' = 不用照片了,回到默认的药盒图。
  // 返回换下来的那张照片的路径(没有、或者没这种药就是 ''),调用的人自己把文件删掉。
  // 照片文件只在这台手机上:同步到另一台手机的是路径,那边读不到文件,照旧显示默认图
  static setMedPhoto(id: number, path: string): string {
    const meds: Medication[] = (AppStorage.get('meds') as Medication[]) ?? [];
    const at: number = meds.findIndex((m: Medication): boolean => m.id === id);
    if (at < 0) {
      return '';
    }
    const m: Medication = meds[at];
    const one: Medication = { id: m.id, name: m.name, dose: m.dose, times: m.times, taken: m.taken };
    if (m.takenDay !== undefined) { one.takenDay = m.takenDay; }
    if (m.note !== undefined) { one.note = m.note; }
    if (path.length > 0) { one.photoUri = path; }
    const out: Medication[] = meds.slice();
    out[at] = one;
    AppStorage.set('meds', out);
    Store.syncToServer();
    return m.photoUri ?? '';
  }

  // times = 每天哪几顿吃(如 ['早 8:00', '晚 18:30']):同一时间只存一份;一个都没传时按"早 8:00"
  static addMedication(name: string, dose: string, times: string[], photoUri?: string, note?: string): void {
    const meds: Medication[] = (AppStorage.get('meds') as Medication[]) ?? [];
    const maxId: number = meds.length > 0 ? Math.max(...meds.map(m => m.id)) : 0;
    const list: string[] = [];
    for (const t of times) {
      if (t.trim().length > 0 && list.indexOf(t.trim()) < 0) {
        list.push(t.trim());
      }
    }
    if (list.length === 0) {
      list.push('早 8:00');
    }
    const item: Medication = { id: maxId + 1, name: name, dose: dose, times: list, taken: list.map((): boolean => false) };
    if (photoUri && photoUri.length > 0) {
      item.photoUri = photoUri;
    }
    if (note && note.length > 0) {
      item.note = note;
    }
    AppStorage.set('meds', meds.concat([item]));
    Store.heartbeat(`添加药品 · ${name}`);
    Store.syncToServer();
  }

  // temp = 体温(℃),不填就沿用它原来的 36.5
  static addRecord(sys: number, dia: number, hr: number, temp: number = 0): boolean {
    const abn: boolean = Store.abnormal(sys, dia);
    const records: HealthRecord[] = (AppStorage.get('records') as HealthRecord[]) ?? [];
    const maxId: number = records.length > 0 ? Math.max(...records.map(r => r.id)) : 0;
    const item: HealthRecord = {
      id: maxId + 1, label: `今天 ${Store.nowHM()}`, sys: sys, dia: dia, hr: hr, abnormal: abn,
      temp: temp >= 30 && temp <= 45 ? temp : 0
    };
    AppStorage.setOrCreate('records', [item].concat(records));
    // 同步追加到趋势日志(空白建档模式下录入首条数据即可立即出图和周报)
    const logs: DayLog[] = (AppStorage.get('logs') as DayLog[]) ?? [];
    const nextDay: number = logs.length > 0 ? logs[logs.length - 1].day + 1 : 1;
    const logItem: DayLog = {
      day: nextDay, sys: sys, dia: dia, hr: hr, temp: temp >= 30 && temp <= 45 ? temp : 36.5
    };
    const nextLogs: DayLog[] = logs.concat([logItem]);
    AppStorage.setOrCreate('logs', nextLogs.length > 30 ? nextLogs.slice(nextLogs.length - 30) : nextLogs);
    Store.heartbeat('测量血压/脉率');
    Store.syncToServer();
    if (abn) {
      Store.raiseAlert('health', '关注', `血压 ${sys}/${dia} 偏高,建议复诊调整用药`);
    }
    return abn;
  }

  static raiseAlert(type: string, level: string, content: string): void {
    // 已下线的告警(水位 / 跌倒 / 燃气 / 明火):不再挂出来
    if (Persist.isRetiredAlert(type)) {
      return;
    }
    const alerts: Alert[] = (AppStorage.get('alerts') as Alert[]) ?? [];
    const maxId: number = alerts.length > 0 ? Math.max(...alerts.map(a => a.id)) : 0;
    const item: Alert = { id: maxId + 1, type: type, level: level, time: Store.nowFull(), content: content, status: 'pending', handler: '', method: '' };
    AppStorage.set('alerts', [item].concat(alerts));
    Store.syncToServer();
    // 跨设备:告警同步给另一端
    SyncService.publish('alert', JSON.stringify(item));
    // 紧急告警同时进消息中心并弹窗(SOS 这类需要马上知道的强提醒)
    if (level === '紧急') {
      const role: string = SyncService.currentRole();
      const famSender: string = Store.familyLabel().length > 0 ? Store.familyLabel() : Store.daughterName();
      const msg: CmdMessage = {
        id: SyncService.getDeviceId() + '_a_' + Date.now().toString() + '_' + Math.floor(Math.random() * 1000).toString(),
        kind: 'sos', fromRole: role, toRole: SyncService.otherRole(),
        fromName: role === 'elder' ? Store.elderName() : famSender,
        text: content, time: item.time, read: false, status: 'incoming',
        elderId: Store.activeElderId()
      };
      SyncService.sendMessage(msg);
    }
  }

  // 跨设备:把一条聊天消息同步给另一端
  static syncChat(msg: ChatMsg): void {
    SyncService.publish('chat', JSON.stringify(msg));
  }

  // 跨设备:远程消警(发往 RK2206 板子的 yian/control)
  // 返回是否真的发出去了。v3.61(用户 2026-12-06 定):开发板正在报警才发;MQTT 放在手机上时还要板子真的
  // 接在本机 broker 上。发不出去的原因见 ackBlocked,按钮不会"假成功"
  static remoteAck(type: string): boolean {
    if (!SyncService.ackAlarm(type)) {
      return false;
    }
    AppStorage.setOrCreate('lastSensorAckTs', Date.now());
    return true;
  }

  // 一键远程消警(对齐 RK2206 v3.27):不带 type 发送 {"cmd":"ack"},板端全消并进入 60 秒静默观察窗
  static remoteAckAll(): boolean {
    if (!SyncService.ackAlarm()) {
      return false;
    }
    AppStorage.setOrCreate('lastSensorAckTs', Date.now());
    return true;
  }

  // 现在为什么不能远程消警('' = 可以):开发板没在报警,或者板子没接入
  static ackBlocked(type: string = ''): string {
    return SyncService.ackBlocked(type);
  }

  // 让开发板自己模拟一段燃气泄漏 / 明火(固件的演示模式,用户 2026-12-06:宿舍里没法真的放气、点火)。
  // 板子走真实检测那一套,所以得板子在线、家里这时没在报警。返回 '' = 指令已发出,否则是原因
  static demoAlarm(type: string): string {
    const t: string = type === 'fire' ? 'fire' : 'gas';
    if (SyncService.boardAlarming('')) {
      return '家中环境正在报警，请先处理';
    }
    if (!SyncService.boardOnline() || !SyncService.sendControl('{"cmd":"demo","type":"' + t + '"}')) {
      return '居家设备暂未接入，无法模拟';
    }
    return '';
  }

  // ---------- 点对点消息(消息中心) ----------
  static sendMessage(kind: string, text: string): void {
    const fromRole: string = SyncService.currentRole();
    const toRole: string = SyncService.otherRole();
    const famSender: string = Store.familyLabel().length > 0 ? Store.familyLabel() : Store.daughterName();
    const fromName: string = fromRole === 'elder' ? Store.elderName() : famSender;
    const msg: CmdMessage = {
      id: SyncService.getDeviceId() + '_' + Date.now().toString() + '_' + Math.floor(Math.random() * 1000).toString(),
      kind: kind,
      fromRole: fromRole,
      toRole: toRole,
      fromName: fromName,
      text: text,
      time: Store.nowFull(),
      read: false,
      status: kind === 'call' ? 'incoming' : 'sent',
      elderId: Store.activeElderId()
    };
    SyncService.sendMessage(msg);
    Store.heartbeat(`发送消息 · ${kind}`);
  }

  // AI 助手把一次问答打包成 ai 消息投递给对方端(不是硬同步 chats 数组)
  static sendAiChat(question: string, answer: string): void {
    const role: string = SyncService.currentRole();
    const famSender: string = Store.familyLabel().length > 0 ? Store.familyLabel() : Store.daughterName();
    const msg: CmdMessage = {
      id: SyncService.getDeviceId() + '_ai_' + Date.now().toString() + '_' + Math.floor(Math.random() * 1000).toString(),
      kind: 'ai', fromRole: role, toRole: SyncService.otherRole(),
      fromName: role === 'elder' ? Store.elderName() : famSender,
      text: '问:' + question + '\n答:' + answer,
      time: Store.nowFull(), read: false, status: 'sent',
      elderId: Store.activeElderId()
    };
    SyncService.sendMessage(msg);
  }

  // 全部消息(不分老人)。只读;要改其中一条时从这里取整份再整份写回(见 markMessageRead)
  static messages(): CmdMessage[] {
    return (AppStorage.get('messages') as CmdMessage[]) ?? [];
  }

  // 这条消息说的是哪位老人:新消息带着老人编号;旧存档没带,按发件人 / 正文里出现的老人称呼认;
  // 都认不出来(比如"该吃药了"这种不带名字的)算第一位老人的 —— 绑第二位老人之前,消息都是关于第一位老人的
  static msgElderId(m: CmdMessage): string {
    if (m.elderId !== undefined && m.elderId.length > 0) {
      return m.elderId;
    }
    const list: ElderProfile[] = Store.boundElders();
    for (const e of list) {
      if (e.name.length > 0 && (m.fromName.indexOf(e.name) >= 0 || m.text.indexOf(e.name) >= 0)) {
        return e.id;
      }
    }
    return list.length > 0 ? list[0].id : Store.activeElderId();
  }

  // 复制一条消息时把"说的是哪位老人"带上(逐个字段抄的对象字面量,不带上就丢了)
  private static keepElder(copy: CmdMessage, from: CmdMessage): CmdMessage {
    if (from.elderId !== undefined) {
      copy.elderId = from.elderId;
    }
    return copy;
  }

  // 家人端一次只看一位老人:消息中心、未读数、进页面时弹的横幅都只算当前查看的这一位的。
  // 老人端本来就只有自己一位,全算
  static messageShownNow(m: CmdMessage): boolean {
    if (SyncService.currentRole() !== 'family') {
      return true;
    }
    return Store.msgElderId(m) === Store.activeElderId();
  }

  static elderMessages(): CmdMessage[] {
    return Store.messages().filter((m: CmdMessage): boolean => Store.messageShownNow(m));
  }

  // 另一台设备发来的告警,说的是别的老人(家人端正看着李爷爷,老人手机上传来的是张奶奶的):记到那位老人自己的
  // 快照里,不往当前这位老人的告警里塞。返回 false = 没归到别的老人名下(elderId 为空 = 对面的 App 是旧版,
  // 或者本机没绑这位老人),调用方照旧记到当前这位名下
  static alertForOtherElder(elderId: string | undefined, a: Alert): boolean {
    const id: string = (elderId ?? '').trim();
    if (id.length === 0 || id === Store.activeElderId()) {
      return false;
    }
    const map: Record<string, ElderSnapshot> = Store.loadSnapshots();
    const snap: ElderSnapshot | undefined = map[id];
    if (snap === undefined) {
      return false;
    }
    const list: Alert[] = Store.pruneDoneAlerts(Persist.keepLiveAlerts([a].concat(snap.alerts ?? [])));
    map[id] = {
      elderId: snap.elderId, meds: snap.meds, records: snap.records, logs: snap.logs, alerts: list,
      sensors: snap.sensors, activities: snap.activities, contacts: snap.contacts, chats: snap.chats,
      updatedAt: Store.nowFull(), updatedTs: Math.max(Date.now(), snap.updatedTs ?? 0)
    };
    Store.writeSnapshots(map);
    return true;
  }

  // 同上,另一台设备发来的一段助手对话
  static chatForOtherElder(elderId: string | undefined, m: ChatMsg): boolean {
    const id: string = (elderId ?? '').trim();
    if (id.length === 0 || id === Store.activeElderId()) {
      return false;
    }
    const map: Record<string, ElderSnapshot> = Store.loadSnapshots();
    const snap: ElderSnapshot | undefined = map[id];
    if (snap === undefined) {
      return false;
    }
    const chats: ChatMsg[] = (snap.chats ?? []).concat([m]);
    map[id] = {
      elderId: snap.elderId, meds: snap.meds, records: snap.records, logs: snap.logs, alerts: snap.alerts,
      sensors: snap.sensors, activities: snap.activities, contacts: snap.contacts, chats: chats,
      updatedAt: Store.nowFull(), updatedTs: Math.max(Date.now(), snap.updatedTs ?? 0)
    };
    Store.writeSnapshots(map);
    return true;
  }

  // 发给当前角色的未读数(周报仅统计发给当前家人身份的未读条目,不把本人发出的计入未读;家人端只算当前查看的老人)
  static unreadCount(): number {
    const role: string = SyncService.currentRole();
    const myName: string = Store.familyName().trim();
    return Store.elderMessages().filter((m: CmdMessage): boolean => {
      if (m.toRole !== role || m.read) {
        return false;
      }
      if (m.kind === 'report') {
        if (m.fromRole !== 'other_family') {
          return false;
        }
        if (myName.length > 0 && m.fromName.indexOf(myName) >= 0) {
          return false;
        }
      }
      return true;
    }).length;
  }

  // 按"家人姓名:周报ID"记录该收件人是否已读过此周报,避免切老人端再切回家人端重复弹窗
  private static isReportReadBy(name: string, id: string): boolean {
    const clean: string = name.trim();
    if (clean.length === 0) {
      return false;
    }
    const keys: string[] = (AppStorage.get('reportReadKeys') as string[]) ?? [];
    return keys.includes(`${clean}:${id}`);
  }

  private static markReportReadBy(name: string, id: string): void {
    const clean: string = name.trim();
    if (clean.length === 0 || id.length === 0) {
      return;
    }
    const key: string = `${clean}:${id}`;
    const keys: string[] = (AppStorage.get('reportReadKeys') as string[]) ?? [];
    if (!keys.includes(key)) {
      AppStorage.setOrCreate('reportReadKeys', keys.concat([key]));
    }
  }

  static markMessageRead(id: string): void {
    let isReport: boolean = false;
    const out: CmdMessage[] = Store.messages().map((m: CmdMessage): CmdMessage => {
      if (m.id === id) {
        if (m.kind === 'report') {
          isReport = true;
        }
        if (!m.read) {
          return Store.keepElder({ id: m.id, kind: m.kind, fromRole: m.fromRole, toRole: m.toRole,
            fromName: m.fromName, text: m.text, time: m.time, read: true, status: m.status }, m);
        }
      }
      return m;
    });
    AppStorage.set('messages', out);
    if (isReport && Store.familyName().trim().length > 0) {
      Store.markReportReadBy(Store.familyName(), id);
    }
  }

  // 取最新一条发给当前角色的未读消息(用于老人↔家人切端时弹出呼救/来电/提醒;周报不随切端重弹)
  static peekUnread(): CmdMessage | null {
    const role: string = SyncService.currentRole();
    const list: CmdMessage[] = Store.elderMessages().filter((m: CmdMessage): boolean =>
      m.toRole === role && !m.read && m.kind !== 'report');
    return list.length > 0 ? list[0] : null;
  }

  // 进首页时把"还没提醒过"的未读消息推给顶部横幅(同一条未读消息只弹一次,之后靠消息角标提示)
  static checkIncoming(): void {
    const role: string = SyncService.currentRole();
    const list: CmdMessage[] = Store.elderMessages().filter((m: CmdMessage): boolean =>
      m.toRole === role && !m.read && m.kind !== 'report' && !Notice.wasNotified(m.id));
    // 没有要提醒的就清空,防止切角色重复弹旧消息
    AppStorage.set('popupMessage', list.length > 0 ? JSON.stringify(list[0]) : '');
  }

  static handleAlert(id: number, method: string): void {
    const handlerName: string = Store.familyName().length > 0 ? Store.familyName() : Store.daughterName();
    const alerts: Alert[] = (AppStorage.get('alerts') as Alert[]) ?? [];
    let done: Alert | null = null;
    for (const a of alerts) {
      if (a.id === id && a.status !== 'done') {
        done = { id: a.id, type: a.type, level: a.level, time: a.time, content: a.content,
          status: 'done', handler: handlerName, method: method };
        break;
      }
    }
    if (done === null) {
      return;   // 这条告警不存在或已经处理过
    }
    const item: Alert = done;
    const out: Alert[] = alerts.map((a: Alert): Alert => {
      return (a.id === id && a.status !== 'done') ? item : a;
    });
    AppStorage.set('alerts', out);
    Store.pruneHandledAlerts();   // 这一类已处理的满了 5 条:最早的那条让位
    Store.syncToServer();
    // 两台真机:老人手机上同一条告警也要变成已处理(单台手机上这条事件会被自己按角色过滤掉)
    SyncService.publishAlertDone(item);
  }

  // ---------- 已处理告警的保留规则 ----------
  // 每一类告警(类型 + 级别)的已处理记录只留最新 KEEP_DONE 条,更早的系统自动删除。
  // 列表新的在前,告警处理完还留在原位,所以同一类排在前的就是最新的。待处理的不受影响
  static readonly KEEP_DONE: number = 5;

  private static pruneDoneAlerts(list: Alert[]): Alert[] {
    const keptCount: Map<string, number> = new Map<string, number>();
    const out: Alert[] = [];
    for (const a of list) {
      if (a.status === 'done') {
        const key: string = `${a.type}|${a.level}`;
        const n: number = keptCount.get(key) ?? 0;
        if (n >= Store.KEEP_DONE) {
          continue;
        }
        keptCount.set(key, n + 1);
      }
      out.push(a);
    }
    return out;
  }

  // 把保留规则落实到当前告警列表;确实删掉了旧记录时返回 true
  static pruneHandledAlerts(): boolean {
    const alerts: Alert[] = (AppStorage.get('alerts') as Alert[]) ?? [];
    const kept: Alert[] = Store.pruneDoneAlerts(alerts);
    if (kept.length === alerts.length) {
      return false;
    }
    AppStorage.setOrCreate('alerts', kept);
    return true;
  }

  // 按家人端处理后的那条告警,把本地同一条标成已处理;找不到或已经处理过时返回 false。
  // 按 类型+时间+内容 认(传感器告警在两台手机上是各自生成的,编号可能对不上;同编号也不一定是同一条)
  private static markAlertDone(remote: Alert): boolean {
    const alerts: Alert[] = (AppStorage.get('alerts') as Alert[]) ?? [];
    let hit: Alert | null = null;
    for (const a of alerts) {
      if (a.status !== 'done' && Store.sameAlert(a, remote)) {
        hit = a;
        break;
      }
    }
    if (hit === null) {
      return false;
    }
    const target: Alert = hit;
    const out: Alert[] = alerts.map((a: Alert): Alert => {
      if (a === target) {
        return { id: a.id, type: a.type, level: a.level, time: a.time, content: a.content,
          status: 'done', handler: remote.handler, method: remote.method };
      }
      return a;
    });
    AppStorage.set('alerts', out);
    Store.pruneHandledAlerts();
    return true;
  }

  static setSensor(type: string, status: string): void {
    const sensors: SensorState[] = (AppStorage.get('sensors') as SensorState[]) ?? [];
    const out: SensorState[] = sensors.map(s => {
      if (s.type === type) {
        return { type: s.type, label: s.label, status: status };
      }
      return s;
    });
    AppStorage.set('sensors', out);
    Store.syncToServer();
  }

  static sensorsNormal(): boolean {
    const sensors: SensorState[] = (AppStorage.get('sensors') as SensorState[]) ?? [];
    // "滴水"是提示级(不小心溅水),不算异常;只有"异常"才亮"有异常"角标
    return sensors.every(s => s.status === '正常' || s.status === '滴水');
  }

  // 演示:模拟发现明火(无板或现场快速演示用)
  static fireDemo(): void {
    Store.setSensor('fire', '异常');
    Store.raiseAlert('fire', '紧急', '火焰传感器检测到明火,请立即处置并远离火源');
  }

  // 把当前老人核心监测快照同步给自建后台(按老人分户存储,带递增时间戳防轮询回滚)并刷新桌面服务卡片
  static syncToServer(): void {
    FormSync.pushAll();
    const ts: number = Date.now();
    Store.saveCurrentElderSnapshot(ts);
    const alerts: Alert[] = (AppStorage.get('alerts') as Alert[]) ?? [];
    const pending: number = alerts.filter((a: Alert): boolean => a.status === 'pending').length;
    const cur: ElderProfile | null = Store.activeElder();
    const extra: RemoteElderState = {
      elderId: cur !== null ? cur.id : Store.elderName(),
      elderPhone: cur !== null ? cur.phone : Store.loginPhone(),
      elderName: Store.elderName(),
      elderAge: (AppStorage.get('elderAge') as number) ?? 72,
      liveAlone: (AppStorage.get('elderLiveAlone') as boolean) ?? true,
      meds: (AppStorage.get('meds') as Medication[]) ?? [],
      records: (AppStorage.get('records') as HealthRecord[]) ?? [],
      logs: (AppStorage.get('logs') as DayLog[]) ?? [],
      alerts: alerts,
      sensors: (AppStorage.get('sensors') as SensorState[]) ?? [],
      activities: (AppStorage.get('activities') as ActivityEvent[]) ?? [],
      contacts: (AppStorage.get('contacts') as Contact[]) ?? [],
      settings: Store.guardSettings(),
      updatedTs: ts
    };
    DrugServer.syncState(Store.elderName(), Store.lastBp(), Store.takenCount(), Store.totalCount(), pending, extra);
  }

  // ---------- 多老人绑定与一键切换(默认只有当前登录的 1 位,在设置页「添加老人」里新增) ----------
  static boundElders(): ElderProfile[] {
    return (AppStorage.get('boundElders') as ElderProfile[]) ?? [];
  }

  static activeElderId(): string {
    const id: string = (AppStorage.get('activeElderId') as string) ?? '';
    if (id.length > 0) {
      return id;
    }
    const list: ElderProfile[] = Store.boundElders();
    return list.length > 0 ? list[0].id : '';
  }

  static activeElder(): ElderProfile | null {
    const list: ElderProfile[] = Store.boundElders();
    const id: string = Store.activeElderId();
    for (const e of list) {
      if (e.id === id) {
        return e;
      }
    }
    return list.length > 0 ? list[0] : null;
  }

  static activeElderHasSensor(): boolean {
    const cur: ElderProfile | null = Store.activeElder();
    return cur === null ? true : cur.hasSensor;
  }

  // 居家传感所有老人都绑定,不再固定只绑一位。旧存档是按"独占"存的,没绑的那几位这里一并补上(幂等)
  static migrateElderSensors(): void {
    const list: ElderProfile[] = Store.boundElders();
    if (list.length === 0 || list.every((e: ElderProfile): boolean => e.hasSensor)) {
      return;
    }
    AppStorage.setOrCreate('boundElders', list.map((e: ElderProfile): ElderProfile => ({
      id: e.id, name: e.name, age: e.age, phone: e.phone, liveAlone: e.liveAlone, hasSensor: true
    })));
  }

  // 水位传感器已下线(见 Persist.keepLiveSensors):每位老人的快照里还存着它的卡片、它发的旧提示,
  // 或者提到它的旧对话,一并清掉(幂等)。当前这位老人的传感器/告警列表由 Persist.ensure() 清
  static migrateDropWater(): void {
    const map: Record<string, ElderSnapshot> = Store.loadSnapshots();
    let changed: boolean = false;
    for (const id of Object.keys(map)) {
      const snap: ElderSnapshot | undefined = map[id];
      if (snap === undefined) {
        continue;
      }
      const oldSensors: SensorState[] = snap.sensors ?? [];
      const oldAlerts: Alert[] = snap.alerts ?? [];
      const oldChats: ChatMsg[] = snap.chats ?? [];
      const sensors: SensorState[] = Persist.keepLiveSensors(oldSensors);
      const alerts: Alert[] = Persist.keepLiveAlerts(oldAlerts);
      const chats: ChatMsg[] = oldChats.filter((m: ChatMsg): boolean => !Persist.chatMentionsRetiredSensor(m));
      if (sensors.length !== oldSensors.length || alerts.length !== oldAlerts.length || chats.length !== oldChats.length) {
        snap.sensors = sensors;
        snap.alerts = alerts;
        snap.chats = chats;
        changed = true;
      }
    }
    if (changed) {
      Store.writeSnapshots(map);
    }
  }

  private static loadSnapshots(): Record<string, ElderSnapshot> {
    const raw: string = (AppStorage.get('elderSnapshotsJson') as string) ?? '{}';
    try {
      const obj: Record<string, ElderSnapshot> = JSON.parse(raw) as Record<string, ElderSnapshot>;
      return obj ?? {};
    } catch (e) {
      return {};
    }
  }

  private static writeSnapshots(map: Record<string, ElderSnapshot>): void {
    try {
      AppStorage.setOrCreate('elderSnapshotsJson', JSON.stringify(map));
    } catch (e) {
      // 忽略序列化异常
    }
  }

  static saveCurrentElderSnapshot(ts?: number): void {
    const id: string = Store.activeElderId();
    if (id.length === 0) {
      return;
    }
    const map: Record<string, ElderSnapshot> = Store.loadSnapshots();
    const prevTs: number = map[id]?.updatedTs ?? 0;
    const nextTs: number = ts !== undefined ? Math.max(ts, prevTs) : Math.max(Date.now(), prevTs);
    map[id] = {
      elderId: id,
      meds: (AppStorage.get('meds') as Medication[]) ?? [],
      records: (AppStorage.get('records') as HealthRecord[]) ?? [],
      logs: (AppStorage.get('logs') as DayLog[]) ?? [],
      alerts: (AppStorage.get('alerts') as Alert[]) ?? [],
      sensors: (AppStorage.get('sensors') as SensorState[]) ?? [],
      activities: (AppStorage.get('activities') as ActivityEvent[]) ?? [],
      contacts: (AppStorage.get('contacts') as Contact[]) ?? [],
      chats: (AppStorage.get('chats') as ChatMsg[]) ?? [],
      updatedAt: Store.nowFull(),
      updatedTs: nextTs
    };
    Store.writeSnapshots(map);
  }

  // 按新绑定老人的称呼与姓氏生成完整独立的模拟演示档案(联系人/处理人/药品/30天趋势/血压/告警/活动全按新老人定制)
  private static generateElderDemoSnapshot(elderId: string, elderName: string): ElderSnapshot {
    const sur: string = elderName.length > 0 ? elderName.slice(0, 1) : '李';
    let hash: number = 17;
    for (let i = 0; i < elderName.length; i++) {
      hash = (hash * 31 + elderName.charCodeAt(i)) % 997;
    }
    const variant: number = hash % 2;

    // 联系人全部跟新老人姓
    const contacts: Contact[] = [
      { name: `${sur}小雅`, relation: '女儿', phone: `138****${(5500 + (hash % 400)).toString()}`, primary: true },
      { name: `${sur}志强`, relation: '儿子', phone: `139****${(8100 + (hash % 800)).toString()}`, primary: false }
    ];

    // 独立用药方案(与首位张奶奶的氨氯地平/缬沙坦/阿托伐他汀明显区分)
    const meds: Medication[] = variant === 0 ? [
      { id: 1, name: '硝苯地平缓释片', dose: '30mg', times: ['早 7:30'], taken: [true] },
      { id: 2, name: '盐酸二甲双胍片', dose: '0.5g', times: ['午 12:00'], taken: [true] },
      { id: 3, name: '瑞舒伐他汀钙片', dose: '10mg', times: ['晚 19:00'], taken: [false] },
      { id: 4, name: '阿司匹林肠溶片', dose: '100mg', times: ['早 7:30'], taken: [true] }
    ] : [
      { id: 1, name: '厄贝沙坦片', dose: '150mg', times: ['早 8:00'], taken: [true] },
      { id: 2, name: '酒石酸美托洛尔片', dose: '25mg', times: ['午 12:30'], taken: [true] },
      { id: 3, name: '瑞舒伐他汀钙片', dose: '10mg', times: ['晚 19:00'], taken: [false] },
      { id: 4, name: '格列美脲片', dose: '2mg', times: ['早 7:45'], taken: [true] }
    ];

    // 30天血压/心率/体温趋势(按老人姓名哈希生成独立曲线)
    const logs: DayLog[] = [];
    let seed: number = (hash % 83) + 11;
    for (let d = 1; d <= 30; d++) {
      seed = (seed * 67 + 29) % 97;
      let sys: number = 124 + (seed % 11);       // 124~134 整体平稳
      let dia: number = 76 + (seed % 7);         // 76~82
      if (d === 28) { sys = 144 + (seed % 3); dia = 90; }   // 近一周偶发1次偏高
      if (d === 18) { sys = 141 + (seed % 4); dia = 89; }
      const hr: number = 66 + (seed % 11);       // 66~76
      const temp: number = 36.3 + (seed % 5) * 0.1;
      logs.push({ day: d, sys: sys, dia: dia, hr: hr, temp: Math.round(temp * 10) / 10 });
    }

    const latestSys: number = 132 + (hash % 5);  // 132~136 正常范围
    const latestDia: number = 80 + (hash % 4);   // 80~83
    const latestHr: number = 69 + (hash % 6);    // 69~74
    const records: HealthRecord[] = [
      { id: 1, label: '今天 9:15', sys: latestSys, dia: latestDia, hr: latestHr, abnormal: false },
      { id: 2, label: '昨天 8:40', sys: latestSys - 3, dia: latestDia - 2, hr: latestHr - 2, abnormal: false },
      { id: 3, label: '前天 19:20', sys: 144, dia: 90, hr: latestHr + 4, abnormal: true }
    ];

    // 告警记录(内容提到新老人姓名,处理人全部跟新老人姓)
    const alerts: Alert[] = [
      {
        id: 1, type: 'health', level: '关注', time: '前天 19:22',
        content: `${elderName}晚间血压 144/90 偏高，建议低盐饮食并复测`,
        status: 'pending', handler: '', method: ''
      },
      {
        id: 2, type: 'medMiss', level: '关注', time: '11-28 19:30',
        content: `${elderName}的瑞舒伐他汀钙片未按时服用`,
        status: 'done', handler: `${sur}小雅`, method: '电话提醒补服'
      },
      {
        id: 3, type: 'sos', level: '紧急', time: '11-15 10:05',
        content: `${elderName}主动发起紧急呼救`,
        status: 'done', handler: `${sur}志强`, method: '视频确认平安'
      }
    ];

    const activities: ActivityEvent[] = [
      { at: '今天 9:15', what: `测量血压 · ${latestSys}/${latestDia}` },
      { at: '今天 7:35', what: `服药打卡 · ${meds[0].name}` },
      { at: '昨天 20:10', what: '查看健康趋势' }
    ];

    return {
      elderId: elderId,
      meds: meds,
      records: records,
      logs: logs,
      alerts: alerts,
      sensors: Store.seedSensors(),
      activities: activities,
      contacts: contacts,
      chats: new Array<ChatMsg>(),
      updatedAt: Store.nowFull()
    };
  }

  // 拉取后台已建档的所有老人(供设置页「添加老人 → 后台关联」展示一键绑定候选)
  static async fetchServerElders(): Promise<ServerElderItem[]> {
    return await DrugServer.fetchServerElders();
  }

  // 绑定一位新老人并立即切换查看其独立实时档案(fillDemo=true 时自动按新老人姓氏填入模拟演示数据);
  // 绑定时每位老人都绑上居家传感
  static async bindElder(name: string, age: number, phone: string, liveAlone: boolean,
    fillDemo: boolean = true): Promise<ElderProfile> {
    const cleanName: string = name.trim();
    const cleanPhone: string = phone.trim();
    const cleanAge: number = age > 0 && age < 130 ? age : 75;
    const id: string = cleanPhone.length > 0 ? cleanPhone : ('elder_' + cleanName);
    Store.saveCurrentElderSnapshot();

    const list: ElderProfile[] = Store.boundElders().slice();
    const existIdx: number = list.findIndex((e: ElderProfile): boolean =>
      e.id === id || (cleanPhone.length > 0 && e.phone === cleanPhone) || e.name === cleanName);

    let target: ElderProfile;
    if (existIdx >= 0) {
      const old: ElderProfile = list[existIdx];
      target = {
        id: old.id,
        name: cleanName,
        age: cleanAge,
        phone: cleanPhone.length > 0 ? cleanPhone : old.phone,
        liveAlone: liveAlone,
        hasSensor: true
      };
      list[existIdx] = target;
    } else {
      target = {
        id: id,
        name: cleanName,
        age: cleanAge,
        phone: cleanPhone,
        liveAlone: liveAlone,
        hasSensor: true
      };
      list.push(target);
      const map: Record<string, ElderSnapshot> = Store.loadSnapshots();
      if (fillDemo) {
        map[target.id] = Store.generateElderDemoSnapshot(target.id, cleanName);
      } else {
        map[target.id] = {
          elderId: target.id,
          meds: new Array<Medication>(),
          records: new Array<HealthRecord>(),
          logs: new Array<DayLog>(),
          alerts: new Array<Alert>(),
          sensors: Store.seedSensors(),
          activities: new Array<ActivityEvent>(),
          contacts: Store.buildContactsForNewElder(cleanName),
          chats: new Array<ChatMsg>(),
          updatedAt: Store.nowFull()
        };
      }
      Store.writeSnapshots(map);
    }
    // 默认每位老人都绑定居家传感:之前没绑的老人这次一并补上
    for (let i: number = 0; i < list.length; i++) {
      const one: ElderProfile = list[i];
      if (!one.hasSensor) {
        list[i] = {
          id: one.id,
          name: one.name,
          age: one.age,
          phone: one.phone,
          liveAlone: one.liveAlone,
          hasSensor: true
        };
      }
    }
    AppStorage.setOrCreate('boundElders', list);
    await Store.switchElder(target.id);
    // 把新绑定老人的档案同步到后台,方便看板与其他设备同步查看
    Store.syncToServer();
    return target;
  }

  private static buildContactsForNewElder(elderName: string): Contact[] {
    const sur: string = elderName.length > 0 ? elderName.slice(0, 1) : '李';
    const out: Contact[] = [
      { name: `${sur}小雅`, relation: '女儿', phone: '138****5520', primary: true },
      { name: `${sur}志强`, relation: '儿子', phone: '139****8816', primary: false }
    ];
    return out;
  }

  // 一键切换查看另一位老人:秒切全部本地快照 + 若后台有更丰富真实数据再自动合并
  static async switchElder(elderId: string): Promise<void> {
    const list: ElderProfile[] = Store.boundElders();
    const target: ElderProfile | undefined = list.find((e: ElderProfile): boolean => e.id === elderId);
    if (target === undefined) {
      return;
    }
    const prevId: string = Store.activeElderId();
    if (prevId !== elderId) {
      Store.saveCurrentElderSnapshot();
      AppStorage.setOrCreate('activeElderId', target.id);
      AppStorage.setOrCreate('elderName', target.name);
      AppStorage.setOrCreate('elderNamePersist', target.name);
      AppStorage.setOrCreate('elderAge', target.age);
      AppStorage.setOrCreate('elderAgePersist', target.age);
      AppStorage.setOrCreate('elderLiveAlone', target.liveAlone);

      const map: Record<string, ElderSnapshot> = Store.loadSnapshots();
      const snap: ElderSnapshot | undefined = map[target.id];
      if (snap !== undefined) {
        AppStorage.setOrCreate('meds', snap.meds ?? new Array<Medication>());
        AppStorage.setOrCreate('records', snap.records ?? new Array<HealthRecord>());
        AppStorage.setOrCreate('logs', snap.logs ?? new Array<DayLog>());
        AppStorage.setOrCreate('alerts', Persist.keepLiveAlerts(snap.alerts ?? new Array<Alert>()));
        const snapSensors: SensorState[] = Persist.keepLiveSensors(snap.sensors ?? new Array<SensorState>());
        AppStorage.setOrCreate('sensors', snapSensors.length > 0 ? snapSensors : Store.seedSensors());
        AppStorage.setOrCreate('activities', snap.activities ?? new Array<ActivityEvent>());
        AppStorage.setOrCreate('contacts', snap.contacts ?? Store.buildContactsForNewElder(target.name));
        AppStorage.setOrCreate('chats', (snap.chats ?? new Array<ChatMsg>())
          .filter((m: ChatMsg): boolean => !Persist.chatMentionsRetiredSensor(m)));
      } else {
        const fresh: ElderSnapshot = Store.generateElderDemoSnapshot(target.id, target.name);
        AppStorage.setOrCreate('meds', fresh.meds);
        AppStorage.setOrCreate('records', fresh.records);
        AppStorage.setOrCreate('logs', fresh.logs);
        AppStorage.setOrCreate('alerts', fresh.alerts);
        AppStorage.setOrCreate('sensors', fresh.sensors);
        AppStorage.setOrCreate('activities', fresh.activities);
        AppStorage.setOrCreate('contacts', fresh.contacts);
        AppStorage.setOrCreate('chats', new Array<ChatMsg>());
      }
      Store.pruneHandledAlerts();   // 这位老人的快照里可能还存着 5 条以上的旧记录
      FormSync.pushAll();
    }
    await Store.pullActiveElderState();
    Store.pullSharedReports();
  }

  // 从后台拉取当前查看老人的最新实时数据(仅当后台确有非空数据时覆盖,避免空白远端抹掉本地模拟演示数据)
  static async pullActiveElderState(): Promise<boolean> {
    const cur: ElderProfile | null = Store.activeElder();
    if (cur === null) {
      return false;
    }
    const reqId: string = cur.id;
    const remote: RemoteElderState | null = await DrugServer.fetchElderState(cur.id, cur.name, cur.phone);
    if (remote === null || Store.activeElderId() !== reqId) {
      return false;
    }
    // 守护设置按自己的改动时间比对(见 adoptRemoteSettings),不受下面整份快照新旧的限制:
    // 另一台手机刚改了设置、还没来得及上传别的数据时,后台那份快照可能并不比本机新。
    // 这里只应用不回传:后台存的就是另一台手机那份,设置已经是对的
    Store.adoptRemoteSettings(remote.settings);
    // 版本时间戳防回滚:仅当后台快照严格比本机新时才合并,避免刚处理完告警/消警/打卡就被4秒轮询冲回旧状态
    const snapMap: Record<string, ElderSnapshot> = Store.loadSnapshots();
    const ackTs: number = (AppStorage.get('lastSensorAckTs') as number) ?? 0;
    const localTs: number = Math.max(snapMap[reqId]?.updatedTs ?? 0, ackTs);
    const remoteTs: number = remote.updatedTs ?? 0;
    if (localTs > 0 && remoteTs <= localTs) {
      return false;
    }
    return Store.mergeRemoteFields(cur, remote, remoteTs > 0 ? remoteTs : Date.now());
  }

  // 登录后、第一次上传之前:后台已经有这位老人的数据,而且是另一台设备(老人手机)传上来的时候,先拿它当本机底稿。
  // 不然家人手机刚登录时显示的还是演示数据,而且一上传就会把老人手机传上去的真实数据盖掉
  static async adoptServerBaseline(): Promise<void> {
    const cur: ElderProfile | null = Store.activeElder();
    if (cur === null) {
      return;
    }
    const remote: RemoteElderState | null = await DrugServer.fetchElderState(cur.id, cur.name, cur.phone);
    if (remote === null) {
      return;
    }
    // 后台这份就是本机自己传的:只有一台手机,不动本机数据。
    // (deviceId 为空是旧版本 App 传的快照,当成另一台手机处理——合并进来的要么是本机以前的数据,要么是还没升级的那台)
    if (remote.deviceId !== undefined && remote.deviceId === SyncService.getDeviceId()) {
      return;
    }
    // 填了老人手机号时,后台那份必须是同一位老人(按手机号对上)才采用
    if (cur.phone.length > 0 && (remote.elderPhone ?? '') !== cur.phone) {
      return;
    }
    // 通讯录也一起拿过来当底稿(不分角色):新加的这台手机上是空的默认联系人,
    // 另一台手机上填好的号码要先带过来,之后通讯录才归家人端管
    Store.mergeRemoteFields(cur, remote, remote.updatedTs ?? 0, true);
  }

  // 后台快照里的紧急联系人能不能跟过去。两台真机时通讯录归家人端管(号码在家人端填):
  // 只有本机自己传的、或家人端传的才算数;老人端上传时带的可能是旧名单,不能让它把新填的覆盖掉
  private static contactsFollowable(remote: RemoteElderState): boolean {
    if (remote.deviceId !== undefined && remote.deviceId === SyncService.getDeviceId()) {
      return true;
    }
    return remote.role === 'family';
  }

  // 两台手机上的"同一条告警":传感器告警是各自在本地生成的,编号可能不同,按 类型+时间+内容 认
  private static sameAlert(a: Alert, b: Alert): boolean {
    return a.type === b.type && a.time === b.time && a.content === b.content;
  }

  // 把后台快照合并进本机(只在后台确有非空数据时覆盖,避免空白远端抹掉本地演示数据),返回是否有变化。
  // 守两条规则,两台真机之间才不会互相覆盖:
  //   通讯录归家人端管(见 contactsFollowable);
  //   告警"已处理"只能前进——后台那份把本机已处理的告警写回了"待处理"时,保留已处理的结论
  // seedContacts = 登录取底稿时通讯录不分角色一起拿过来(见 adoptServerBaseline)
  private static mergeRemoteFields(cur: ElderProfile, remote: RemoteElderState, ts: number,
    seedContacts: boolean = false): boolean {
    let updated: boolean = false;
    if (Store.adoptRemoteSettings(remote.settings)) {
      updated = true;
    }
    if (remote.meds !== undefined && remote.meds.length > 0) {
      // 老人手机还没打开 App、没来得及把昨天的打卡清零时,家人端先按日期自己认一遍
      const meds: Medication[] = remote.meds.map((m: Medication): Medication => Store.freshMed(m));
      if (JSON.stringify(meds) !== JSON.stringify(AppStorage.get('meds') ?? [])) {
        AppStorage.setOrCreate('meds', meds);
        updated = true;
      }
    }
    if (remote.records !== undefined && remote.records.length > 0 &&
      JSON.stringify(remote.records) !== JSON.stringify(AppStorage.get('records') ?? [])) {
      AppStorage.setOrCreate('records', remote.records);
      updated = true;
    }
    if (remote.logs !== undefined && remote.logs.length > 0 &&
      JSON.stringify(remote.logs) !== JSON.stringify(AppStorage.get('logs') ?? [])) {
      AppStorage.setOrCreate('logs', remote.logs);
      updated = true;
    }
    // 告警:采用后台那份之前,把本机已处理的结论记下来,采用后补回去
    const localAlerts: Alert[] = (AppStorage.get('alerts') as Alert[]) ?? [];
    let keptDone: number = 0;
    let pruned: boolean = false;
    if (remote.alerts !== undefined && remote.alerts.length > 0) {
      // 后台那份可能还是旧版 App 传的:已下线的传感器记录不采用
      let merged: Alert[] = Persist.keepLiveAlerts(remote.alerts).map((ra: Alert): Alert => {
        if (ra.status === 'done') {
          return ra;
        }
        for (const la of localAlerts) {
          if (la.status === 'done' && Store.sameAlert(la, ra)) {
            keptDone++;
            return la;
          }
        }
        return ra;
      });
      // 另一台手机传上来的旧记录可能已经超过 5 条:采用之前同样只留最新 5 条
      const prunedList: Alert[] = Store.pruneDoneAlerts(merged);
      pruned = prunedList.length !== merged.length;
      merged = prunedList;
      if (JSON.stringify(merged) !== JSON.stringify(localAlerts)) {
        AppStorage.setOrCreate('alerts', merged);
        updated = true;
      }
    }
    if (remote.activities !== undefined && remote.activities.length > 0 &&
      JSON.stringify(remote.activities) !== JSON.stringify(AppStorage.get('activities') ?? [])) {
      AppStorage.setOrCreate('activities', remote.activities);
      updated = true;
    }
    let pushContacts: boolean = false;
    if (remote.contacts !== undefined && remote.contacts.length > 0 &&
        JSON.stringify(remote.contacts) !== JSON.stringify(AppStorage.get('contacts') ?? [])) {
      if (seedContacts || Store.contactsFollowable(remote)) {
        AppStorage.setOrCreate('contacts', remote.contacts);
        updated = true;
      } else if (SyncService.currentRole() === 'family') {
        // 老人手机把它那份(可能是没收到家人端改动时的)旧名单传了上去:家人端这份才算数,
        // 合完把自己这份传回去,老人端下次对齐就能拿到
        pushContacts = true;
      }
    }
    const remoteSensors: SensorState[] = remote.sensors !== undefined ? Persist.keepLiveSensors(remote.sensors) : [];
    if (!cur.hasSensor && remoteSensors.length > 0 &&
      JSON.stringify(remoteSensors) !== JSON.stringify(AppStorage.get('sensors') ?? [])) {
      AppStorage.setOrCreate('sensors', remoteSensors);
      updated = true;
    }
    // 另一台手机传上来的设置比本机的旧(它还没收到本机的改动):合完把自己这份传回去,它下次对齐就能拿到
    const pushSettings: boolean = remote.settings !== undefined &&
      remote.settings.ts < ((AppStorage.get('guardTs') as number) ?? 0);
    if (updated) {
      Store.saveCurrentElderSnapshot(ts);
      FormSync.pushAll();
    }
    if (keptDone > 0 || pruned || pushContacts || pushSettings) {
      // 后台那份把已处理的告警写回了"待处理",带着早该删掉的旧记录,通讯录是老人端的旧名单,或设置是旧的:
      // 把本机纠正后的状态传回去
      Store.syncToServer();
    }
    return updated;
  }

  // 解绑指定老人(至少保留 1 位)
  static async unbindElder(elderId: string): Promise<boolean> {
    const list: ElderProfile[] = Store.boundElders();
    if (list.length <= 1) {
      return false;
    }
    const rest: ElderProfile[] = list.filter((e: ElderProfile): boolean => e.id !== elderId);
    if (rest.length === list.length) {
      return false;
    }
    if (!rest.some((e: ElderProfile): boolean => e.hasSensor)) {
      rest[0] = {
        id: rest[0].id, name: rest[0].name, age: rest[0].age,
        phone: rest[0].phone, liveAlone: rest[0].liveAlone, hasSensor: true
      };
    }
    AppStorage.setOrCreate('boundElders', rest);
    if (Store.activeElderId() === elderId) {
      await Store.switchElder(rest[0].id);
    }
    return true;
  }

  // 这种药如果打卡不是今天的,返回一份把 taken 清掉的副本(药盒照片、备注都留着);否则原样返回
  static freshMed(m: Medication): Medication {
    if (m.takenDay === Store.todayKey() || !m.taken.some((v: boolean): boolean => v)) {
      return m;
    }
    const cleared: Medication = {
      id: m.id, name: m.name, dose: m.dose, times: m.times,
      taken: m.taken.map((): boolean => false), takenDay: ''
    };
    if (m.photoUri !== undefined) { cleared.photoUri = m.photoUri; }
    if (m.note !== undefined) { cleared.note = m.note; }
    return cleared;
  }

  // 这种药第一个时间点换成"当天的第几分钟"(早 8:00 → 480);时间写得不认识的返回 -1
  static medMinutes(m: Medication): number {
    return m.times.length > 0 ? Store.timeMinutes(m.times[0]) : -1;
  }

  // 今天的药按第一个服药时间从早到晚排(时间不认识的排在最后)
  static medsByTime(meds: Medication[]): Medication[] {
    const out: Medication[] = meds.slice();
    out.sort((a: Medication, b: Medication): number => {
      const ta: number = Store.medMinutes(a);
      const tb: number = Store.medMinutes(b);
      if (ta < 0 && tb >= 0) { return 1; }
      if (tb < 0 && ta >= 0) { return -1; }
      return ta - tb;
    });
    return out;
  }

  // 这种药"最先该吃的那一顿"到点了没有(今天还没吃的顿里时间排第一的那顿,时间没写对的当作到了)。
  // 今天的药都吃完了返回 false
  static isDueNow(m: Medication): boolean {
    for (const d of Store.pendingDoses([m])) {
      return Store.timeDueNow(d.time);
    }
    return false;
  }

  // 下一顿该吃的药:今天还没吃、按服药时间从早到晚排的第一顿对应的那种药(没有待服药则 null)。
  // 还没到点也会返回它,首页据此写"下一次用药";到没到点用 isDueNow 判断。
  // 是哪一顿、同一时间还有哪些药,用 dueDose / dueDosesOf
  static dueMedication(): Medication | null {
    const due: Dose | null = Store.dueDose();
    if (due === null) {
      return null;
    }
    return Store.medOf(due, (AppStorage.get('meds') as Medication[]) ?? []);
  }

  // 剂量单位换成口语("80mg"→"80毫克"),语音合成读起来更自然
  private static speakDose(dose: string): string {
    return dose.replace(/(\d\.?\d*)\s*mg$/i, '$1毫克')
      .replace(/(\d\.?\d*)\s*g$/i, '$1克')
      .replace(/(\d\.?\d*)\s*ml$/i, '$1毫升');
  }

  // "现在这一顿"该吃的药名(同一时间的几种药一起列);没有待服的顿是空数组
  private static dueSlotNames(meds: Medication[]): string[] {
    const names: string[] = [];
    for (const d of Store.dueDosesOf(meds)) {
      const m: Medication | null = Store.medOf(d, meds);
      if (m !== null) {
        names.push(m.name);
      }
    }
    return names;
  }

  // 这一顿的药最要紧的忌口,念成一句("注意，服药期间酒、西柚不要碰。")—— 2026-12-20 用户要求"语音播报加上忌口啥的"。
  // 只念"严禁 / 重要"那两档(药库里的 3 级、2 级),每样只念头一个词,最多三样;
  // 药库里没收录、或者没有这两档的忌口返回 ''(一句提醒别念太长)
  private static speakAvoid(names: string[]): string {
    const out: string[] = [];
    for (const n of names) {
      const info: DrugInfo | null = DrugDB.find(n);
      if (info === null) {
        continue;
      }
      for (const level of [3, 2]) {
        for (const r of DrugDB.avoidRows(info, level)) {
          const one: string = r.food.split('、')[0].split('(')[0].split('（')[0].trim();
          if (one.length > 0 && !out.includes(one)) {
            out.push(one);
          }
        }
      }
    }
    return out.length > 0 ? `注意，服药期间${out.slice(0, 3).join('、')}不要碰。` : '';
  }

  // 服药语音提醒要说的话:按"现在该吃哪顿药"生成,用药页「提醒」/家人远程提醒弹窗/智能体共用同一口径。
  // 一句里带:称呼 + 时间 + 药名和剂量 + 最要紧的忌口 + 打卡提示
  static medReminderLine(fallback: string): string {
    const name: string = Store.elderName();
    const due: Dose | null = Store.dueDose();
    const meds: Medication[] = (AppStorage.get('meds') as Medication[]) ?? [];
    if (due !== null) {
      const one: Medication | null = Store.medOf(due, meds);
      const names: string[] = Store.dueSlotNames(meds);
      // 只有一种药:药名 + 了 + 剂量 + 贴士(语序和以前一模一样);几种药一起吃:只念药名,免得一句话太长
      let what: string = '';
      if (one !== null && names.length === 1) {
        const dose: string = (one.dose !== '-' && one.dose.length > 0) ? `，每次 ${Store.speakDose(one.dose)}` : '';
        const note: string = (one.note !== undefined && one.note.length > 0) ? `，${one.note.split(' · ').join('，')}` : '';
        what = `${one.name}了${dose}${note}`;
      } else {
        what = `${names.join('、')}了`;
      }
      return `${name}，${due.time} 该吃${what}。${Store.speakAvoid(names)}请按时服药，吃完记得在手机上点“已吃药”。`;
    }
    if (meds.length > 0) {
      return `${name}，今天的药都吃完了，真棒。`;
    }
    return fallback.length > 0 ? fallback : `${name}，请按时服药。`;
  }

  // 同一句提醒 3 秒内只念一遍:跨设备来的提醒会从"消息通道"和"老人端主页面横幅"两个入口各调一次
  private static lastSpokenText: string = '';
  private static lastSpokenAt: number = 0;

  // 系统语音和电脑语音都没出声时改放的内置录音(rawfile):药都吃完了夸一句,否则念"该吃药了"
  private static fallbackClip(allTaken: boolean): string {
    return allTaken ? 'voice_all_taken.wav' : 'voice_remind.wav';
  }

  // 语音播报服药提醒(扬声器朗读现在该吃的药),返回给界面提示用的文字;
  // 三条语音路(系统语音 / 电脑语音 / 内置录音)都没出声时经 onNoVoice 告知,由调用方改成文字提示,不让人以为"已经播过了"。
  // 只在老人端出声;「我的」里的"语音提醒"关掉时只返回文字、不出声
  static speakMedReminder(fallback: string, onNoVoice?: () => void): string {
    const due: Dose | null = Store.dueDose();
    const line: string = Store.medReminderLine(fallback);
    const canSpeak: boolean = UserPrefs.voiceOn() && SyncService.currentRole() === 'elder';
    if (canSpeak) {
      const now: number = Date.now();
      if (line !== Store.lastSpokenText || now - Store.lastSpokenAt > 3000) {
        Store.lastSpokenText = line;
        Store.lastSpokenAt = now;
        const hasPlan: boolean = (((AppStorage.get('meds') as Medication[]) ?? []).length > 0);
        SpeechPlayer.speakLines([line], () => {}, () => {}, onNoVoice, Store.fallbackClip(due === null && hasPlan));
      }
    }
    if (due === null) {
      return (((AppStorage.get('meds') as Medication[]) ?? []).length > 0) ? '今日药品已全部服完' : '暂未添加用药计划';
    }
    // 同一顿几种药:只写第一种加"等 N 种",和首页主卡的说法一致
    const names: string[] = Store.dueSlotNames((AppStorage.get('meds') as Medication[]) ?? []);
    const who: string = names.length > 1 ? `${names[0]} 等 ${names.length} 种` : (names.length > 0 ? names[0] : '');
    return canSpeak ? `正在语音提醒 · ${who}(${due.time})`
      : `语音提醒已关闭（在“我的”里可以打开）· ${who}(${due.time})`;
  }

  // 家人点了"提醒吃药"之后给家人的回执:对方在不在线、语音开着没,决定这句话怎么说,不把"没送到""没出声"说成"已送达""正在播报"
  static remindHint(): string {
    // 家人端看的是当前这位老人:在线的得是这位老人自己的手机(绑了几位老人时,另一位老人的手机在线不算,见 Presence.onlineFor)
    const online: boolean = SyncService.currentRole() === 'family'
      ? Presence.onlineFor(Store.elderName())
      : Presence.peerOnline();
    if (online) {
      return Presence.peerVoice() ? '已送到老人手机，正在语音播报'
        : '已送到老人手机（老人那边的语音提醒是关着的，只会弹文字提醒）';
    }
    return '老人手机现在不在线，这次提醒可能收不到，建议直接打电话';
  }

  // 最后一种药打卡完成时自动播报"今天的药都吃完了,真棒"(见 markTaken)。
  // 只在老人端出声:家人端替老人打卡时,这句夸奖不在家人手机上念
  static speakAllTaken(): void {
    if (SyncService.currentRole() !== 'elder' || !UserPrefs.voiceOn()) {
      return;
    }
    SpeechPlayer.speakLines([Store.medReminderLine('')], () => {}, () => {}, undefined, Store.fallbackClip(true));
  }

  // 发布 OpenHarmony 原生系统服药提醒通知(状态栏/锁屏下拉可见)
  static publishMedNotification(): string {
    const due: Dose | null = Store.dueDose();
    const name: string = Store.elderName();
    const title: string = '【颐养四季】服药提醒';
    const meds: Medication[] = (AppStorage.get('meds') as Medication[]) ?? [];
    const names: string[] = Store.dueSlotNames(meds);
    // 只有一种药时带上剂量(和以前一样);同一顿几种药就只写药名
    const one: Medication | null = due !== null ? Store.medOf(due, meds) : null;
    const what: string = (one !== null && names.length === 1) ? `${one.name}（${one.dose}）` : names.join('、');
    const text: string = due !== null
      ? `${name}，该吃 ${due.time} 的 ${what} 了，请按时服药并打卡。`
      : `${name}今日的药品已全部按时服用，继续保持好习惯！`;
    // 经统一提醒中心写入系统通知中心(下拉可见);App 在后台时同时弹系统横幅
    Notice.systemNotify(title, text, 'reminder', '颐养四季 · 用药助手');
    return due !== null ? `已发送服药通知 · ${names.join('、')}(${due.time})` : '今日药品已全部服完';
  }

  // 「吃药提醒」动作:系统服药通知 + 语音播报现在该吃的药(首页圆钮 / 用药页「提醒」/ 桌面卡片共用)
  static remindMedNow(onNoVoice?: () => void): string {
    Store.publishMedNotification();
    return Store.speakMedReminder('', onNoVoice);
  }

  // 桌面卡片「吃药提醒」:执行一次待办的提醒。App 已在运行时由 Ability 的 onNewWant 直接触发;
  // 冷启动时等首页加载完、用药数据就绪后再触发。没连上语音服务则记下来,由老人端页面补一条文字提示
  static runPendingMedReminder(): void {
    if ((AppStorage.get('pendingMedRemind') as boolean) !== true) {
      return;
    }
    AppStorage.setOrCreate('pendingMedRemind', false);
    Store.remindMedNow((): void => {
      AppStorage.setOrCreate('medRemindNoVoice', true);
    });
  }

  // 桌面卡片「已吃药」:把现在该吃的那种药真实打卡(和用药页点「已吃药」同一份数据,家人端同步一致)。
  // App 已在运行时由 Ability 的 onNewWant 直接触发;冷启动时等首页加载完、用药数据就绪后再触发。
  // 结果写成一条待显示的提示(cardTip),由老人端页面弹出:冷启动时页面还没接住提示
  static runPendingCardTake(): void {
    if ((AppStorage.get('pendingCardTake') as boolean) !== true) {
      return;
    }
    AppStorage.setOrCreate('pendingCardTake', false);
    if (SyncService.currentRole() !== 'elder') {
      return;
    }
    const due: Medication | null = Store.dueMedication();
    if (due === null) {
      const hasMeds: boolean = (((AppStorage.get('meds') as Medication[]) ?? []).length > 0);
      AppStorage.setOrCreate('cardTip', hasMeds ? '今天的药都吃完了' : '还没有用药计划');
      return;
    }
    // 和页面上的"已吃药"一样:给现在这一顿(同一时间的几种药)一起打卡
    Store.takeDueNow();
    // 最后一顿打卡时 markDoses 已经语音播报"真棒",这里的提示同样带上这句
    const finished: boolean = Store.dueMedication() === null;
    AppStorage.setOrCreate('cardTip', finished ? `${due.name} 已打卡 · 今天的药都吃完了，真棒` : `${due.name} 已打卡`);
  }

  // 桌面「亲情呼叫」卡:打开 App 后直接拨打首位紧急联系人的电话
  static runPendingCardCall(): void {
    if ((AppStorage.get('pendingCardCall') as boolean) !== true) {
      return;
    }
    AppStorage.setOrCreate('pendingCardCall', false);
    Store.dialPrimaryContact(Notice.hostUi());
  }

  // 桌面「紧急呼救」卡:打开 App 后直接发起紧急呼救(记一条紧急告警 + 通知家人 + 拨给首位紧急联系人),不加二次确认。
  // 2026-12-18 底栏中间的红钮按用户要求去掉了,以前这张卡是"打开 App 停在首页、再按红钮",现在点卡片就是按红钮
  static runPendingSos(): void {
    if ((AppStorage.get('pendingSos') as boolean) !== true) {
      return;
    }
    AppStorage.setOrCreate('pendingSos', false);
    Store.raiseAlert('sos', '紧急', `${Store.elderName()}主动发起紧急呼救`);
    Store.dialPrimaryContact(Notice.hostUi());
  }

  // 后台暂未连上时待补传的周报队列:分享动作不因后台抖动而"卡住等超时",之后由家人端 4 秒轮询自动补传
  private static pendingReports: SharedReport[] = [];
  private static flushingReports: boolean = false;

  static pendingReportCount(): number {
    return Store.pendingReports.length;
  }

  // 逐条补传未送达后台的周报;仍连不上则停下,等下一次轮询再试
  static async flushPendingReports(): Promise<void> {
    if (Store.flushingReports) {
      return;
    }
    Store.flushingReports = true;
    try {
      while (Store.pendingReports.length > 0) {
        const rep: SharedReport = Store.pendingReports[0];
        if (!(await DrugServer.shareReport(rep))) {
          break;
        }
        Store.pendingReports.shift();
      }
    } finally {
      Store.flushingReports = false;
    }
  }

  // 生成周报并真实分享给其他家人:本地消息中心留档 + MQTT 跨设备推送 + 后台存档(另一家人账号/切身份均可接收并弹窗)
  static async shareWeeklyReport(targetFamily: string, summary: string, detail: string): Promise<boolean> {
    const phone: string = Store.loginPhone();
    // 分享人 = 当前登录确认过的家人身份(如"女儿 王林");未确认时退回手机尾号
    const label: string = Store.familyLabel();
    const fromName: string = label.length > 0 ? label
      : (phone.length >= 4 ? `家人(${phone.slice(-4)})` : Store.daughterName());
    const id: string = `rep_${Date.now()}_${Math.floor(Math.random() * 1000)}`;
    const now: string = Store.nowFull();
    const bodyText: string = `【${fromName} 分享给 ${targetFamily}】${Store.elderName()}健康周报\n${summary}\n${detail}`;

    // 本人发出留档(已读);跨设备广播消息保持未读供收件人弹窗
    const localMsg: CmdMessage = {
      id: id,
      kind: 'report',
      fromRole: 'family',
      toRole: 'family',
      fromName: fromName,
      text: bodyText,
      time: now,
      read: true,
      status: 'sent',
      elderId: Store.activeElderId()
    };
    const remoteMsg: CmdMessage = {
      id: id,
      kind: 'report',
      fromRole: 'family',
      toRole: 'family',
      fromName: fromName,
      text: bodyText,
      time: now,
      read: false,
      status: 'sent',
      elderId: Store.activeElderId()
    };
    SyncService.saveLocal(localMsg);
    SyncService.publish('message', JSON.stringify(remoteMsg));

    const rep: SharedReport = {
      id: id,
      fromPhone: phone,
      fromName: fromName,
      toFamily: targetFamily,
      elderName: Store.elderName(),
      summary: summary,
      detail: detail,
      time: now
    };
    const ok: boolean = await DrugServer.shareReport(rep);
    if (!ok) {
      Store.pendingReports.push(rep);   // 后台暂未连上:先进补传队列,连上后自动送达
    }
    return ok;
  }

  // 同机切换家人身份时,立即重判本地已存档周报:凡是发给新身份且新身份尚未读过的周报,直接标记"收到/未读"并弹出提醒
  static refreshLocalReportsForCurrentFamily(): void {
    if (SyncService.currentRole() !== 'family') {
      return;
    }
    const myName: string = Store.familyName().trim();
    if (myName.length === 0) {
      return;
    }
    const list: CmdMessage[] = Store.messages();
    let changed: boolean = false;
    let newestIncoming: CmdMessage | null = null;
    const out: CmdMessage[] = list.map((m: CmdMessage): CmdMessage => {
      if (m.kind !== 'report') {
        return m;
      }
      const sentByMe: boolean = m.fromName.indexOf(myName) >= 0;
      const toPrefix: number = m.text.indexOf('分享给 ');
      const toEnd: number = m.text.indexOf('】');
      const toPart: string = (toPrefix >= 0 && toEnd > toPrefix) ? m.text.substring(toPrefix + 4, toEnd) : '';
      const forMe: boolean = !sentByMe && toPart.indexOf(myName) >= 0;
        if (forMe) {
          const alreadyRead: boolean = Store.isReportReadBy(myName, m.id);
          const incoming: CmdMessage = Store.keepElder({
            id: m.id, kind: m.kind, fromRole: 'other_family', toRole: 'family',
            fromName: m.fromName, text: m.text, time: m.time, read: alreadyRead, status: m.status
          }, m);
          if (m.fromRole !== 'other_family' || m.read !== alreadyRead) {
            changed = true;
          }
          if (!alreadyRead && newestIncoming === null) {
            newestIncoming = incoming;
          }
          return incoming;
        }
        if (sentByMe && (m.fromRole === 'other_family' || !m.read)) {
          changed = true;
          return Store.keepElder({
            id: m.id, kind: m.kind, fromRole: 'family', toRole: 'family',
            fromName: m.fromName, text: m.text, time: m.time, read: true, status: m.status
          }, m);
        }
        return m;
    });
    if (changed) {
      AppStorage.set('messages', out);
    }
    if (newestIncoming !== null) {
      SyncService.notify(newestIncoming);
    }
  }

  // 按称呼找绑定的老人编号(找不到 = 当前查看的这位)
  private static elderIdOfName(name: string): string {
    for (const e of Store.boundElders()) {
      if (e.name === name) {
        return e.id;
      }
    }
    return Store.activeElderId();
  }

  // 家人端拉取后台已分享的周报(按当前守护老人 + 当前家人身份精准接收;已读过的不重复弹窗)
  static async pullSharedReports(): Promise<void> {
    if (SyncService.currentRole() !== 'family') {
      return;
    }
    const myElder: string = Store.elderName();
    const list: SharedReport[] = await DrugServer.fetchReports(myElder);
    if (list.length === 0) {
      return;
    }
    const myPhone: string = Store.loginPhone();
    const myName: string = Store.familyName().trim();
    const elderCount: number = Store.boundElders().length;
    let messages: CmdMessage[] = Store.messages().slice(0);
    let changed: boolean = false;
    let newestIncoming: CmdMessage | null = null;
    for (const r of list) {
      // 只收当前这位老人的周报,别的老人的不往消息中心里混。没写老人名字的旧周报:只绑了一位老人时就是他的,
      // 绑了多位时分不清是谁的,不收
      if (myElder.length > 0 && r.elderName !== myElder && !(r.elderName.length === 0 && elderCount === 1)) {
        continue;
      }
      const sentByMe: boolean = myName.length > 0
        ? (r.fromName.indexOf(myName) >= 0)
        : (myPhone.length > 0 && r.fromPhone === myPhone);
      const forMe: boolean = !sentByMe && (myName.length > 0
        ? (r.toFamily.indexOf(myName) >= 0)
        : (myPhone.length === 0 || r.fromPhone !== myPhone));
      if (!sentByMe && !forMe) {
        continue;
      }
      const alreadyRead: boolean = forMe ? Store.isReportReadBy(myName, r.id) : true;
      const existIdx: number = messages.findIndex((m: CmdMessage): boolean => m.id === r.id);
      if (existIdx >= 0) {
        const cur: CmdMessage = messages[existIdx];
        if (forMe) {
          if (cur.fromRole !== 'other_family' || cur.read !== alreadyRead) {
            const upgraded: CmdMessage = Store.keepElder({
              id: cur.id, kind: cur.kind, fromRole: 'other_family', toRole: 'family',
              fromName: cur.fromName, text: cur.text, time: cur.time, read: alreadyRead, status: cur.status
            }, cur);
            messages[existIdx] = upgraded;
            changed = true;
          }
          if (!alreadyRead && newestIncoming === null) {
            newestIncoming = messages[existIdx];
          }
        }
        continue;
      }
      const msg: CmdMessage = {
        id: r.id,
        kind: 'report',
        fromRole: forMe ? 'other_family' : 'family',
        toRole: 'family',
        fromName: r.fromName,
        text: `【${r.fromName} 分享给 ${r.toFamily}】${r.elderName}健康周报\n${r.summary}\n${r.detail}`,
        time: r.time,
        read: alreadyRead,
        status: 'sent',
        elderId: Store.elderIdOfName(r.elderName)
      };
      messages = [msg].concat(messages);
      changed = true;
      if (forMe && !alreadyRead && newestIncoming === null) {
        newestIncoming = msg;
      }
    }
    if (changed) {
      AppStorage.set('messages', messages);
    }
    if (newestIncoming !== null) {
      SyncService.notify(newestIncoming);
    }
  }

  static simulateInactivity(): void {
    const hours: number = (AppStorage.get('inactHours') as number) ?? 2;
    Store.raiseAlert('inactivity', '关注', `已超过${hours}小时无任何活动,请家人关注`);
  }

  static clearToBlank(): void {
    Persist.resetBlank();
    Store.syncToServer();
  }

  static loadDemoData(): void {
    Persist.loadDemo();
    Store.syncToServer();
  }

  static resetDemo(): void {
    Store.loadDemoData();
  }

  // ---------- 统计/AI引擎(规则式,与AI助手/报告共用同一口径) ----------
  // 带 list 参数的版本给页面渲染用:页面把订阅着的 this.meds / this.records 传进来,ArkUI 才会把
  // 那一格记成"依赖 meds/records",数据一变就重新渲染。直接用下面不带参数的版本读 AppStorage,页面不会刷新
  static takenCountOf(meds: Medication[]): number {
    let n: number = 0;
    for (const m of meds) {
      // 一顿一顿数,只有今天打的卡才算(过了半夜自动回到 0)
      for (let i: number = 0; i < m.times.length; i++) {
        if (Store.isDoseTakenToday(m, i)) { n++; }
      }
    }
    return n;
  }

  static takenCount(): number {
    return Store.takenCountOf((AppStorage.get('meds') as Medication[]) ?? []);
  }

  static totalCountOf(meds: Medication[]): number {
    let n: number = 0;
    for (const m of meds) { n += m.times.length; }
    return n;
  }

  static totalCount(): number {
    return Store.totalCountOf((AppStorage.get('meds') as Medication[]) ?? []);
  }

  static lastBpOf(records: HealthRecord[]): string {
    if (records.length === 0) { return '--/--'; }
    return `${records[0].sys}/${records[0].dia}`;
  }

  static lastBp(): string {
    return Store.lastBpOf((AppStorage.get('records') as HealthRecord[]) ?? []);
  }

  // 最近一次量到的心率:最新那条记录没填心率时,往前找最近一次填了的;都没有返回 0
  static lastHrOf(records: HealthRecord[]): number {
    for (const r of records) {
      if (r.hr > 0) {
        return r.hr;
      }
    }
    return 0;
  }

  static lastHr(): number {
    return Store.lastHrOf((AppStorage.get('records') as HealthRecord[]) ?? []);
  }

  static lastAbnormalOf(records: HealthRecord[]): boolean {
    return records.length > 0 ? records[0].abnormal : false;
  }

  static lastAbnormal(): boolean {
    return Store.lastAbnormalOf((AppStorage.get('records') as HealthRecord[]) ?? []);
  }

  static avgOf(days: DayLog[]): number {
    let sum: number = 0;
    for (const d of days) { sum += d.sys; }
    return days.length > 0 ? Math.round(sum / days.length) : 0;
  }

  static weeklySummary(): string {
    const logs: DayLog[] = (AppStorage.get('logs') as DayLog[]) ?? [];
    if (logs.length === 0) {
      return '暂无历史血压数据，录入今日测量记录后将自动生成趋势分析。';
    }
    const last7: DayLog[] = Store.recentLogs(7);
    const avgNow: number = Store.avgOf(last7);
    const diaNow: number = Store.avgDiaOf(last7);
    const okDays: number = last7.filter(d => !Store.abnormal(d.sys, d.dia)).length;
    if (logs.length < 14) {
      const adviceShort: string = avgNow >= 140 ? '血压偏高，建议持续监测并遵医嘱服药' : '目前血压平稳，请保持规律测量';
      return `已记录 ${last7.length} 次血压，平均 ${avgNow}/${diaNow}，达标 ${okDays}/${last7.length} 次。${adviceShort}。`;
    }
    const prev7: DayLog[] = logs.slice(logs.length - 14, logs.length - 7);
    const avgPrev: number = Store.avgOf(prev7);
    const trend: string = avgNow > avgPrev ? '上升' : (avgNow < avgPrev ? '下降' : '持平');
    let advice: string = '继续保持当前作息与用药';
    if (avgNow >= 140) { advice = '建议尽快复诊调整用药,低盐饮食'; }
    else if (avgNow > avgPrev) { advice = '血压有波动,建议加强监测,近几日少盐'; }
    return `本周血压平均 ${avgNow}/${diaNow},较上周${trend}${Math.abs(avgNow - avgPrev)}mmHg,` +
      `达标${okDays}天/7天。${advice}。`;
  }

  static avgDiaOf(days: DayLog[]): number {
    return days.length > 0 ? Math.round(days.reduce((s: number, d: DayLog) => s + d.dia, 0) / days.length) : 0;
  }

  static avgHrOf(days: DayLog[]): number {
    return days.length > 0 ? Math.round(days.reduce((s: number, d: DayLog) => s + d.hr, 0) / days.length) : 0;
  }

  static okRateOf(days: DayLog[]): number {
    const ok: number = days.filter(d => !Store.abnormal(d.sys, d.dia)).length;
    return days.length > 0 ? Math.round(ok * 100 / days.length) : 0;
  }

  static monthlySummary(): string {
    const logs: DayLog[] = (AppStorage.get('logs') as DayLog[]) ?? [];
    if (logs.length === 0) {
      return '暂无本月血压记录，录入数据后将自动生成月度总结。';
    }
    const avg: number = Store.avgOf(logs);
    const dia: number = Store.avgDiaOf(logs);
    const ok: number = logs.filter(d => !Store.abnormal(d.sys, d.dia)).length;
    let advice: string = '整体平稳,继续保持';
    if (avg >= 140) { advice = '偏高明显,建议尽快复诊调整用药'; }
    return `近${logs.length}次血压平均 ${avg}/${dia},达标${ok}/${logs.length}次。${advice}。`;
  }

  static weeklyAvgDia(): number {
    const last7: DayLog[] = Store.recentLogs(7);
    return Store.avgDiaOf(last7);
  }

  static weeklyAvgHr(): number {
    const last7: DayLog[] = Store.recentLogs(7);
    return Store.avgHrOf(last7);
  }

  static weeklyOkRate(): number {
    const last7: DayLog[] = Store.recentLogs(7);
    return Store.okRateOf(last7);
  }

  // 最近 7 天的服药打卡,按真实的打卡记录算:打卡一次加"这一顿有几种药",撤销一次减 1(按顿算,和页面上"已服 N 次"同一口径)。
  // 应服次数 = 现在每天几次药 × 有记录的天数(从第一条打卡 / 添加药品那天算起,最多算 7 天);一次都没打过时两者都是 0
  static medWeek(): MedWeek {
    const acts: ActivityEvent[] = (AppStorage.get('activities') as ActivityEvent[]) ?? [];
    const now: number = Date.now();
    const weekAgo: number = now - 7 * 24 * 60 * 60 * 1000;
    let taken: number = 0;
    let first: number = 0;
    for (const a of acts) {
      if (a.ts === undefined || a.ts < weekAgo) {
        continue;
      }
      if (a.what.indexOf('撤销打卡') === 0) {
        taken--;
      } else if (a.what.indexOf('服药打卡 · ') === 0) {
        taken += Store.dosesOf(a);
        if (first === 0 || a.ts < first) {
          first = a.ts;
        }
      } else if (a.what.indexOf('添加药品 · ') === 0) {
        if (first === 0 || a.ts < first) {
          first = a.ts;
        }
      }
    }
    taken = Math.max(0, taken);
    const perDay: number = Store.totalCount();
    const none: MedWeek = { taken: 0, expected: 0 };
    if (taken === 0 || perDay === 0) {
      return none;
    }
    const days: number = Math.min(7, Math.floor((now - first) / (24 * 60 * 60 * 1000)) + 1);
    const week: MedWeek = { taken: taken, expected: perDay * days };
    return week;
  }

  // 一条"服药打卡"记录里有几种药:新记录上带着个数;旧记录没有,按药名之间的顿号推算
  private static dosesOf(a: ActivityEvent): number {
    if (a.count !== undefined) {
      return a.count;
    }
    const tag: string = '服药打卡 · ';
    const names: string = a.what.substring(tag.length).trim();
    return names.length === 0 ? 1 : names.split('、').length;
  }

  // 最近 7 天的用药打卡率(%)。返回 -1 = 这段时间没有打卡记录(界面显示"暂无打卡记录")
  static medCompliance(): number {
    const w: MedWeek = Store.medWeek();
    if (w.taken === 0 || w.expected === 0) {
      return -1;
    }
    return Math.min(100, Math.round(w.taken * 100 / w.expected));
  }

  // 打卡率的文字版(周报里用):没有记录时写"暂无打卡记录"
  static medComplianceText(): string {
    const n: number = Store.medCompliance();
    return n < 0 ? '暂无打卡记录' : `${n}%`;
  }

  // 总览 / 报告上"用药打卡 12/14 次"那一句;没法算时写"暂无打卡记录"
  static medWeekText(): string {
    const w: MedWeek = Store.medWeek();
    if (w.taken === 0 || w.expected === 0) {
      return '暂无打卡记录';
    }
    return `打卡 ${w.taken}/${w.expected} 次`;
  }

  // 汇总老人实时档案上下文(供豆包大模型与离线规则共用,让家人能直接询问老奶奶情况)。
  // 只写真实有的数据:没有接居家传感器,所以不提"居家环境"
  static elderContext(): string {
    const name: string = Store.elderName();
    const age: number = (AppStorage.get('elderAge') as number) ?? 72;
    const meds: Medication[] = (AppStorage.get('meds') as Medication[]) ?? [];
    const alerts: Alert[] = (AppStorage.get('alerts') as Alert[]) ?? [];
    const acts: ActivityEvent[] = (AppStorage.get('activities') as ActivityEvent[]) ?? [];

    const dueList: string[] = [];
    const doneList: string[] = [];
    // 一顿一条:一天几次的药会列好几次,各带自己的时间
    for (const d of Store.doseList(meds)) {
      const m: Medication | null = Store.medOf(d, meds);
      if (m === null) {
        continue;
      }
      const label: string = `${m.name}(${d.time})`;
      if (Store.isDoseTakenToday(m, d.idx)) {
        doneList.push(label);
      } else {
        dueList.push(label);
      }
    }
    const pending: Alert[] = alerts.filter((a: Alert): boolean => a.status === 'pending');
    const lastAct: string = acts.length > 0 ? `${acts[0].at} ${acts[0].what}` : '暂无记录';

    return `老人:${name}(${age}岁);` +
      `最新血压:${Store.lastBp()}(${Store.lastAbnormal() ? '偏高' : '正常'}),脉率:${Store.lastHr()}次/分(这一项在本应用里叫“脉率”,回答时也请说“脉率”);` +
      `本周血压总结:${Store.weeklySummary()}` +
      `今日用药:${Store.takenCount()}/${Store.totalCount()}次(已服:${doneList.length > 0 ? doneList.join('、') : '无'};待服:${dueList.length > 0 ? dueList.join('、') : '全部完成'});` +
      `待处理告警:${pending.length}条${pending.length > 0 ? '(' + pending.map((a: Alert): string => a.content).join(';') + ')' : ''};` +
      `最近活动:${lastAct}。`;
  }

  // ---------- 主动守护:到点检查(进智能体页时调一次) ----------
  // 智能体不等提问:按紧急程度看"该开口"的事,取最要紧的一件直接说。每次进入最多主动说一句,
  // 同一件事只提一次(消息 id 当去重键)。
  // 注意:规格明令禁止"无活动提醒"——这里不做,也不要加任何按活动记录触发的提醒。
  // (以前第一条是"燃气 / 明火告警未处理"的远程消警提醒;这两类告警已经下线,一起去掉)
  static proactiveCheck(role: string): ChatMsg | null {
    const elder: string = Store.elderName();
    const elderId: string = Store.activeElderId();

    // 1. 连续两次血压偏高:主动问要不要通知家人(家人端则问要不要提醒老人复测)
    const records: HealthRecord[] = (AppStorage.get('records') as HealthRecord[]) ?? [];
    if (records.length >= 2 && records[0].abnormal && records[1].abnormal) {
      // 以"这一段连续偏高里最早的一条"为键:同一段只问一次,不每测出一次偏高就问一遍
      let oldest: HealthRecord = records[0];
      for (const r of records) {
        if (!r.abnormal) {
          break;
        }
        oldest = r;
      }
      const bpId: string = `nudge_bp_${oldest.id}`;
      if (!Store.alreadySaid(bpId)) {
        const pair: string = `${records[0].sys}/${records[0].dia}、${records[1].sys}/${records[1].dia}`;
        const bp: ChatMsg = role === 'family'
          ? {
            id: bpId, role: 'bot', elderId: elderId, proactive: 'bp', actionKind: 'warn',
            text: `${elder}最近两次血压都偏高（${pair}），要我提醒老人静坐休息后复测吗？`,
            buttons: [{ label: '提醒复测', act: 'bpRemind' }, { label: '暂不用', act: 'dismiss' }]
          }
          : {
            id: bpId, role: 'bot', elderId: elderId, proactive: 'bp', actionKind: 'warn',
            text: `${elder}，最近两次血压都偏高（${pair}），要我通知家人多留意吗？`,
            buttons: [{ label: '通知家人', act: 'bpNotify' }, { label: '暂不用', act: 'dismiss' }]
          };
        return bp;
      }
    }

    // 3. 到服药时间还没打卡(今天已过点、还没吃的那一顿;一天几次的药每顿各提一次)
    Store.rollMedDay();
    const today: string = Store.todayKey();
    const meds: Medication[] = (AppStorage.get('meds') as Medication[]) ?? [];
    for (const d of Store.pendingDoses(meds)) {
      const m: Medication | null = Store.medOf(d, meds);
      if (m === null || !Store.timeDueNow(d.time)) {
        continue;
      }
      // 去重键带上"第几顿":早那顿提过了,晚那顿到点还会再提一次
      const medId: string = `nudge_med_${d.medId}_${d.idx}_${today}`;
      if (Store.alreadySaid(medId)) {
        continue;
      }
      const med: ChatMsg = {
        id: medId, role: 'bot', elderId: elderId, proactive: 'med', actionKind: 'primary',
        text: role === 'family'
          ? `${elder} ${d.time} 的${m.name}还没打卡，要我记打卡吗？`
          : `${elder}，${d.time} 的${m.name}还没吃，要我记打卡吗？`,
        buttons: [{ label: '一键打卡', act: 'taken', target: `${d.medId}:${d.idx}` }]
      };
      return med;
    }
    return null;
  }

  // 这件事是否已经主动提过(去重键就是那条消息的 id)
  private static alreadySaid(key: string): boolean {
    const chats: ChatMsg[] = (AppStorage.get('chats') as ChatMsg[]) ?? [];
    return chats.some((c: ChatMsg): boolean => c.id === key);
  }

  // 执行主动开口消息上的按钮,返回要追加到对话里的结果卡("暂不用"返回 null,不回话)。
  // (以前这里还有"远程消警"按钮:燃气 / 明火告警下线后一起去掉了;confirmed 参数留着,调用方不用改)
  static runNudgeButton(b: ChatButton, confirmed: boolean = false): AgentResult | null {
    const elder: string = Store.elderName();
    if (b.act === 'taken') {
      // target = "药品id:第几顿"(以前的消息只带了"药品id":当作这种药今天最先该吃的那一顿)
      const parts: string[] = (b.target ?? '').split(':');
      const want: number = Number(parts[0]);
      const idx: number = parts.length > 1 ? Number(parts[1]) : -1;
      let target: Medication | null = null;
      for (const m of (AppStorage.get('meds') as Medication[]) ?? []) {
        if (m.id === want) {
          target = m;
          break;
        }
      }
      if (target === null) {
        return {
          reply: '没找到这条用药计划，可能已经被删除了。',
          actionTitle: '未能打卡', actionBadge: '未找到', actionKind: 'warn'
        };
      }
      // 已经打过卡(比如在用药页点过),不重复记
      if (idx >= 0 ? Store.isDoseTakenToday(target, idx) : Store.isTakenToday(target)) {
        return Store.alreadyTakenResult(target, idx);
      }
      const done: AgentResult | null = Store.takeMedResult(target, idx, true);
      return done === null ? Store.alreadyTakenResult(target, idx) : done;
    }
    if (b.act === 'bpNotify' || b.act === 'bpRemind') {
      const records: HealthRecord[] = (AppStorage.get('records') as HealthRecord[]) ?? [];
      const pair: string = records.length >= 2
        ? `${records[0].sys}/${records[0].dia}、${records[1].sys}/${records[1].dia}` : Store.lastBp();
      // 用 chat 而不是 reminder:reminder 在老人端会触发"该吃药了"的语音播报,和血压提醒对不上
      if (b.act === 'bpNotify') {
        Store.sendMessage('chat', `${elder}最近两次血压都偏高（${pair}），请关注并电话确认`);
        return {
          reply: `已经通知家人了，${Store.primaryContactLabel()}会在消息中心看到这条血压提醒。`,
          actionTitle: '已执行 · 通知家人', actionBadge: '已发送', actionKind: 'warn',
          actionDetail: `最近两次血压：${pair}\n已推送至家人端消息中心并弹窗提醒`
        };
      }
      Store.sendMessage('chat', `血压有点高（最近两次 ${pair}），先静坐休息10分钟，再复测一次好吗？`);
      return {
        reply: `已向${elder}的老人端发送复测提醒。`,
        actionTitle: '已执行 · 提醒复测', actionBadge: '已发送', actionKind: 'warn',
        actionDetail: `最近两次血压：${pair}\n已推送至老人端消息中心并弹窗提醒`
      };
    }
    return null;
  }

  // 给某种药的一顿打卡并返回结果卡("吃药了"指令与主动消息的"一键打卡"共用同一口径)。
  // idx < 0 = 没说是哪一顿,记它今天最先该吃的那一顿;这种药今天已经吃完了返回 null(由调用方回"已经吃完了")。
  // viaButton:是用户点了消息上的按钮,标题不写"已自动执行"(那是智能体替用户执行的说法)
  private static takeMedResult(m: Medication, idx: number = -1, viaButton: boolean = false): AgentResult | null {
    Store.rollMedDay();
    const meds: Medication[] = (AppStorage.get('meds') as Medication[]) ?? [];
    let pick: Dose | null = null;
    for (const d of Store.pendingDoses(meds)) {
      if (d.medId === m.id && (idx < 0 || d.idx === idx)) {
        pick = d;
        break;
      }
    }
    if (pick === null) {
      return null;
    }
    Store.markDoses([pick]);
    // 一天几次的药说清楚是哪一顿
    const when: string = m.times.length > 1 ? `${pick.time} 这一顿` : '';
    return {
      reply: `太棒了！已帮${Store.elderName()}完成「${m.name}」${when}的服药打卡，今日已完成 ${Store.takenCount()}/${Store.totalCount()} 次服药。`,
      actionTitle: viaButton ? '已执行 · 用药打卡' : '已自动执行 · 用药打卡',
      actionBadge: `${Store.takenCount()}/${Store.totalCount()} 次`,
      actionKind: 'ok',
      actionDetail: `${m.name} ${m.dose}（${pick.time}）→ 已服用\n已同步更新家人端总览与桌面守护卡片`
    };
  }

  private static medsDoneResult(): AgentResult {
    return {
      reply: `${Store.elderName()}今天的药品已经全部服完啦（${Store.takenCount()}/${Store.totalCount()} 次），无需重复打卡。`,
      actionTitle: '今日用药状态检查',
      actionBadge: '全部完成',
      actionKind: 'ok',
      actionDetail: `共 ${Store.totalCount()} 次服药计划已全部打卡完成`
    };
  }

  // 今天还没吃的顿怎么列出来:"早 8:00 缬沙坦、晚 18:30 二甲双胍";没有待服的顿是空串
  private static pendingText(meds: Medication[]): string {
    const parts: string[] = [];
    for (const d of Store.pendingDoses(meds)) {
      const m: Medication | null = Store.medOf(d, meds);
      if (m !== null) {
        parts.push(`${d.time} ${m.name}`);
      }
    }
    return parts.join('、');
  }

  // 这一顿(或这种药)已经打过卡了,不用重复记。今天的药全吃完了回"全部服完";
  // 还有别的顿没吃就说清楚还剩几顿(一天几次的药,早那顿吃过不代表今天吃完)
  private static alreadyTakenResult(m: Medication, idx: number): AgentResult {
    const meds: Medication[] = (AppStorage.get('meds') as Medication[]) ?? [];
    const left: number = Store.pendingDoses(meds).length;
    if (left === 0) {
      return Store.medsDoneResult();
    }
    const time: string = idx >= 0 && idx < m.times.length ? m.times[idx] : '';
    const which: string = time.length > 0 ? `${time} 这一顿` : '今天';
    const tag: string = time.length > 0 ? `（${time}）` : '';
    return {
      reply: `「${m.name}」${which}已经打过卡了，不用重复记。今天还剩 ${left} 顿没吃：${Store.pendingText(meds)}。`,
      actionTitle: '已打过卡 · 无需重复',
      actionBadge: `${Store.takenCount()}/${Store.totalCount()} 次`,
      actionKind: 'ok',
      actionDetail: `${m.name} ${m.dose}${tag}→ 之前已服用\n今日进度没有变化`
    };
  }

  // ---------- 可执行动作的养老智能体(端侧意图识别 + Tool Calling 业务闭环) ----------
  // confirmed:界面已对高风险动作(发周报/家人端SOS)二次确认;没确认时这些动作只返回确认卡、不执行。
  // 例外:老人端 SOS 是救命通道,一句话立即执行,不设确认。
  static async runAgent(q: string, role: string, confirmed: boolean = false): Promise<AgentResult> {
    const clean: string = q.trim();
    const elder: string = Store.elderName();

    // 1. 工具:自动录入血压/心率 (如 "记血压 136 84 心率 76" / "录入血压148/92")
    if (clean.indexOf('血压') >= 0 || clean.indexOf('记') >= 0 || clean.indexOf('录') >= 0) {
      const nums: RegExpMatchArray | null = clean.match(/\d{2,3}/g);
      if (nums !== null && nums.length >= 2) {
        const sys: number = Number(nums[0]);
        const dia: number = Number(nums[1]);
        const hr: number = nums.length >= 3 ? Number(nums[2]) : 76;
        if (sys >= 70 && sys <= 250 && dia >= 40 && dia <= 160 && sys > dia) {
          const safeHr: number = (hr >= 40 && hr <= 180) ? hr : 76;
          const abn: boolean = Store.addRecord(sys, dia, safeHr);
          return {
            reply: abn
              ? `已帮${elder}记录本次血压（${sys}/${dia}），当前偏高，已同步生成关注告警通知家人，建议先静坐休息。`
              : `好的，已帮${elder}记录本次健康数据，血压 ${sys}/${dia} 正常平稳，已同步更新趋势图与桌面卡片。`,
            actionTitle: abn ? '已自动执行 · 录入并触发关注预警' : '已自动执行 · 录入健康数据',
            actionBadge: abn ? '偏高' : '正常',
            actionKind: abn ? 'warn' : 'ok',
            actionDetail: `收缩压 ${sys} / 舒张压 ${dia} mmHg · 脉率 ${safeHr} 次/分\n已写入今日健康档案并同步家人端`
          };
        }
      }
    }

    // 2. 工具:用药自动打卡 (如 "午饭的药吃了" / "我吃药了" / "缬沙坦吃了" / "打卡")
    const isAskMed: boolean = clean.indexOf('吗') >= 0 || clean.indexOf('忘') >= 0 || clean.indexOf('漏') >= 0 || clean.indexOf('提醒') >= 0;
    if (!isAskMed && (clean.indexOf('吃了') >= 0 || clean.indexOf('服药') >= 0 || clean.indexOf('打卡') >= 0 || clean.indexOf('已服') >= 0)) {
      const meds: Medication[] = (AppStorage.get('meds') as Medication[]) ?? [];
      // 句子里带了用药计划里的药名就只认那种药(哪怕它今天已经吃完了,也不能改记成别的药);
      // 没说药名(或对不上用药计划)就记现在这一顿对应的药
      let target: Medication | null = null;
      for (const m of meds) {
        if (clean.indexOf(m.name) >= 0) {
          target = m;
          break;
        }
      }
      if (target === null) {
        const first: Dose | null = Store.dueDoseOf(meds);
        target = first !== null ? Store.medOf(first, meds) : null;
      }
      if (target !== null) {
        const done: AgentResult | null = Store.takeMedResult(target, -1, false);
        return done === null ? Store.alreadyTakenResult(target, -1) : done;
      }
      return Store.medsDoneResult();
    }

    // 3. 工具:紧急 SOS 呼救
    if (clean.indexOf('紧急求助') >= 0 || clean.indexOf('呼救') >= 0 || clean.indexOf('救命') >= 0 || clean.indexOf('不舒服') >= 0) {
      // 老人端是救命通道:立即执行。家人端是替老人发起,误触会惊动所有人,先确认
      if (!confirmed && role !== 'elder') {
        return {
          reply: '',
          confirm: {
            tool: 'sos',
            title: '发起紧急呼救',
            targetLabel: '首要联系人',
            target: Store.primaryContactLabel(),
            effect: `确认后会以「${elder}」的名义生成一条紧急呼救告警：告警中心新增紧急记录，老人端会收到强弹窗提醒。` +
              `请先确认老人此刻确实需要帮助。`
          }
        };
      }
      Store.raiseAlert('sos', '紧急', `${elder}通过智能体发起紧急求助，请立即回电确认！`);
      return {
        reply: `别担心${elder}，已第一时间发出紧急呼救告警，正在通知${Store.primaryContactLabel()}！`,
        actionTitle: '已自动执行 · 紧急 SOS 呼救',
        actionBadge: '紧急',
        actionKind: 'danger',
        actionDetail: `已写入告警中心并向家人端弹窗强提醒\n首要联系人：${Store.primaryContactLabel()}`
      };
    }

    // 4. 工具:发送服药系统通知 / 提醒吃药
    if (clean.indexOf('提醒') >= 0 && (clean.indexOf('药') >= 0 || clean.indexOf('吃') >= 0)) {
      if (role === 'family') {
        Store.sendMessage('reminder', '该吃药了,请按时服药并打卡');
      }
      // 服药系统通知只发在老人端:老人端收到提醒时自己会显示,家人手机上不再多一条老人的服药通知
      const tip: string = role === 'family' ? '老人端收到提醒后弹窗并语音播报' : Store.publishMedNotification();
      const result: AgentResult = {
        reply: role === 'family'
          ? `已向${elder}的老人端发送吃药提醒，对方端会弹窗提醒并语音播报。`
          : `已为您发送一条系统服药提醒通知，请留意顶部通知栏并按时服药哦。`,
        actionTitle: role === 'family' ? '已自动执行 · 提醒吃药' : '已自动执行 · 服药提醒与系统通知',
        actionBadge: '已发送',
        actionKind: 'ok',
        actionDetail: tip
      };
      if (role !== 'family') {
        // 老人端:这条回复本身就是服药提醒(药名/剂量/注意点),由智能体直接朗读出来
        result.reply = `${Store.medReminderLine('该吃药了,请按时服药并打卡')}已同步发送系统服药通知。`;
        result.voice = true;
      }
      return result;
    }

    // 5. 工具:发起亲情呼叫
    if (clean.indexOf('打电话') >= 0 || clean.indexOf('呼叫') >= 0 || clean.indexOf('联系') >= 0) {
      const contacts: Contact[] = (AppStorage.get('contacts') as Contact[]) ?? [];
      // 老人端找呼叫对象:指令里点到姓名且已填号码的优先 → 没点到姓名就按称呼(女儿/儿子…)找已填号码的;
      // 点到了人但对方没填号码时记下来,后面如实提示是谁缺号码,不换成别人
      let picked: Contact | null = null;
      let missing: Contact | null = null;
      for (const c of contacts) {
        if (c.name.length > 0 && clean.indexOf(c.name) >= 0) {
          if (Phone.canDial(c.phone)) {
            picked = c;
            break;
          }
          if (missing === null) {
            missing = c;
          }
        }
      }
      if (picked === null) {
        for (const c of contacts) {
          if (c.relation.length > 0 && clean.indexOf(c.relation) >= 0) {
            if (Phone.canDial(c.phone)) {
              picked = c;
              break;
            }
            if (missing === null) {
              missing = c;
            }
          }
        }
      }
      if (picked === null && missing === null) {
        // 谁都没点到:打给紧急呼叫对象(填了号码的联系人里排第一的,同 dialPrimaryContact)
        picked = Store.callContact();
        if (picked === null && contacts.length > 0) {
          picked = contacts[0];
        }
      }
      if (picked === null) {
        picked = missing;
      }
      // 家人端"打电话"= 打给当前查看的老人;老人端 = 打给指令里点名的联系人(没点名则打给首位紧急联系人)
      const isFamily: boolean = role === 'family';
      const who: string = isFamily ? Store.elderName()
        : (picked !== null ? `${picked.relation} ${picked.name}` : Store.primaryContactLabel());
      const target: string = isFamily ? Phone.elderNumber()
        : (picked !== null ? Phone.normalize(picked.phone) : '');
      if (target.length === 0) {
        // 号码没填:不发起通话,明确告诉原因和去哪里填写
        return {
          reply: isFamily
            ? `还没有填写${who}的电话号码，暂时无法拨打。请先在登录页或绑定老人时填写老人手机号。`
            : `「${who}」还没有填写电话号码，暂时无法拨打。请家人在家人端「设置 → 紧急联系人管理」里填写。`,
          actionTitle: '亲情呼叫未发起',
          actionBadge: '缺号码',
          actionKind: 'warn',
          actionDetail: `呼叫对象：${who}\n原因：尚未填写可拨打的电话号码`
        };
      }
      Store.sendMessage('call', `电话呼叫 · ${who},请接听`);
      const dial: PhoneResult = await Phone.dial(target);
      return {
        reply: dial.ok
          ? `正在为您呼叫「${who}」，已为您打开系统通话。`
          : `已通知「${who}」，但没能打开系统通话：${dial.tip}。`,
        actionTitle: dial.ok ? '已自动执行 · 发起亲情呼叫' : '已发来电提醒 · 通话未拨出',
        actionBadge: dial.ok ? '呼叫中' : '未拨出',
        actionKind: dial.ok ? 'primary' : 'warn',
        actionDetail: `呼叫对象：${who}（${Store.maskNumber(target)}）\n` +
          (dial.ok ? '已拉起系统通话，并推送至消息中心' : dial.tip)
      };
    }

    // 6. 工具:一键生成并分享周报给家人
    if (clean.indexOf('周报') >= 0 && (clean.indexOf('发') >= 0 || clean.indexOf('分享') >= 0 || clean.indexOf('给') >= 0)) {
      const cands: string[] = Store.shareCandidateLabels();
      let target: string = cands.length > 0 ? cands[0] : Store.primaryContactLabel();
      for (const lbl of cands) {
        const parts: string[] = lbl.split(' ');
        const pureName: string = parts.length > 1 ? parts[1] : lbl;
        if (clean.indexOf(pureName) >= 0 || clean.indexOf(lbl) >= 0) {
          target = lbl;
          break;
        }
      }
      const summary: string = Store.weeklySummary();
      // 打卡率按真实的打卡记录算;没有记录就如实写。只写真实有的数据(没有接居家传感器,不提"居家环境")
      const rate: number = Store.medCompliance();
      const detail: string = rate < 0 ? '本周还没有服药打卡记录。' : `本周用药依从性${rate}%(最近 7 天${Store.medWeekText()})。`;
      if (!confirmed) {
        return {
          reply: '',
          confirm: {
            tool: 'report',
            title: '生成并分享健康周报',
            targetLabel: '接收人',
            target: target,
            effect: `确认后把「${elder}」本周的健康周报推送给对方（消息中心留档、跨设备弹窗、后台存档），发出后无法撤回。\n周报摘要：${summary}`
          }
        };
      }
      await Store.shareWeeklyReport(target, summary, detail);
      return {
        reply: `已为您生成${elder}本周健康周报，并分享给「${target}」，对方切换身份或打开家人端即可收到弹窗提醒。`,
        actionTitle: '已自动执行 · 生成并分享周报',
        actionBadge: '已送达',
        actionKind: 'primary',
        actionDetail: `接收人：${target}\n${summary}`
      };
    }

    // 7. 工具:今日风险汇总卡片。(以前第 7 条是"居家环境远程消警":燃气 / 明火告警下线后一起去掉)
    if (clean.indexOf('风险') >= 0 || clean.indexOf('总结') >= 0) {
      const pending: number = Store.pendingAlerts().length;
      const bpAbn: boolean = Store.lastAbnormal();
      const riskCnt: number = (bpAbn ? 1 : 0) + (pending > 0 ? 1 : 0);
      return {
        reply: `已为您汇总${elder}当前守护风险评估，${riskCnt === 0 ? '血压平稳，没有待处理的告警。' : `共有 ${riskCnt} 项需要家人重点关注。`}`,
        actionTitle: '实时守护风险评估',
        actionBadge: riskCnt === 0 ? '一切平稳' : `${riskCnt} 项需关注`,
        actionKind: riskCnt === 0 ? 'ok' : 'warn',
        actionDetail: `• 血压：${Store.lastBp()}（${bpAbn ? '偏高，建议关注' : '正常'}）\n• 用药：今日已服 ${Store.takenCount()}/${Store.totalCount()} 次\n• 安全：待处理告警 ${pending} 条`
      };
    }

    return { reply: Store.ask(clean) };
  }

  // ---------- AI意图问答(端侧老年健康与慢病用药引擎:查药库 + 30+常见症状与实时体征联动,不再已读乱回) ----------
  static ask(q: string): string {
    const clean: string = q.trim();
    const name: string = Store.elderName();
    const meds: Medication[] = (AppStorage.get('meds') as Medication[]) ?? [];
    const alerts: Alert[] = (AppStorage.get('alerts') as Alert[]) ?? [];
    const acts: ActivityEvent[] = (AppStorage.get('activities') as ActivityEvent[]) ?? [];

    // 0. 精准查询具体药品:问的是忌口("忌什么""能吃西柚吗")→ 按药库里的忌口条目答;
    //    否则答用法 / 剂量 / 注意事项(直接命中本机药库)
    for (const d of DrugDB.all()) {
      if (clean.indexOf(d.name) >= 0 || (d.alias.length >= 2 && clean.indexOf(d.alias) >= 0)) {
        if (DietAnswer.asks(clean)) {
          return DietAnswer.answer(clean.indexOf(d.name) >= 0 ? d.name : d.alias, d, clean) + CareCheck.herbNote(d, clean);
        }
        return `「${d.name}」属于${d.category}用药，常规剂量 ${d.dose}，建议 ${d.defaultTime}（${d.usage}）服用。注意事项：${d.remark}。具体请以医生处方为准。`;
      }
    }

    // 0.3 带着「药名」问忌口,药库里没有收录这种药:如实说(同下面 10.5 的道理,不落到"今日用药进度"上答非所问)
    if (Store.quotedName(clean).length >= 2 && DietAnswer.asks(clean)) {
      return DietAnswer.answer(Store.quotedName(clean), null, clean);
    }

    // 0.5 养生茶饮:问"喝什么茶""熬夜累了泡点什么"→ 从养生页的茶饮里挑和用药计划没有大冲突的几款(不让大模型自己编配方)
    if (CareCheck.asksTea(clean)) {
      return CareCheck.answerTea(clean, CareCheck.medsOf(meds));
    }

    // 1. 询问老人今日整体情况(家人高频提问)
    if (clean.indexOf('情况') >= 0 || clean.indexOf('怎么样') >= 0 || clean.indexOf('状态') >= 0 || clean.indexOf('还好') >= 0) {
      const pending: number = alerts.filter((a: Alert): boolean => a.status === 'pending').length;
      const dueNames: string[] = [];
      for (const d of Store.pendingDoses(meds)) {
        const m: Medication | null = Store.medOf(d, meds);
        if (m !== null) {
          dueNames.push(`${d.time}的${m.name}`);
        }
      }
      const medMsg: string = dueNames.length > 0 ? `还差${dueNames.join('、')}待服` : '今日药品已全部服完';
      const bpState: string = Store.lastAbnormal() ? '偏高,建议多关注' : '正常';
      return `${name}今日情况：最新血压 ${Store.lastBp()}（${bpState}），脉率 ${Store.lastHr()} 次/分；` +
        `用药 ${Store.takenCount()}/${Store.totalCount()} 次（${medMsg}）；` +
        `待处理告警 ${pending} 条。`;
    }

    // 2. 症状类:头晕/头痛/眩晕(结合当前实时血压判断)
    if (clean.indexOf('头晕') >= 0 || clean.indexOf('头痛') >= 0 || clean.indexOf('头疼') >= 0 || clean.indexOf('眩晕') >= 0 || clean.indexOf('发黑') >= 0) {
      const bpStr: string = Store.lastBp();
      const extra: string = Store.lastAbnormal()
        ? `您最近一次血压 ${bpStr} 偏高，头晕很可能与血压波动有关，请先安静坐下或半卧休息，10分钟后复测血压。`
        : `您最近血压 ${bpStr} 尚平稳，起身过猛易引发体位性低血压，建议先慢坐片刻、喝少量温水。`;
      return `${extra}如果伴随恶心、视物模糊、说话不清或持续不缓解，请立即点桌面上的「紧急呼救」卡片通知家人，并拨打 120！`;
    }

    // 3. 症状类:胸闷/胸痛/心慌/气短(结合心率给出急症预警)
    if (clean.indexOf('胸闷') >= 0 || clean.indexOf('胸痛') >= 0 || clean.indexOf('心慌') >= 0 || clean.indexOf('心悸') >= 0 || clean.indexOf('喘') >= 0 || clean.indexOf('气短') >= 0) {
      return `出现胸闷、心慌或气短千万不要硬撑！您最近脉率 ${Store.lastHr()} 次/分，请立刻停止活动、安静坐下深呼吸。若休息 5 分钟仍不缓解，或伴大汗、左肩背放射痛，请马上点桌面上的「紧急呼救」卡片并拨打 120！`;
    }

    // 4. 血糖 / 糖尿病 / 控糖 / 水果
    if (clean.indexOf('血糖') >= 0 || clean.indexOf('糖尿') >= 0 || clean.indexOf('控糖') >= 0 || clean.indexOf('低血糖') >= 0 || clean.indexOf('水果') >= 0) {
      return '控糖建议：主食粗细搭配（燕麦、糙米替代部分精米白面），水果选低糖的苹果、柚子、蓝莓并在两餐间少量吃；餐后 20 分钟散步有助于稳糖。若服用降糖药后出现手抖、出冷汗，警惕低血糖，立即含糖块或喝糖水。';
    }

    // 5. 血脂 / 胆固醇 / 高血脂
    if (clean.indexOf('血脂') >= 0 || clean.indexOf('胆固醇') >= 0 || clean.indexOf('油腻') >= 0) {
      return '控血脂要点：少吃动物内脏、肥肉、油炸和糕点，多吃深海鱼、豆制品与绿叶菜；他汀类降脂药（如阿托伐他汀）建议晚间固定时间服用，服药期间少喝西柚汁，如感肌肉酸痛及时告知医生。';
    }

    // 6. 感冒 / 咳嗽 / 喉咙痛 / 咽痛
    if (clean.indexOf('感冒') >= 0 || clean.indexOf('咳嗽') >= 0 || clean.indexOf('嗓子') >= 0 || clean.indexOf('喉咙') >= 0 || clean.indexOf('流鼻涕') >= 0) {
      return '感冒咳嗽期间多喝温开水、注意保暖和休息。特别提醒：老人吃感冒药切勿同时叠加多种复方感冒药（易重复摄入对乙酰氨基酚伤肝），高血压患者慎用含麻黄碱的感冒药；若连续发烧超 2 天或咳黄痰喘促，请尽快就医。';
    }

    // 7. 腰腿痛 / 关节 / 膝盖 / 抽筋 / 骨质疏松
    if (clean.indexOf('腰') >= 0 || clean.indexOf('腿') >= 0 || clean.indexOf('膝') >= 0 || clean.indexOf('关节') >= 0 || clean.indexOf('抽筋') >= 0 || clean.indexOf('骨质') >= 0) {
      return '关节与腰腿保养建议：注意膝腰保暖、避免受凉和突然弯腰提重物；夜间小腿抽筋可热敷轻柔拉伸，日常适当晒太阳、多喝牛奶豆浆补钙与维生素 D。若疼痛持续加重或伴下肢麻木，建议去骨科或康复科评估。';
    }

    // 8. 胃疼 / 胃不舒服 / 肚子 / 便秘 / 反酸
    if (clean.indexOf('胃') >= 0 || clean.indexOf('肚子') >= 0 || clean.indexOf('腹') >= 0 || clean.indexOf('反酸') >= 0 || clean.indexOf('便秘') >= 0) {
      if (clean.indexOf('便秘') >= 0) {
        return '缓解便秘小贴士：晨起空腹喝一杯温开水，多吃火龙果、燕麦、芹菜等富含膳食纤维的食物，饭后半小时顺时针轻揉腹部；切勿用力屏气排便，以免引起血压骤升。';
      }
      return '胃部不适或反酸时宜少食多餐、清淡温软，忌空腹喝浓茶和辛辣生冷食物；护胃药（如奥美拉唑）一般餐前 30 分钟整粒吞服。若同时服用阿司匹林并出现黑便或胃痛加剧，请尽快就医复查。';
    }

    // 9. 喝水 / 饮水
    if (clean.indexOf('喝水') >= 0 || clean.indexOf('饮水') >= 0 || clean.indexOf('口渴') >= 0) {
      return '老人喝水讲究“少量多次”：每天约 1500ml 温开水（心肾功能不全者遵医嘱控水），晨起喝一杯稀释血液，白天每隔 1~2 小时小口补水，晚上睡前 1 小时少喝以减少起夜防跌倒。';
    }

    // 10. 跌倒 / 防滑
    if (clean.indexOf('跌倒') >= 0 || clean.indexOf('摔倒') >= 0 || clean.indexOf('滑倒') >= 0) {
      return '若不慎摔倒切勿急着起身，先感受有无剧痛或头晕，确认无碍再扶稳家具缓慢爬起；如有明显疼痛请直接呼叫求助。平时浴室铺防滑垫、夜间开小夜灯、起身遵循“三个半分钟”（醒后躺半分钟、坐半分钟、床边垂腿半分钟）。';
    }

    // 10.5 问"某种药怎么吃"而药库里没有(第0步未命中):先看老人自己的用药计划;
    // 带了「药名」却查不到就如实说,不落到下一步的"今日用药进度"答非所问(添加药品页"问 AI 这药怎么吃"会带「药名」进来)
    if (clean.indexOf('怎么吃') >= 0 || clean.indexOf('怎么服') >= 0 || clean.indexOf('如何服') >= 0) {
      const quoted: string = Store.quotedName(clean);
      for (const m of meds) {
        const hit: boolean = m.name.length >= 2 && (clean.indexOf(m.name) >= 0 ||
          (quoted.length >= 2 && (m.name.indexOf(quoted) >= 0 || quoted.indexOf(m.name) >= 0)));
        if (hit) {
          const tip: string = (m.note !== undefined && m.note.length > 0) ? `；贴士：${m.note.split(' · ').join('，')}` : '';
          // 一天几次的药把每个时间点都念出来("每天 2 次,早 8:00、晚 18:30 服用")
          const often: string = m.times.length > 1 ? `每天 ${m.times.length} 次，` : '';
          return `「${m.name}」在${name}的用药计划里：每次 ${m.dose}，${often}${m.times.join('、')} 服用${tip}。具体请以医生处方为准。`;
        }
      }
      if (quoted.length >= 2) {
        return `「${quoted}」还没有收录进端侧药库，我不能凭空告诉您用法用量。请按药盒说明书或医生处方服用，拿不准时先问社区医生或药师。`;
      }
    }

    // 11. 询问吃药/用药进度(需在"忘/漏"之后区分)
    if ((clean.indexOf('吃药') >= 0 || clean.indexOf('用药') >= 0 || clean.indexOf('服药') >= 0 || clean.indexOf('药') >= 0) && clean.indexOf('忘') < 0 && clean.indexOf('漏') < 0) {
      const doneNames: string[] = [];
      const dueNames: string[] = [];
      for (const d of Store.doseList(meds)) {
        const m: Medication | null = Store.medOf(d, meds);
        if (m === null) {
          continue;
        }
        // 一天几次的药已服的带上时间,分清吃的是哪一顿
        const tag: string = m.times.length > 1 ? `(${d.time})` : '';
        if (Store.isDoseTakenToday(m, d.idx)) {
          doneNames.push(`${m.name}${tag}`);
        } else {
          dueNames.push(`${d.time} ${m.name}`);
        }
      }
      return `${name}今天已服药 ${Store.takenCount()}/${Store.totalCount()} 次。` +
        (doneNames.length > 0 ? `已服：${doneNames.join('、')}；` : '') +
        (dueNames.length > 0 ? `待服：${dueNames.join('、')}。您也可以直接说“吃药了”让我帮您打卡。` : '今天的药已全部吃完，很棒！');
    }

    // 12. 询问血压情况(区分"怎么测血压准"操作指导)
    if (clean.indexOf('血压') >= 0 && clean.indexOf('测') < 0) {
      if (clean.indexOf('高怎么办') >= 0 || clean.indexOf('偏高') >= 0 || clean.indexOf('降压') >= 0) {
        return `发现血压偏高先别紧张：立即静坐休息 10 分钟后复测；切勿自行加倍吃降压药。您目前最新血压 ${Store.lastBp()}。日常坚持低盐（<5克/天）、规律服药，若收缩压持续 ≥160 或伴头晕胸闷请尽快就医。`;
      }
      return `${name}最新血压 ${Store.lastBp()}（${Store.lastAbnormal() ? '偏高' : '正常'}）。${Store.weeklySummary()}`;
    }

    // 13. 问到燃气 / 明火 / 着火:颐养四季没有接这类居家传感器,如实说看不到,再给一句安全提醒
    if (clean.indexOf('燃气') >= 0 || clean.indexOf('明火') >= 0 || clean.indexOf('火焰') >= 0 || clean.indexOf('着火') >= 0 ||
      clean.indexOf('消警') >= 0 || clean.indexOf('煤气') >= 0) {
      return '颐养四季没有接燃气、明火这类居家传感器，这一项我这边看不到。平时用完气关好阀门；' +
        '如果闻到燃气味，先开窗、别开灯别打火，再到室外拨打燃气公司电话；看到火情先离开现场，再拨打 119。';
    }

    // 13.5 询问安全 / 告警
    if (clean.indexOf('告警') >= 0 || clean.indexOf('安全') >= 0 || clean.indexOf('环境') >= 0) {
      const pending: Alert[] = alerts.filter((a: Alert): boolean => a.status === 'pending');
      const alertStr: string = pending.length > 0
        ? `有 ${pending.length} 条待处理告警（${pending[0].content}），请尽快联系确认`
        : '暂无待处理告警';
      return `${name}居家安全状况：${alertStr}。有紧急情况时，老人按手机底栏中间的红色按钮就能呼叫家人。`;
    }

    // 14. 询问心率/最近活动
    if (clean.indexOf('心率') >= 0 || clean.indexOf('脉率') >= 0 || clean.indexOf('脉搏') >= 0 || clean.indexOf('活动') >= 0 || clean.indexOf('动态') >= 0) {
      const lastAct: string = acts.length > 0 ? `${acts[0].at} ${acts[0].what}` : '暂无活动记录';
      const hr: number = Store.lastHr();
      const hrTip: string = hr > 100 ? '偏快，建议静坐复测' : (hr > 0 && hr < 55 ? '偏慢，若伴头晕请关注' : '处于正常范围（60~100次/分）');
      return `${name}最近脉率 ${hr} 次/分（${hrTip}），最近一次活动为：${lastAct}。`;
    }

    if (clean.indexOf('运动') >= 0 || clean.indexOf('散步') >= 0 || clean.indexOf('锻炼') >= 0) {
      return '适合老人的温和运动有散步、太极、八段锦，每次 20~30 分钟、微微出汗即可；避免清晨低温剧烈运动和憋气用力，运动前后各测一次血压更稳妥。';
    }
    if (clean.indexOf('忘') >= 0 || clean.indexOf('漏') >= 0) {
      return '漏服药品处理原则：想起时距离原定时间不久可立即补服；若已接近下一次服药时间则跳过本次、按原计划吃下一顿，切勿一次服用双倍剂量！';
    }
    if (clean.indexOf('测') >= 0) {
      return '测血压标准做法：早晨起床排尿后、服药前测量最准；测前静坐 5 分钟，双脚平放不翘腿，袖带绑在上臂与心脏同一高度，连测两次取平均值。';
    }
    if (clean.indexOf('吃') >= 0 || clean.indexOf('食') >= 0 || clean.indexOf('饭') >= 0 || clean.indexOf('菜') >= 0) {
      return '老年慢病饮食原则：低盐（每天少于 5 克）、低油、少腌菜酱菜；多吃绿叶菜、芹菜、木耳、燕麦和鱼蛋奶，细嚼慢咽七八分饱最养胃稳压。';
    }
    if (clean.indexOf('发烧') >= 0 || clean.indexOf('发热') >= 0 || clean.indexOf('体温') >= 0) {
      return '体温 ≥37.3℃ 属于发热：先多喝温水、温毛巾擦拭额头颈部物理降温；超过 38.5℃ 可遵医嘱退热，若高热持续或伴寒战气促请及时通知家人就医。';
    }
    if (clean.indexOf('睡') >= 0 || clean.indexOf('失眠') >= 0 || clean.indexOf('梦') >= 0) {
      return '助眠建议：午睡控制在 30 分钟以内，下午 3 点后不喝浓茶咖啡，晚上睡前温水泡脚 15 分钟、少看手机，保持卧室安静微暗更易入睡。';
    }
    if (clean.indexOf('你好') >= 0 || clean.indexOf('您好') >= 0 || clean.indexOf('嗨') >= 0 || clean.indexOf('在吗') >= 0) {
      return `${name}您好，颐养四季一直陪着您呢！目前最新血压 ${Store.lastBp()}，今日服药 ${Store.takenCount()}/${Store.totalCount()} 次。有任何身体不舒服或想让我帮您记血压、打卡、联系家人都直接说就行。`;
    }
    if (clean.indexOf('谢谢') >= 0 || clean.indexOf('辛苦') >= 0 || clean.indexOf('棒') >= 0) {
      return `不客气，照顾好${name}的健康是我的本分！记得按时吃药、保持好心情，有需要随时叫我。`;
    }

    // 15. 诚恳兜底:复述用户的问题焦点 + 结合当前真实体征给建议(不再机械复读广告句)
    const snippet: string = clean.length > 18 ? clean.substring(0, 18) + '…' : clean;
    return `关于您问的「${snippet}」，端侧健康知识库暂未收录专门的医学解答。结合${name}当前监测数据（最新血压 ${Store.lastBp()}、脉率 ${Store.lastHr()} 次/分），若涉及持续不适或调整用药，建议先咨询社区医生或直接让我「给家人打电话」陪同就诊。`;
  }

  // 取出问题里「…」中的名字(没有则返回空串),如"「瑞舒伐他汀钙片」这药怎么吃" → 瑞舒伐他汀钙片
  private static quotedName(q: string): string {
    const from: number = q.indexOf('「');
    const to: number = q.indexOf('」');
    return (from >= 0 && to > from + 1) ? q.substring(from + 1, to).trim() : '';
  }

  // 这个问题是否留给规则问答、不交给大模型:问的是药库里或老人用药计划里有的药(剂量和时间以库里为准),
  // 或者带着「药名」问吃法却查不到(规则会如实说未收录,不让模型凭印象报剂量)
  static preferRuleAnswer(q: string): boolean {
    const clean: string = q.trim();
    for (const d of DrugDB.all()) {
      if (clean.indexOf(d.name) >= 0 || (d.alias.length >= 2 && clean.indexOf(d.alias) >= 0)) {
        return true;
      }
    }
    for (const m of (AppStorage.get('meds') as Medication[]) ?? []) {
      if (m.name.length >= 2 && clean.indexOf(m.name) >= 0) {
        return true;
      }
    }
    const asksUsage: boolean = clean.indexOf('怎么吃') >= 0 || clean.indexOf('怎么服') >= 0 || clean.indexOf('如何服') >= 0;
    // 带着「药名」问忌口但药库没有、问的是茶饮养生:都留给规则答(如实说未收录 / 按养生页的数据推荐)
    if (Store.quotedName(clean).length >= 2 && DietAnswer.asks(clean)) {
      return true;
    }
    return (Store.quotedName(clean).length >= 2 && asksUsage) || CareCheck.asksTea(clean);
  }
}
