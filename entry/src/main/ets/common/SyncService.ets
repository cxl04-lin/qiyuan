// 跨设备同步服务:基于 MqttClient,走 MQTT 中转。
// MQTT 默认放在手机上:本机内嵌 broker(MqttBroker)监听 0.0.0.0:1883,本机客户端连 127.0.0.1;
// RK2206 开发板连上手机热点后连「网关:1883」就是它。设置里把 MQTT 地址改成别的 IP,
// 就改为连那台机器上的 broker(电脑的 mini_broker.py / 另一台手机),不再开本机的。
// 主题分工:
//   yian/sync    —— App 双端同步(告警/聊天/点对点消息)
//   yian/sensor  —— RK2206 板子上报的告警帧 / 遥测帧 / 消警回执(本机订阅)
//   yian/control —— App 发往板子的消警指令(板子订阅;broker 据此判断板子在不在)
// 关键设计:
//   · 消息发送时本地双写一份(按 toRole 归档),不依赖 MQTT 回环——
//     这样同一台设备切角色也能看到对方发来的消息。
//   · 去重统一用 SyncEvent.id(seen 集合),不再用 content+time 拼接。
//   · 过滤改为"发送角色 === 当前角色"才跳过,同设备不同角色照常接收。
import { MqttClient } from './MqttClient';
import { MqttBroker } from './MqttBroker';
import { ServerConfig } from './ServerConfig';
import { Alert, ChatMsg, CmdMessage, Contact, ElderProfile, GuardSettings, SensorState } from './Model';
import { FormSync } from './FormSync';
import { Notice } from './Notice';
import { Presence } from './Presence';
import { PeerDiscovery } from './PeerDiscovery';

export interface SyncEvent {
  id: string;
  from: string;
  role: string;   // 发送方角色 elder/family
  type: string;   // alert / chat / message / contacts / alert_done / guard
  ts: number;
  payload: string;
  elderId?: string;   // 发送方当时说的是哪位老人(对面绑了几位老人时靠它分清;旧版 App 没有这一项)
}

export class SyncService {
  static readonly TOPIC_SYNC: string = 'yian/sync';
  static readonly TOPIC_SENSOR: string = 'yian/sensor';
  static readonly TOPIC_CONTROL: string = 'yian/control';

  private static client: MqttClient | null = null;
  private static deviceId: string = '';
  private static broker: string = ServerConfig.LOCAL_BROKER;
  private static port: number = 1883;
  private static started: boolean = false;
  private static seen: Set<string> = new Set<string>();
  // 遥测帧里燃气 / 火情"是不是异常"的上一次取值:靠它认出"变成异常"的那一拍(见 trackEnv)
  private static envAbnormal: Map<string, boolean> = new Map<string, boolean>();
  // 燃气 / 火情各自已经出现过几段异常:一段结束(连续正常满 EPISODE_END_MS后再异常)+1
  private static envGen: Map<string, number> = new Map<string, number>();
  // 这一项这一段异常里最近一次远程消警的时刻(ms,以板子的回执为准)。板子消警后 60 秒内无条件静默,
  // 到点危险还在才重新响 —— 那之前没有警可消(见 boardAlarming)。危险解除时清掉
  private static envAckAt: Map<string, number> = new Map<string, number>();
  // 消警静默窗:固件 ACK_WINDOW_TICKS = 120 拍 = 60 秒,加 2 秒余量(遥测一秒一帧)
  static readonly ACK_QUIET_MS: number = 62000;
  // 一段异常什么时候结束:连续正常满这么久,之后再异常才算新的一段(见 envGenOf)
  static EPISODE_END_MS: number = 3000;
  // 这一项"第一次报警"那条、和"仍未恢复"那条,分别是哪一段异常里发过的(段号);同一段里不重发
  private static envFirstGen: Map<string, number> = new Map<string, number>();
  private static envSevereGen: Map<string, number> = new Map<string, number>();
  // 这一项最近一次看到"正常"的时刻(ms):用来判断两段异常之间是不是真的正常过
  private static envNormalSince: Map<string, number> = new Map<string, number>();

  static init(broker?: string): void {
    if (SyncService.started) {
      return;
    }
    SyncService.started = true;
    let id: string = (AppStorage.get('deviceId') as string) ?? '';
    if (id.length === 0) {
      id = 'dev_' + Math.floor(Math.random() * 100000) + '_' + Date.now().toString();
      // 必须用 setOrCreate:AppStorage.set 对没创建过的键会静默失败(以前 deviceId 就是这么一直传成空串的)
      AppStorage.setOrCreate('deviceId', id);
    }
    SyncService.deviceId = id;
    // 显式传入的 MQTT 地址优先(联调用);没传就用设置里的,默认本机托管 broker
    const explicit: string = (broker ?? '').trim();
    if (explicit.length > 0) {
      ServerConfig.setMqttHost(explicit);
    }
    AppStorage.setOrCreate('popupMessage', '');
    AppStorage.setOrCreate('messages', new Array<CmdMessage>());
    AppStorage.setOrCreate('mqttConnected', false);
    AppStorage.setOrCreate('boardOnline', false);
    AppStorage.setOrCreate('boardAlarmMask', 0);
    AppStorage.setOrCreate('boardAddress', '');
    AppStorage.setOrCreate('hotspotIp', '');
    AppStorage.setOrCreate('brokerState', 'off');
    AppStorage.setOrCreate('brokerError', '');
    // 设备在线状态(心跳)和两台手机自动发现要往中转发报文 / 要重连:这里把入口登记给它们
    Presence.setPublisher((topic: string, payload: string): void => {
      SyncService.publishRaw(topic, payload);
    });
    PeerDiscovery.setReconnect((): void => {
      SyncService.reconnect();
    });
    SyncService.openClient();
  }

  // 现场改了 MQTT 地址后按新配置重连(无需重启或重编 App)
  static reconnect(): void {
    if (!SyncService.started) {
      SyncService.init();
      return;
    }
    SyncService.openClient();
  }

  // 按当前设置建连:本机托管 = 先让内嵌 broker 监听起来,本机客户端再连 127.0.0.1;
  // 否则连指定 IP 上的 broker(电脑 / 另一台手机),本机的不开
  private static openClient(): void {
    SyncService.closeClient();
    const host: string = ServerConfig.getMqttHost();
    AppStorage.setOrCreate('mqttBroker', host);
    AppStorage.setOrCreate('mqttConnected', false);
    AppStorage.setOrCreate('boardOnline', false);
    if (ServerConfig.isMqttLocal()) {
      MqttBroker.start(SyncService.deviceId, SyncService.TOPIC_CONTROL,
        (ok: boolean): void => {
          // 监听没起来(1883 被占,比如 hdc 还转着 1883)也照连 127.0.0.1:错误留在 brokerError 里,
          // 界面上"设备离线"照常显示,不至于卡死
          SyncService.connectTo(host);
        });
      return;
    }
    MqttBroker.stop();
    SyncService.connectTo(host);
  }

  private static connectTo(host: string): void {
    SyncService.broker = host;
    SyncService.client = new MqttClient(host, SyncService.port, SyncService.deviceId,
      (topic: string, payload: string): void => { SyncService.onMessage(topic, payload); },
      (connected: boolean): void => {
        AppStorage.setOrCreate('mqttConnected', connected);
        // 在线状态和自动发现跟着连接走:连上就开始报心跳,断开就把自己看到的"在线"清掉
        Presence.onLink(connected);
        PeerDiscovery.onLink(connected);
        // 连的是别处的 broker 时看不到板子在不在,只能按"连没连上"说
        if (!ServerConfig.isMqttLocal()) {
          AppStorage.setOrCreate('boardOnline', connected);
        }
      });
    SyncService.client.connect();
    SyncService.client.subscribe(SyncService.TOPIC_SYNC);
    SyncService.client.subscribe(SyncService.TOPIC_SENSOR);
    SyncService.client.subscribe(Presence.TOPIC);
  }

  private static closeClient(): void {
    if (SyncService.client !== null) {
      SyncService.client.disconnect();
      SyncService.client = null;
    }
  }

  static isConnected(): boolean {
    return SyncService.client !== null && SyncService.client.isConnected();
  }

  // 传感器链路通不通(发消警指令前用它判断):本机托管 = broker 上真有板子接着;
  // 连别处 broker 时 = 已连上那个 broker
  static boardOnline(): boolean {
    return SyncService.isConnected() && (((AppStorage.get('boardOnline') as boolean) ?? false));
  }

  static getBroker(): string {
    return SyncService.broker;
  }

  static getDeviceId(): string {
    return SyncService.deviceId;
  }

  static currentRole(): string {
    return (AppStorage.get('role') as string) ?? 'elder';
  }

  static otherRole(): string {
    return SyncService.currentRole() === 'elder' ? 'family' : 'elder';
  }

  // 发送同步事件(告警/聊天/消息)
  static publish(type: string, payload: string): void {
    if (SyncService.client === null || !SyncService.client.isConnected()) {
      return;
    }
    SyncService.client.publish(SyncService.TOPIC_SYNC, JSON.stringify(SyncService.makeEvent(type, payload)));
  }

  // 往任意主题发一段现成的报文(设备心跳用;本机客户端连着才发得出去)
  static publishRaw(topic: string, payload: string): void {
    if (SyncService.client === null || !SyncService.client.isConnected()) {
      return;
    }
    SyncService.client.publish(topic, payload);
  }

  private static makeEvent(type: string, payload: string): SyncEvent {
    return {
      id: SyncService.deviceId + '_' + Date.now().toString() + '_' + Math.floor(Math.random() * 1000).toString(),
      from: SyncService.deviceId,
      role: SyncService.currentRole(),
      type: type,
      ts: Date.now(),
      payload: payload,
      elderId: SyncService.activeElderId()
    };
  }

  // 这台手机当前查看的老人编号(同步事件带上它,对面才分得清说的是哪位老人;没有档案时是空的)
  private static activeElderId(): string {
    const id: string = (AppStorage.get('activeElderId') as string) ?? '';
    if (id.length > 0) {
      return id;
    }
    const list: ElderProfile[] = (AppStorage.get('boundElders') as ElderProfile[]) ?? [];
    return list.length > 0 ? list[0].id : '';
  }

  // 这条消息说的是不是当前查看的这位老人(没带老人编号的旧消息算)
  private static aboutActiveElder(msg: CmdMessage): boolean {
    return msg.elderId === undefined || msg.elderId.length === 0 ||
      msg.elderId === SyncService.activeElderId();
  }

  // 另一台设备发来的告警 / 助手对话:由数据层判断是不是别的老人的(是就记到那位老人的快照里,返回 true,
  // 这里就不再往当前这位老人的数据里记;见 Store.init 里的登记)
  private static alertHandler: ((elderId: string | undefined, a: Alert) => boolean) | null = null;
  private static chatHandler: ((elderId: string | undefined, m: ChatMsg) => boolean) | null = null;

  static setAlertHandler(h: ((elderId: string | undefined, a: Alert) => boolean) | null): void {
    SyncService.alertHandler = h;
  }

  static setChatHandler(h: ((elderId: string | undefined, m: ChatMsg) => boolean) | null): void {
    SyncService.chatHandler = h;
  }

  // 点对点消息:本地按 toRole 双写 + MQTT 转发
  static sendMessage(msg: CmdMessage): void {
    SyncService.saveLocal(msg);
    SyncService.publish('message', JSON.stringify(msg));
  }

  // 本地归档:不管 MQTT 通不通,发送方和接收方(同设备切角色)都能看到
  static saveLocal(msg: CmdMessage): void {
    const list: CmdMessage[] = (AppStorage.get('messages') as CmdMessage[]) ?? [];
    if (list.some((m: CmdMessage): boolean => m.id === msg.id)) {
      return;
    }
    AppStorage.set('messages', [msg].concat(list));
  }

  // 弹窗提醒:只在目标角色端触发(若上次值相同先置空再写入,保证 @Watch 必触发)
  static notify(msg: CmdMessage): void {
    const raw: string = JSON.stringify(msg);
    if ((AppStorage.get('popupMessage') as string) === raw) {
      AppStorage.setOrCreate('popupMessage', '');
    }
    AppStorage.setOrCreate('popupMessage', raw);
  }

  // 远程消警(对齐 RK2206 v3.27):带 type 逐项消警,不带 type 发送 {"cmd":"ack"} 一键全消。
  // 返回是否真的发出去了:开发板没在报警、或板子没接在本机 broker 上,都不发(原因见 ackBlocked)
  static ackAlarm(type?: string): boolean {
    const clean: string = (type ?? '').trim();
    if (SyncService.ackBlocked(clean) !== '') {
      return false;
    }
    if (SyncService.client === null || !SyncService.client.isConnected()) {
      return false;
    }
    const cmd: string = clean.length > 0 ? ('{"cmd":"ack","type":"' + clean + '"}') : '{"cmd":"ack"}';
    SyncService.client.publish(SyncService.TOPIC_CONTROL, cmd);
    return true;
  }

  // 往 yian/control 发一条现成的指令(本机客户端连着才发得出去)
  static sendControl(cmd: string): boolean {
    if (SyncService.client === null || !SyncService.client.isConnected()) {
      return false;
    }
    SyncService.client.publish(SyncService.TOPIC_CONTROL, cmd);
    return true;
  }

  // 开发板此刻是不是正在报这一项(type = 'gas' / 'fire';'' = 任意一项)。
  // 用户 2026-12-06 定:远程消警是"开发板报警了,远程选择消不消" —— 没有报警就不能发指令。
  // App 看不到板子上的蜂鸣器,只能照板子的规矩推(固件 yian_security.h"消警观察窗"):
  //   · 最新状态是异常(告警帧 / 遥测 / 回执里带的燃气、火情状态,见 markEnv):危险在,板子要么正在响,
  //     要么刚被消过警在静默;
  //   · 不在"刚消过警的 60 秒静默窗"里:回执之后板子 60 秒无条件静默,到点危险还在才重新响。
  // 两条都满足 = 正在报警。危险解除 = 这一轮结束;危险还在、静默窗过了 = 板子重新响起来了。
  // 不用"有没有待处理的告警"来判断:家人在告警中心把告警记成已处理时板子可能还在响,消警入口不能跟着没了
  static boardAlarming(type: string = ''): boolean {
    const now: number = Date.now();
    const types: string[] = type.length > 0 ? [type] : ['gas', 'fire'];
    for (const t of types) {
      const ackAt: number | undefined = SyncService.envAckAt.get(t);
      if (SyncService.envAbnormal.get(t) === true && (ackAt === undefined || now - ackAt >= SyncService.ACK_QUIET_MS)) {
        return true;
      }
    }
    return false;
  }

  // 现在为什么不能远程消警('' = 可以发)。界面按它提示,ackAlarm 也按它把关
  static ackBlocked(type: string = ''): string {
    if (!SyncService.boardAlarming(type)) {
      return '环境正常，无需消警';
    }
    if (!SyncService.boardOnline()) {
      return '居家设备暂未接入，消警指令未发出';
    }
    return '';
  }

  // 界面用的"板子正在报哪几项"位图(1 = 燃气,2 = 明火):环境状态变了、收到回执、静默窗到点,这三处会变
  private static refreshBoardAlarm(): void {
    let mask: number = 0;
    if (SyncService.boardAlarming('gas')) {
      mask |= 1;
    }
    if (SyncService.boardAlarming('fire')) {
      mask |= 2;
    }
    AppStorage.setOrCreate('boardAlarmMask', mask);
  }

  // 静默窗到点、危险还在时板子会重新响:到那一刻刷一次位图,界面的消警入口跟着恢复
  private static armAlarmTick(): void {
    setTimeout((): void => {
      SyncService.refreshBoardAlarm();
    }, SyncService.ACK_QUIET_MS + 1000);
  }

  // ---------- 两台真机(老人手机 + 家人手机):家人端这边的改动要传到老人端 ----------
  // 单台手机上两个角色共用一份数据,这些事件会按"发送角色 = 当前角色"被跳过,不影响原逻辑
  // 由数据层登记的处理函数(避免 SyncService 反向依赖 Store)
  private static contactsHandler: ((list: Contact[]) => void) | null = null;
  private static alertDoneHandler: ((a: Alert) => void) | null = null;

  static setContactsHandler(h: ((list: Contact[]) => void) | null): void {
    SyncService.contactsHandler = h;
  }

  static setAlertDoneHandler(h: ((a: Alert) => void) | null): void {
    SyncService.alertDoneHandler = h;
  }

  // 家人手机上改了紧急联系人:整份发给老人手机(号码是家人端填的,拨号却在老人手机上)
  static publishContacts(list: Contact[]): void {
    SyncService.publish('contacts', JSON.stringify(list));
  }

  // 家人手机上处理了一条告警:把处理后的那条告警整条发给老人手机
  // (传感器告警在两台手机上是各自生成的,编号可能不同,所以带上类型/时间/内容用来对上)
  static publishAlertDone(a: Alert): void {
    SyncService.publish('alert_done', JSON.stringify(a));
  }

  private static guardHandler: ((s: GuardSettings) => void) | null = null;

  static setGuardHandler(h: ((s: GuardSettings) => void) | null): void {
    SyncService.guardHandler = h;
  }

  // 这台手机上改了守护设置(血压判定标准):整份发给另一台
  static publishGuardSettings(s: GuardSettings): void {
    SyncService.publish('guard', JSON.stringify(s));
  }

  // 老人端收到用药提醒时要做的语音播报(由数据层登记)。放在这里而不是页面上:
  // App 停在登录页 / 角色选择页时没有老人端主页面接这条消息,但语音照样要响
  private static reminderVoiceHandler: ((text: string) => void) | null = null;

  static setReminderVoiceHandler(h: ((text: string) => void) | null): void {
    SyncService.reminderVoiceHandler = h;
  }

  // ---------- 私有 ----------
  private static onMessage(topic: string, payload: string): void {
    if (topic === SyncService.TOPIC_SYNC) {
      let ev: SyncEvent;
      try {
        ev = JSON.parse(payload) as SyncEvent;
      } catch (e) {
        return;
      }
      // 去重只看事件 id;普通消息按角色过滤(老人↔家人),但周报分享(kind=report)允许其他家人设备跨账号接收
      if (SyncService.seen.has(ev.id)) {
        return;
      }
      const isReportMsg: boolean = ev.type === 'message' && ev.payload.indexOf('"kind":"report"') >= 0;
      if (isReportMsg) {
        if (ev.from === SyncService.deviceId) {
          return;
        }
      } else if (ev.role === SyncService.currentRole()) {
        return;
      }
      SyncService.seen.add(ev.id);
      SyncService.applyEvent(ev);
    } else if (topic === SyncService.TOPIC_SENSOR) {
      try {
        const obj: Object = JSON.parse(payload) as Object;
        SyncService.applySensor(obj);
      } catch (e) {
        // 忽略非法报文
      }
    } else if (topic === Presence.TOPIC) {
      // 另一台手机的心跳:只用来算对方在不在线,不进消息中心
      Presence.onMessage(payload);
    }
  }

  private static applyEvent(ev: SyncEvent): void {
    if (ev.type === 'contacts') {
      // 家人端改了紧急联系人:老人端整份换掉
      let list: Contact[];
      try {
        list = JSON.parse(ev.payload) as Contact[];
      } catch (e) {
        return;
      }
      if (SyncService.contactsHandler !== null) {
        SyncService.contactsHandler(list);
      }
    } else if (ev.type === 'alert_done') {
      // 家人端处理了一条告警:老人端把同一条标成已处理
      let done: Alert;
      try {
        done = JSON.parse(ev.payload) as Alert;
      } catch (e) {
        return;
      }
      if (SyncService.alertDoneHandler !== null) {
        SyncService.alertDoneHandler(done);
      }
    } else if (ev.type === 'guard') {
      // 另一台手机改了守护设置:本机跟着改
      let s: GuardSettings;
      try {
        s = JSON.parse(ev.payload) as GuardSettings;
      } catch (e) {
        return;
      }
      if (SyncService.guardHandler !== null) {
        SyncService.guardHandler(s);
      }
    } else if (ev.type === 'alert') {
      let a: Alert;
      try {
        a = JSON.parse(ev.payload) as Alert;
      } catch (e) {
        return;
      }
      // 另一台设备可能还是旧版 App:已下线的传感器告警(水位 / 跌倒 / 燃气 / 明火)不采用
      if (a.type === 'water' || a.type === 'flood' || a.type === 'fall' ||
        a.type === 'gas' || a.type === 'fire' || a.type === 'smoke') {
        return;
      }
      // 说的是另一位老人(家人端正看着李爷爷,老人手机上传来的是张奶奶的告警):记到那位老人自己的快照里,
      // 不往当前这位老人的告警里塞
      if (SyncService.alertHandler !== null && SyncService.alertHandler(ev.elderId, a)) {
        return;
      }
      const alerts: Alert[] = (AppStorage.get('alerts') as Alert[]) ?? [];
      AppStorage.set('alerts', [a].concat(alerts));
    } else if (ev.type === 'chat') {
      let m: ChatMsg;
      try {
        m = JSON.parse(ev.payload) as ChatMsg;
      } catch (e) {
        return;
      }
      // 同上:另一位老人的对话记到那位老人的快照里
      if (SyncService.chatHandler !== null && SyncService.chatHandler(ev.elderId, m)) {
        return;
      }
      const chats: ChatMsg[] = (AppStorage.get('chats') as ChatMsg[]) ?? [];
      AppStorage.set('chats', chats.concat([m]));
    } else if (ev.type === 'message') {
      let msg: CmdMessage;
      try {
        msg = JSON.parse(ev.payload) as CmdMessage;
      } catch (e) {
        return;
      }
      // 这条消息说的是哪位老人:消息自己带了就用它的,没带(对面的 App 是旧版)用这条同步事件带的
      if ((msg.elderId === undefined || msg.elderId.length === 0) && ev.elderId !== undefined) {
        msg.elderId = ev.elderId;
      }
      // 跨设备收到的家人周报:仅当发给当前家人(或同老人未指定收件人)时才标记"收到"并弹窗
      if (msg.kind === 'report') {
        const myName: string = ((AppStorage.get('familyName') as string) ?? '').trim();
        const toPrefix: number = msg.text.indexOf('分享给 ');
        const toEnd: number = msg.text.indexOf('】');
        const toPart: string = (toPrefix >= 0 && toEnd > toPrefix) ? msg.text.substring(toPrefix + 4, toEnd) : '';
        if (myName.length > 0 && toPart.length > 0 && toPart.indexOf(myName) < 0) {
          return;
        }
        if (msg.fromRole === SyncService.currentRole()) {
          msg = {
            id: msg.id, kind: msg.kind, fromRole: 'other_family', toRole: msg.toRole,
            fromName: msg.fromName, text: msg.text, time: msg.time, read: false, status: msg.status,
            elderId: msg.elderId
          };
        }
      }
      SyncService.saveLocal(msg);
      if (msg.toRole === SyncService.currentRole()) {
        // ai 消息也写进 chats,让对方 AI 助手页能看到这次问答记录
        if (msg.kind === 'ai') {
          SyncService.applyAiChat(msg);
        } else {
          // 老人端的用药提醒:语音在这里就响,不依赖哪个页面接住这条消息
          // (App 停在登录页 / 角色选择页时没有老人端主页面,提醒照样要喊出来;页面横幅照常由主页面弹)
          const speak: ((text: string) => void) | null = SyncService.reminderVoiceHandler;
          if (msg.kind === 'reminder' && msg.toRole === 'elder' && speak !== null) {
            speak(msg.text);
          }
          // 家人端正看着另一位老人时,那位老人的吃药打卡 / 提醒只留档、不弹横幅(切过去时在消息中心里能看到);
          // 紧急呼救和来电不分是哪位老人的,照弹
          if (msg.kind === 'sos' || msg.kind === 'call' || SyncService.aboutActiveElder(msg)) {
            SyncService.notify(msg);
          }
        }
      }
    }
  }

  // 把 ai 消息里的问答拆成两条 ChatMsg 追加到 chats(去重靠文本)。说的是另一位老人的问答不记到当前这位的对话里
  private static applyAiChat(msg: CmdMessage): void {
    if (!SyncService.aboutActiveElder(msg)) {
      return;
    }
    const marker: string = '\n答:';
    const at: number = msg.text.indexOf(marker);
    if (at < 0) {
      return;
    }
    const question: string = msg.text.substring(3, at);   // 去掉前缀"问:"
    const answer: string = msg.text.substring(at + marker.length);
    const chats: ChatMsg[] = (AppStorage.get('chats') as ChatMsg[]) ?? [];
    const dup: boolean = chats.some((c: ChatMsg): boolean => c.text === question);
    if (dup) {
      return;
    }
    const mine: ChatMsg = { role: 'me', text: question };
    const bot: ChatMsg = { role: 'bot', text: answer };
    AppStorage.set('chats', chats.concat([mine, bot]));
  }

  private static applySensor(obj: Object): void {
    const o: sensorMsg = obj as sensorMsg;
    // RK2206 v3.26 平时每秒发遥测帧(type:"env"),同步燃气/明火状态
    if (o.type === 'env') {
      SyncService.applyEnv(o);
      return;
    }
    // 只认燃气和明火;板子若还报水位(type:"water"),这一项 App 已经下线,不采用
    if (o.type !== 'gas' && o.type !== 'fire') {
      return;
    }
    const alertType: string = o.type;

    if (o.state === 0) {
      // 传感器恢复正常;若带 ack:1 说明是板子消警回执,把该类型待处理告警自动结案。
      // 固件 v3.60 起回执里带燃气 / 火情此刻的真实状态(消的这一项静音了,另一项可能还在报警):
      // 有就照实刷卡片,没带(老固件)才把这一项写成"正常"。
      // 帧里带的状态同时记进 trackEnv 的"上一次取值":回执如果比第一条异常遥测先到(用户报警一出来
      // 就点了消警),不记的话紧接着的遥测会被当成"刚变成异常",把刚结案的告警又挂出来
      if (o.gas !== undefined || o.fire !== undefined) {
        if (o.gas !== undefined) {
          SyncService.updateSensor('gas', o.gas);
          SyncService.markEnv('gas', o.gas === '异常');
        }
        if (o.fire !== undefined) {
          SyncService.updateSensor('fire', o.fire);
          SyncService.markEnv('fire', o.fire === '异常');
        }
      } else {
        SyncService.updateSensor(alertType, '正常');
        SyncService.markEnv(alertType, false);
      }
      if (o.ack === 1) {
        SyncService.closeAlert(alertType);
      }
      return;
    }
    if (o.state !== 1) {
      return;
    }

    // 告警中(第一次报警 / 严重报警):同步传感器状态,让家人端/老人端"居家环境"卡片显示异常,并挂告警
    SyncService.updateSensor(alertType, '异常');
    SyncService.markEnv(alertType, true);
    // severe = 1:板子响过三轮以上没人处理,转成"先不响"时补发的第二条告警帧(固件 yian_security.h"消警观察窗")
    SyncService.raiseSensorAlert(alertType, o.severe === 1);
  }

  // RK2206 遥测帧:按秒同步燃气/明火状态;另外盯着它"变成异常"的那一拍(漏收告警帧的兜底,见 trackEnv)
  private static applyEnv(o: sensorMsg): void {
    AppStorage.setOrCreate('envPpm', o.ppm ?? 0);
    AppStorage.setOrCreate('envTemp', o.temp ?? 0);
    AppStorage.setOrCreate('envStatus', o.status ?? '正常');
    SyncService.updateSensor('gas', o.gas ?? '正常');
    SyncService.updateSensor('fire', o.fire ?? '正常');
    SyncService.trackEnv('gas', o.gas === '异常');
    SyncService.trackEnv('fire', o.fire === '异常');
  }

  // 盯遥测里某一项(燃气 / 火情)的异常状态。遥测只管刷新"居家环境监测"的显示,不动告警,也绝不替用户结案;
  // 唯一的例外是兜底:这一段异常里第一条告警还没挂过(板子的第一条告警帧没送到 —— 板子先报警、
  // App 后打开,或本机 broker 刚重启),照遥测补挂那一条。其余情况遥测一律不发消息(用户 2026-12-06 定)
  private static trackEnv(type: string, abnormal: boolean): void {
    const prev: boolean | undefined = SyncService.envAbnormal.get(type);
    SyncService.markEnv(type, abnormal);
    if (abnormal && prev !== true) {
      SyncService.raiseSensorAlert(type, false);
    }
  }

  // 只更新"上一次取值"和段号,不补报:告警帧 / 回执 / 恢复帧里自带的状态走这里。
  // 回到"正常" = 这一轮结束,之前那次消警的记录一起清掉;新冒出来的一段异常同理,不继承上一段的消警记录。
  // "一段异常"什么时候结束:连续正常满 EPISODE_END_MS 才算(段号在下一次异常时才 +1,见 envGenOf)——
  // 中间只正常了一两秒又异常的,算同一段(读数在临界值附近抖动、或两块板子同时上报打架都是这样),
  // 不然每跳一下就是"新的一段",一秒挂一条告警
  private static markEnv(type: string, abnormal: boolean): void {
    const prev: boolean | undefined = SyncService.envAbnormal.get(type);
    if (abnormal) {
      SyncService.envGenOf(type);
      SyncService.envNormalSince.delete(type);
    }
    SyncService.envAbnormal.set(type, abnormal);
    if (!abnormal) {
      SyncService.envAckAt.delete(type);
      if (prev !== false) {
        SyncService.envNormalSince.set(type, Date.now());
      }
    } else if (prev !== true) {
      SyncService.envAckAt.delete(type);
    }
    SyncService.refreshBoardAlarm();
  }

  // 这一项现在是第几段异常:上一段结束后(连续正常满 EPISODE_END_MS)再异常,段号才 +1
  private static envGenOf(type: string): number {
    const since: number | undefined = SyncService.envNormalSince.get(type);
    if (since !== undefined && Date.now() - since >= SyncService.EPISODE_END_MS) {
      SyncService.envGen.set(type, (SyncService.envGen.get(type) ?? 0) + 1);
    }
    return SyncService.envGen.get(type) ?? 0;
  }

  // 挂一条传感器告警(燃气 / 明火):告警中心 + 顶部横幅 + 系统通知。
  // 一段异常里最多两条(用户 2026-12-06 定,和板子固件"消警观察窗"的口径一致):
  //   ① 第一次报警(severe = false);
  //   ② 响了 3 分钟、或按键消警满 3 次,环境还是异常(severe = true)—— 板子这时补发第二条告警帧。
  // 这两条发过就不再发了:之后环境怎么变都只在"居家环境监测"里照遥测刷新,不再弹、不再发消息。
  // 去重按段号记:上一段留下的旧告警还没处理,不影响新的一段照样挂出来、照样弹窗
  // (以前只看"同类有没有待处理的",旧告警会把新报警整个挡住,板子再报 App 上什么都不动)。
  // 文案只说现象,不带设备型号之类的字眼(用户 2026-12-06 定)。返回是否真的挂了新告警。
  // 现在燃气 / 明火告警已经下线(没有接这类传感器,用户 2026-12-16 定:告警页不放这两类):
  // 即使还有设备发来报警帧,这里也不再挂告警、不再弹窗,下面的逻辑留作以后重新接入时的参考
  private static raiseSensorAlert(type: string, severe: boolean = false): boolean {
    if (type === 'gas' || type === 'fire') {
      return false;
    }
    const gen: number = SyncService.envGenOf(type);
    const firstGen: number | undefined = SyncService.envFirstGen.get(type);
    const severeGen: number | undefined = SyncService.envSevereGen.get(type);
    if (severe) {
      if (severeGen === gen) {
        return false;
      }
    } else if (firstGen === gen || severeGen === gen) {
      return false;
    }
    const label: string = (type === 'gas') ? '燃气泄漏' : '发现明火';
    const content: string = severe ? (label + ' · 仍未恢复，请尽快处理') : label;
    const alerts: Alert[] = (AppStorage.get('alerts') as Alert[]) ?? [];
    const maxId: number = alerts.length > 0 ? Math.max(...alerts.map((a: Alert): number => a.id)) : 0;
    const item: Alert = {
      id: maxId + 1, type: type,
      level: '紧急', time: SyncService.nowFull(),
      content: content,
      status: 'pending', handler: '', method: ''
    };
    AppStorage.set('alerts', [item].concat(alerts));
    if (severe) {
      SyncService.envSevereGen.set(type, gen);
    } else {
      SyncService.envFirstGen.set(type, gen);
    }
    // 立即向当前设备(手机/平板、老人端/家人端)弹窗 + 系统通知栏强提醒
    SyncService.notifyEnvAlert(label, content, true, severe);
    return true;
  }

  // 居家告警记在谁名下(多老人绑定时弹窗标题带上老人姓名,避免看老人B时漏掉老人A报警)。
  // 现在所有老人都绑定了 RK2206 传感设备,传感器状态和告警都记在"当前查看的老人"名下,标题也跟着这位老人;
  // 旧存档里只有部分老人绑了传感时,仍按绑了传感的那位标注
  private static sensorOwner(): ElderProfile | null {
    const list: ElderProfile[] = (AppStorage.get('boundElders') as ElderProfile[]) ?? [];
    const actId: string = (AppStorage.get('activeElderId') as string) ?? '';
    for (const e of list) {
      if (e.hasSensor && e.id === actId) {
        return e;
      }
    }
    for (const e of list) {
      if (e.hasSensor) {
        return e;
      }
    }
    return list.length > 0 ? list[0] : null;
  }

  // 将南向燃气/火情事件同步为当前设备的弹窗提醒 + 消息中心留档 + 系统通知栏
  private static notifyEnvAlert(title: string, content: string, urgent: boolean, severe: boolean = false): void {
    const curRole: string = SyncService.currentRole();
    const list: ElderProfile[] = (AppStorage.get('boundElders') as ElderProfile[]) ?? [];
    const owner: ElderProfile | null = SyncService.sensorOwner();
    const labelTitle: string = (list.length > 1 && owner !== null) ? `${owner.name} · ${title}` : title;
    const msg: CmdMessage = {
      id: 'env_' + Date.now().toString() + '_' + Math.floor(Math.random() * 1000).toString(),
      kind: urgent ? 'sos' : 'env',
      fromRole: 'sensor',
      toRole: curRole,
      fromName: labelTitle,
      text: content,
      time: SyncService.nowFull(),
      read: false,
      status: 'incoming',
      elderId: owner !== null ? owner.id : ''
    };
    SyncService.saveLocal(msg);
    SyncService.notify(msg);   // 主界面收到后弹页面顶部横幅,并写一条系统通知
    // 当前不在主界面时(没有页面接住上面那条消息)也要进系统通知中心:这里补发同一条,
    // 提醒中心会对短时间内内容相同的通知自动去重,不会出现两条
    Notice.systemNotify(`【颐养四季】${labelTitle}`, content, urgent ? 'sos' : 'env',
      severe ? '环境异常 · 已提醒多次' : (urgent ? '环境异常提醒' : '居家环境提示'));
  }

  // 更新居家环境传感器卡片状态(type 用 App 侧口径:gas/fire)
  private static updateSensor(type: string, status: string): void {
    const sensors: SensorState[] = (AppStorage.get('sensors') as SensorState[]) ?? [];
    let changed: boolean = false;
    const out: SensorState[] = sensors.map((s: SensorState): SensorState => {
      if (s.type === type) {
        if (s.status !== status) {
          changed = true;
        }
        return { type: s.type, label: s.label, status: status };
      }
      return s;
    });
    if (changed) {
      AppStorage.set('sensors', out);
      FormSync.pushAll();
    }
  }

  // 消警回执:板子确认后,把该类型的待处理告警自动结案。
  // 回执里这一项仍是"异常"(板子消了警、危险还在):记下这次消警的时刻 —— 板子从这一下起静默 60 秒,
  // 静默窗里"家中环境正在报警"不成立(见 boardAlarming)。
  // 回执里这一项是"正常"(一键消警时板子对没在报的那项也回一条):不记 —— 板子上这一项没有静默窗,
  // 记了的话它随后一分钟内真报起来,App 会当成"没有警可消",按钮是灰的而板子在响
  private static closeAlert(type: string): void {
    const alerts: Alert[] = (AppStorage.get('alerts') as Alert[]) ?? [];
    const out: Alert[] = alerts.map((a: Alert): Alert => {
      if (a.type === type && a.status === 'pending') {
        return { id: a.id, type: a.type, level: a.level, time: a.time,
          content: a.content, status: 'done', handler: '自动结案', method: '传感器恢复/板端确认' };
      }
      return a;
    });
    AppStorage.set('alerts', out);
    AppStorage.setOrCreate('lastSensorAckTs', Date.now());
    if (SyncService.envAbnormal.get(type) === true) {
      SyncService.envAckAt.set(type, Date.now());
      SyncService.armAlarmTick();
    } else {
      SyncService.envAckAt.delete(type);
    }
    SyncService.refreshBoardAlarm();
  }

  private static nowFull(): string {
    const d: Date = new Date();
    const mm: string = (d.getMonth() + 1).toString().padStart(2, '0');
    const dd: string = d.getDate().toString().padStart(2, '0');
    const hh: string = d.getHours().toString().padStart(2, '0');
    const mi: string = d.getMinutes().toString().padStart(2, '0');
    return mm + '-' + dd + ' ' + hh + ':' + mi;
  }
}

interface sensorMsg {
  type: string;
  state: number;
  ack?: number;
  severe?: number;     // 1 = 严重报警那条(响满 3 分钟、或按键消警满 3 次环境还异常)
  cause?: string;
  rounds?: number;
  secs?: number;
  ppm?: number;
  temp?: number;
  status?: string;
  gas?: string;
  fire?: string;       // 明火:"异常"/"正常"
}
