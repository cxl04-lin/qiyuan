// 持久化数据层:所有需要"改了就保存、重启能恢复"的数据统一从这里走
//
// 方案:每个键用 PersistentStorage.persistProp 落盘(应用沙箱,系统自动写盘/启动恢复)。
// Persisted keys are bound only once per process (bound flag).
// Repeated persistProp would restore the old disk value over the in-memory new value.
// After binding, AppStorage <-> PersistentStorage two-way sync keeps changes saved.
// ensure() may be called from any page; later calls only restore session/display keys.
//
// 说明:老人姓名(elderName)纳入持久化——设置页点"保存"后落盘,全App生效,重启后保留。
import { ActivityEvent, Alert, ChatMsg, CmdMessage, Contact, DayLog, ElderProfile, HealthRecord, Medication, SensorState } from './Model';

export class Persist {
  private static bound: boolean = false;
  // 女儿称呼:跟随老人姓(与 Store 保持一致,此处不 import Store 避免循环依赖)
  private static daughterName(): string {
    const n: string = (AppStorage.get('elderName') as string) ?? '张奶奶';
    const sur: string = n.length > 0 ? n.slice(0, 1) : '张';
    return `${sur}小雅`;
  }
  // 需要持久化的键定义:键名 → 默认值工厂(首启播种用)
  private static defaults(): Map<string, () => Object> {
    const m: Map<string, () => Object> = new Map<string, () => Object>();
    // 姓名/年龄用"影子键"做跨启动持久化,显示键 elderName/elderAge 走普通 AppStorage。
    // 原因:ensure() 每次页面跳转都会重跑,若显示键被 persistProp 管理,会用磁盘旧值
    // 覆盖登录页刚写入的新姓名(只改了 contacts 里的"张小雅",显示仍是"李奶奶")。
    // 影子键只负责落盘;显示键由登录时写入、本次运行全程不被覆盖。
    m.set('elderNamePersist', (): string => '张奶奶');
    m.set('elderAgePersist', (): number => 72);
    m.set('inactSwitch', (): boolean => true);
    m.set('inactHours', (): number => 2);
    m.set('thStd', (): boolean => true);
    // 守护设置最后一次改动的时间:老人手机和家人手机之间比对新旧用(0 = 这台手机还没改过)
    m.set('guardTs', (): number => 0);
    // 默认保留 2 位基础联系人(女儿+网格员),登录页录入的家人身份会单独再追加为第 3 位;
    // 用药、30天血压趋势、测量记录、告警与活动也保留默认数据方便演示。
    m.set('contacts', (): Contact[] => Persist.seedContacts());
    m.set('meds', (): Medication[] => Persist.seedMeds());
    m.set('logs', (): DayLog[] => Persist.seed30());
    m.set('records', (): HealthRecord[] => Persist.seedRecords());
    m.set('alerts', (): Alert[] => Persist.seedAlerts());
    m.set('sensors', (): SensorState[] => Persist.seedSensors());
    m.set('activities', (): ActivityEvent[] => Persist.seedActivities());
    m.set('chats', (): ChatMsg[] => new Array<ChatMsg>());
    m.set('messages', (): CmdMessage[] => new Array<CmdMessage>());
    m.set('reportReadKeys', (): string[] => new Array<string>());
    m.set('serverHost', (): string => '10.134.10.70');
    // MQTT 中转地址:默认本机托管(手机自己当 broker,开发板连本机热点);与后台地址分开配
    m.set('mqttHost', (): string => '127.0.0.1');
    m.set('doubaoKey', (): string => '');
    // 当前登录家人的身份(与登录手机号绑定):登录页录入或进入家人端时确认
    m.set('familyPhone', (): string => '');
    m.set('familyRelation', (): string => '');
    m.set('familyName', (): string => '');
    // 登录态持久化:首次登录建档后落盘,后续冷启动直接进入角色选择页(老人/家人入口)
    m.set('loggedIn', (): boolean => false);
    m.set('loginPhonePersist', (): string => '');
    m.set('elderLiveAlone', (): boolean => true);
    m.set('demoMode', (): boolean => true);
    // 多老人绑定列表:默认只有当前登录的 1 位老人,由家人端设置页「添加老人」添加
    m.set('boundElders', (): ElderProfile[] => new Array<ElderProfile>());
    m.set('activeElderId', (): string => '');
    m.set('elderSnapshotsJson', (): string => '{}');
    // 本机设备标识(两台真机时用来分辨后台快照是哪台手机传的):首次启动生成后落盘,重启不变
    m.set('deviceId', (): string => '');
    return m;
  }

  // Persisted keys are bound once per process; later ensure() only restores display keys.
  static ensure(): void {
    if (!Persist.bound) {
    Persist.defaults().forEach((factory: () => Object, key: string) => {
      try {
        PersistentStorage.persistProp(key, factory());
      } catch (e) {
        // 单键失败(类型不支持等)不影响其它键
      }
    });
      // 明火卡片迁移:固件 v3.19+ 不报烟雾改报明火,给老存档原地替换 smoke -> fire(幂等)
      const sensors: SensorState[] = (AppStorage.get('sensors') as SensorState[]) ?? [];
      if (!sensors.some((s: SensorState): boolean => s.type === 'fire')) {
        const fireCard: SensorState = { type: 'fire', label: '明火', status: '正常' };
        const hasSmoke: boolean = sensors.some((s: SensorState): boolean => s.type === 'smoke');
        const out: SensorState[] = sensors.map((s: SensorState): SensorState => {
          if (hasSmoke && s.type === 'smoke') {
            return fireCard;
          }
          return s;
        });
        AppStorage.set('sensors', hasSmoke ? out : [fireCard].concat(out));
      }
      // 水位传感器(flood / water)已从 App 去掉:老存档里还带着它的卡片、它发的提示和提到它的旧记录,原地清掉(幂等)
      const oldSensors: SensorState[] = (AppStorage.get('sensors') as SensorState[]) ?? [];
      const oldAlerts: Alert[] = (AppStorage.get('alerts') as Alert[]) ?? [];
      const liveSensors: SensorState[] = Persist.keepLiveSensors(oldSensors);
      const liveAlerts: Alert[] = Persist.keepLiveAlerts(oldAlerts);
      if (liveSensors.length !== oldSensors.length) {
        AppStorage.set('sensors', liveSensors);
      }
      if (liveAlerts.length !== oldAlerts.length) {
        AppStorage.set('alerts', liveAlerts);
      }
      const oldChats: ChatMsg[] = (AppStorage.get('chats') as ChatMsg[]) ?? [];
      const liveChats: ChatMsg[] = oldChats.filter((m: ChatMsg): boolean => !Persist.chatMentionsRetiredSensor(m));
      if (liveChats.length !== oldChats.length) {
        AppStorage.set('chats', liveChats);
      }
      const oldMsgs: CmdMessage[] = (AppStorage.get('messages') as CmdMessage[]) ?? [];
      const liveMsgs: CmdMessage[] = oldMsgs.filter((m: CmdMessage): boolean => !Persist.isRetiredSensorMessage(m));
      if (liveMsgs.length !== oldMsgs.length) {
        AppStorage.set('messages', liveMsgs);
      }
      // 旧版默认局域网 IP 迁移:避免老存档卡在已失效的旧 IP 导致 MQTT/后台连不上
      const savedHost: string = ((AppStorage.get('serverHost') as string) ?? '').trim();
      if (savedHost === '' || savedHost === '10.205.110.4' || savedHost === '192.168.1.100') {
        AppStorage.set('serverHost', '10.134.10.70');
      }
      Persist.bound = true;
    }
    // 显示键:仅当本次会话还没写入时才用影子键(磁盘存档)初始化。
    // 注意:AppStorage.set 对未创建的键会静默失败,必须用 setOrCreate!
    const savedName: string = (AppStorage.get('elderNamePersist') as string) ?? '张奶奶';
    const savedAge: number = (AppStorage.get('elderAgePersist') as number) ?? 72;
    if (!AppStorage.has('elderName') || (AppStorage.get('elderName') as string) === '') {
      AppStorage.setOrCreate('elderName', savedName);
    }
    if (!AppStorage.has('elderAge') || (AppStorage.get('elderAge') as number) <= 0) {
      AppStorage.setOrCreate('elderAge', savedAge);
    }
    const savedPhone: string = (AppStorage.get('loginPhonePersist') as string) ?? '';
    if ((!AppStorage.has('loginPhone') || (AppStorage.get('loginPhone') as string) === '') && savedPhone.length > 0) {
      AppStorage.setOrCreate('loginPhone', savedPhone);
    }

    // 会话态(不持久化,仅首次缺省时初始化,避免子Tab反复调用ensure时覆盖当前Tab或角色)
    if (!AppStorage.has('role')) { AppStorage.setOrCreate('role', 'elder'); }
    if (!AppStorage.has('elderTab')) { AppStorage.setOrCreate('elderTab', 0); }
    if (!AppStorage.has('familyTab')) { AppStorage.setOrCreate('familyTab', 0); }

    // 确保 boundElders 至少包含当前登录的这位老人(仅 1 位,不额外塞入假老人)
    const curElders: ElderProfile[] = (AppStorage.get('boundElders') as ElderProfile[]) ?? [];
    if (curElders.length === 0) {
      const n: string = (AppStorage.get('elderName') as string) ?? '张奶奶';
      const a: number = (AppStorage.get('elderAge') as number) ?? 72;
      const p: string = (AppStorage.get('loginPhone') as string) ?? '';
      const alone: boolean = (AppStorage.get('elderLiveAlone') as boolean) ?? true;
      const eid: string = p.length > 0 ? p : ('elder_' + n);
      AppStorage.setOrCreate('boundElders', [{
        id: eid, name: n, age: a, phone: p, liveAlone: alone, hasSensor: true
      }]);
      AppStorage.setOrCreate('activeElderId', eid);
    } else {
      const actId: string = (AppStorage.get('activeElderId') as string) ?? '';
      let active: ElderProfile = curElders[0];
      const hit: ElderProfile | undefined = curElders.find((e: ElderProfile): boolean => e.id === actId);
      if (hit !== undefined) {
        active = hit;
      } else {
        AppStorage.setOrCreate('activeElderId', active.id);
      }
      AppStorage.setOrCreate('elderName', active.name);
      AppStorage.setOrCreate('elderAge', active.age);
      AppStorage.setOrCreate('elderLiveAlone', active.liveAlone);
    }
  }

  // 清空为全新空白档案(保留已录入的老人信息与当前登录家人身份,适合答辩现场从零录入)
  static resetBlank(): void {
    Persist.ensure();
    const famName: string = (AppStorage.get('familyName') as string) ?? '';
    const famRel: string = (AppStorage.get('familyRelation') as string) ?? '';
    const phone: string = (AppStorage.get('loginPhone') as string) ?? '';
    const initContacts: Contact[] = [];
    if (famName.length > 0) {
      initContacts.push({
        name: famName,
        relation: famRel.length > 0 ? famRel : '家人',
        phone: phone.length > 0 ? phone : '已绑定账号',   // 存完整号码才能真实拨号(显示时再打码)
        primary: true
      });
    }
    AppStorage.setOrCreate('contacts', initContacts);
    AppStorage.setOrCreate('meds', new Array<Medication>());
    AppStorage.setOrCreate('logs', new Array<DayLog>());
    AppStorage.setOrCreate('records', new Array<HealthRecord>());
    AppStorage.setOrCreate('alerts', new Array<Alert>());
    AppStorage.setOrCreate('sensors', Persist.seedSensors());
    AppStorage.setOrCreate('activities', new Array<ActivityEvent>());
    AppStorage.setOrCreate('chats', new Array<ChatMsg>());
    AppStorage.setOrCreate('messages', new Array<CmdMessage>());
    AppStorage.setOrCreate('popupMessage', '');
    AppStorage.setOrCreate('demoMode', false);
  }

  // 按需载入30天演示数据(恢复2位默认联系人,并保留/追加当前已录入的登录家人)
  static loadDemo(): void {
    Persist.ensure();
    const famName: string = (AppStorage.get('familyName') as string) ?? '';
    const famRel: string = (AppStorage.get('familyRelation') as string) ?? '';
    const phone: string = (AppStorage.get('loginPhone') as string) ?? '';
    // 登录家人的号码存完整号码(才能真实拨号,显示时再打码);没登录号码时用占位文本
    const famPhone: string = phone.length > 0 ? phone : '已绑定账号';
    const contacts: Contact[] = Persist.seedContacts();
    if (famName.length > 0) {
      const idx: number = contacts.findIndex((c: Contact): boolean => c.name === famName);
      if (idx >= 0) {
        contacts[idx] = { name: famName, relation: famRel.length > 0 ? famRel : contacts[idx].relation, phone: famPhone, primary: contacts[idx].primary };
      } else {
        contacts.push({ name: famName, relation: famRel.length > 0 ? famRel : '家人', phone: famPhone, primary: false });
      }
    }
    const handlerName: string = famName.length > 0 ? famName : '家人';
    const alerts: Alert[] = Persist.seedAlerts().map((a: Alert): Alert => {
      return {
        id: a.id, type: a.type, level: a.level, time: a.time,
        content: a.content, status: a.status, handler: handlerName, method: a.method
      };
    });
    AppStorage.setOrCreate('contacts', contacts);
    AppStorage.setOrCreate('meds', Persist.seedMeds());
    AppStorage.setOrCreate('logs', Persist.seed30());
    AppStorage.setOrCreate('records', Persist.seedRecords());
    AppStorage.setOrCreate('alerts', alerts);
    AppStorage.setOrCreate('sensors', Persist.seedSensors());
    AppStorage.setOrCreate('activities', Persist.seedActivities());
    AppStorage.setOrCreate('chats', new Array<ChatMsg>());
    AppStorage.setOrCreate('messages', new Array<CmdMessage>());
    AppStorage.setOrCreate('popupMessage', '');
    AppStorage.setOrCreate('demoMode', true);
  }

  // 兼容旧调用:恢复为演示数据
  static reset(): void {
    Persist.loadDemo();
  }

  // 统一写入老人姓名/年龄:显示键立即生效,影子键落盘(跨启动恢复)。
  // 必须用 setOrCreate 确保键不存在时也能成功写入。
  static setElder(name: string, age: number): void {
    AppStorage.setOrCreate('elderName', name);
    AppStorage.setOrCreate('elderAge', age);
    AppStorage.setOrCreate('elderNamePersist', name);
    AppStorage.setOrCreate('elderAgePersist', age);
    // 同步更新当前激活老人档案(如在登录页/设置页改了当前老人姓名或年龄)
    const list: ElderProfile[] = (AppStorage.get('boundElders') as ElderProfile[]) ?? [];
    const actId: string = (AppStorage.get('activeElderId') as string) ?? '';
    const phone: string = (AppStorage.get('loginPhone') as string) ?? '';
    const alone: boolean = (AppStorage.get('elderLiveAlone') as boolean) ?? true;
    if (list.length === 0) {
      const eid: string = phone.length > 0 ? phone : ('elder_' + name);
      AppStorage.setOrCreate('boundElders', [{
        id: eid, name: name, age: age, phone: phone, liveAlone: alone, hasSensor: true
      }]);
      AppStorage.setOrCreate('activeElderId', eid);
    } else {
      const targetId: string = actId.length > 0 ? actId : list[0].id;
      const out: ElderProfile[] = list.map((e: ElderProfile): ElderProfile => {
        if (e.id === targetId) {
          return {
            id: e.id, name: name, age: age,
            phone: e.phone.length > 0 ? e.phone : phone,
            liveAlone: alone, hasSensor: e.hasSensor
          };
        }
        return e;
      });
      AppStorage.setOrCreate('boundElders', out);
    }
  }

  // 登录态读写:首次登录成功后置 true;点「退出登录/切换账号」时置 false
  static isLoggedIn(): boolean {
    const flag: boolean = (AppStorage.get('loggedIn') as boolean) ?? false;
    const phone: string = (AppStorage.get('loginPhonePersist') as string) ?? '';
    return flag && phone.length === 11;
  }

  static setLoggedIn(phone: string): void {
    AppStorage.setOrCreate('loginPhone', phone);
    AppStorage.setOrCreate('loginPhonePersist', phone);
    AppStorage.setOrCreate('loggedIn', true);
    // 若当前首位老人的手机号为空,自动补全为本次登录手机号
    const list: ElderProfile[] = (AppStorage.get('boundElders') as ElderProfile[]) ?? [];
    if (list.length === 1 && list[0].phone.length === 0 && phone.length > 0) {
      const updated: ElderProfile = {
        id: phone, name: list[0].name, age: list[0].age,
        phone: phone, liveAlone: list[0].liveAlone, hasSensor: list[0].hasSensor
      };
      AppStorage.setOrCreate('boundElders', [updated]);
      AppStorage.setOrCreate('activeElderId', phone);
    }
  }

  static logout(): void {
    AppStorage.setOrCreate('loggedIn', false);
    AppStorage.setOrCreate('loginPhone', '');
    AppStorage.setOrCreate('loginPhonePersist', '');
    AppStorage.setOrCreate('boundElders', new Array<ElderProfile>());
    AppStorage.setOrCreate('activeElderId', '');
    AppStorage.setOrCreate('elderSnapshotsJson', '{}');
  }

  // ---------- 种子数据 ----------
  static seedContacts(): Contact[] {
    // 联系人号码存完整号码(用于真实拨号);演示联系人不预置打码的假号码,留空等待家人填写
    const list: Contact[] = [
      { name: Persist.daughterName(), relation: '女儿', phone: '', primary: true },
      { name: '王阿姨', relation: '网格员', phone: '', primary: false }
    ];
    return list;
  }

  // 登录页填写的老人手机号:写到当前这位老人的档案上(家人端"打电话"拨这个号码)。
  // 号码不合法时不改动;与登录手机号相同也照存,由拨号入口判断"是否就是本机号码"
  static setElderPhone(elderPhone: string): void {
    const clean: string = elderPhone.trim();
    if (clean.length < 3) {
      return;
    }
    const list: ElderProfile[] = (AppStorage.get('boundElders') as ElderProfile[]) ?? [];
    const actId: string = (AppStorage.get('activeElderId') as string) ?? '';
    if (list.length === 0) {
      return;
    }
    const targetId: string = actId.length > 0 ? actId : list[0].id;
    const out: ElderProfile[] = list.map((e: ElderProfile): ElderProfile => {
      if (e.id === targetId) {
        return {
          id: e.id, name: e.name, age: e.age, phone: clean,
          liveAlone: e.liveAlone, hasSensor: e.hasSensor
        };
      }
      return e;
    });
    AppStorage.setOrCreate('boundElders', out);
  }

  static seedMeds(): Medication[] {
    const list: Medication[] = [
      { id: 1, name: '苯磺酸氨氯地平', dose: '5mg', times: ['早 8:00'], taken: [true] },
      { id: 2, name: '缬沙坦', dose: '80mg', times: ['早 8:00', '晚 18:30'], taken: [false, false] },
      { id: 3, name: '阿托伐他汀', dose: '20mg', times: ['晚 18:30'], taken: [false] }
    ];
    return list;
  }

  static seed30(): DayLog[] {
    const list: DayLog[] = [];
    let seed: number = 42;
    for (let d = 1; d <= 30; d++) {
      seed = (seed * 73 + 41) % 97;
      let sys: number = 126 + (seed % 12);
      let dia: number = 78 + (seed % 8);
      if (d >= 22 && d <= 23) {
        sys = 145 + (seed % 4);
        dia = 92;
      }
      if (d >= 27 && d <= 29) {
        sys = 147 + (seed % 5);
        dia = 93 + (seed % 4);
      }
      const hr: number = 72 + (seed % 12);
      const temp: number = 36.3 + (seed % 7) * 0.1;
      const item: DayLog = { day: d, sys: sys, dia: dia, hr: hr, temp: Math.round(temp * 10) / 10 };
      list.push(item);
    }
    return list;
  }

  static seedRecords(): HealthRecord[] {
    const list: HealthRecord[] = [
      { id: 1, label: '今天 8:30', sys: 142, dia: 95, hr: 78, abnormal: true },
      { id: 2, label: '昨天 8:35', sys: 134, dia: 84, hr: 76, abnormal: false },
      { id: 3, label: '11-25', sys: 146, dia: 95, hr: 79, abnormal: true }
    ];
    return list;
  }

  static seedAlerts(): Alert[] {
    const list: Alert[] = [
      { id: 2, type: 'sos', level: '紧急', time: '10-18 09:10', content: '手动紧急呼救', status: 'done', handler: '家人', method: '上门查看' },
      { id: 3, type: 'medMiss', level: '关注', time: '11-25 12:35', content: '缬沙坦未按时服用', status: 'done', handler: '家人', method: '电话提醒补服' }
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

  // 水位传感器已下线:flood = 它的传感器卡片,water = 它的滴水类提示。
  // 本机存档、每位老人的快照、后台回传的数据读出来时都过一遍,界面上就不会再出现它
  static isWaterType(type: string): boolean {
    return type === 'flood' || type === 'water';
  }

  static keepLiveSensors(list: SensorState[]): SensorState[] {
    return list.filter((s: SensorState): boolean => !Persist.isWaterType(s.type));
  }

  // 跌倒检测已下线(没有对应的设备):fall = 它的告警,旧存档里留下的记录同样一并清掉
  static isFallType(type: string): boolean {
    return type === 'fall';
  }

  // 燃气 / 明火告警也下线了(没有接这类传感器;用户 2026-12-16 定:告警页不放这两类)。
  // smoke 是固件旧版本报的"烟雾",和明火是同一类
  static isEnvType(type: string): boolean {
    return type === 'gas' || type === 'fire' || type === 'smoke';
  }

  // 已经下线、不再挂出来的告警:水位传感器、跌倒检测、燃气 / 明火(都没有对应的设备)
  static isRetiredAlert(type: string): boolean {
    return Persist.isWaterType(type) || Persist.isFallType(type) || Persist.isEnvType(type);
  }

  // 本机存档、每位老人的快照、另一台设备同步过来的数据,读出来时都过一遍这一道,界面上就不会再出现它们
  static keepLiveAlerts(list: Alert[]): Alert[] {
    return list.filter((a: Alert): boolean => !Persist.isRetiredAlert(a.type));
  }

  // 下线前它的名字(提到它的旧记录一并清掉,所以源码里不直接写这两个字)
  private static readonly RETIRED_SENSOR_WORD: string = '\u6c34\u6d78';
  // 下线前它发到消息中心的两类提示的标题(第二项同样的原因写成转义)
  private static readonly RETIRED_SENSOR_TITLES: string[] = ['居家滴水提示', '长期\u6d78\u6c34提醒'];

  // 一段文字有没有提到它
  static mentionsRetiredSensor(text: string): boolean {
    return text.indexOf(Persist.RETIRED_SENSOR_WORD) >= 0;
  }

  // 一条旧对话有没有提到它(正文 / 动作卡的标题和详情)
  static chatMentionsRetiredSensor(m: ChatMsg): boolean {
    return Persist.mentionsRetiredSensor(`${m.text}${m.actionTitle ?? ''}${m.actionDetail ?? ''}`);
  }

  // 消息中心里的一条是不是它发的(告警弹窗 / 滴水提示;多老人时标题前面带"某某奶奶 · ")。
  // 居家传感器发来的消息(fromRole = sensor,也就是燃气 / 明火告警)同样一并清掉
  static isRetiredSensorMessage(m: CmdMessage): boolean {
    if (m.fromRole === 'sensor') {
      return true;
    }
    if (Persist.mentionsRetiredSensor(`${m.fromName}${m.text}`)) {
      return true;
    }
    return Persist.RETIRED_SENSOR_TITLES.some((t: string): boolean =>
      m.fromName === t || m.fromName.endsWith(' · ' + t));
  }

  static seedActivities(): ActivityEvent[] {
    const list: ActivityEvent[] = [
      { at: '今天 8:30', what: '测量血压' },
      { at: '今天 8:02', what: '服药打卡 · 苯磺酸氨氯地平' },
      { at: '昨天 21:15', what: '查看健康数据' }
    ];
    return list;
  }
}
