// 内嵌 MQTT 3.1.1 broker(按主题转发),基于 @kit.NetworkKit 的 TCP 服务端,无三方依赖。
// 行为与 server/mini_broker.py 一致(MQTT 放在手机上,电脑上那个脚本就不用起了):
//   监听 0.0.0.0:1883 —— 不能写死自己的 IP,手机当热点时网段由系统分配。
//   · RK2206 开发板连上手机热点后连「网关:1883」就是这里:发 yian/sensor、收 yian/control;
//   · 本机 SyncService 的 MqttClient 连 127.0.0.1:1883,和板子走同一个 broker;
//   · 第二台手机 / 电脑上的联调工具连「手机热点 IP:1883」即可接入。
// 支持:CONNECT/CONNACK、PUBLISH(按订阅转发;QoS1/2 只回 PUBACK/PUBREC/PUBCOMP,让标准客户端不重发)、
//       SUBSCRIBE/SUBACK(含 + / # 通配符)、UNSUBSCRIBE、PINGREQ/PINGRESP、DISCONNECT。
// 不支持:遗嘱、保留消息、QoS1/2 的真正投递保证 —— 和原 mini_broker.py 相同。
// 板子在不在,broker 最清楚:除本机客户端之外,有谁订阅了 yian/control,就是板子接上了(boardOnline)。
import { socket } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { MqttClient } from './MqttClient';

// 读一个 MQTT 字符串(2 字节长度 + 内容)的结果
class MqttText {
  text: string = '';
  next: number = 0;   // 读完后停在 body 的哪个下标;报文不完整时为 -1
}

// 一个已接入的客户端:板子 / 本机 App 客户端 / 联调工具
class BrokerSession {
  conn: socket.TCPSocketConnection;
  id: string = '';            // CONNECT 里的 clientId
  remote: string = '';        // 对端 "IP:端口"(还没问到之前是空串)
  keepAlive: number = 0;      // 对端 CONNECT 里声明的保活秒数
  subs: string[] = [];        // 订阅的主题过滤器
  acc: number[] = [];         // 收到的字节:TCP 会粘包 / 分包,攒够一个完整报文再解析
  outbox: ArrayBuffer[] = []; // 待发报文:同一连接上等上一包 send 完成再发下一包,保证顺序
  sending: boolean = false;
  alive: boolean = true;
  greeted: boolean = false;   // 收到 CONNECT 了吗(第一个报文必须是它)
  lastSeen: number = 0;       // 最近一次收到数据的时刻(ms):对端悄悄掉线(断电 / 走出热点)靠它清理

  constructor(conn: socket.TCPSocketConnection, now: number) {
    this.conn = conn;
    this.lastSeen = now;
  }
}

export class MqttBroker {
  static readonly PORT: number = 1883;
  // 单个报文上限(字节):超过按非法连接断开,免得一个坏连接把内存吃光
  static readonly MAX_PACKET: number = 64 * 1024;
  // 板子多久没发报文算掉线(毫秒):固件连着的时候每秒一帧遥测,见 sweep()
  static readonly BOARD_IDLE_MS: number = 12000;
  // 多久清理一次掉线的连接(毫秒)
  static readonly SWEEP_MS: number = 10000;

  private static server: socket.TCPSocketServer | null = null;
  private static sessions: BrokerSession[] = [];
  private static sweepTimer: number = -1;
  private static localId: string = '';      // 本机 App 客户端的 clientId:它不算"板子"
  private static boardTopic: string = '';   // 板子订阅的主题:除本机客户端外订阅了它的 = 板子
  private static running: boolean = false;
  private static lastError: string = '';
  private static nameSeq: number = 0;
  private static lastSweep: number = 0;      // 上一次清理的时刻:两次之间隔得太久 = App 被系统冻结过

  // 启动。监听起来后回调 ok = true;失败(多半是 1883 被占用)时 ok = false,原因见 getLastError()。
  // 重复调用无副作用:已经在监听就直接回调
  static start(localClientId: string, boardTopic: string, onReady: (ok: boolean) => void): void {
    MqttBroker.localId = localClientId;
    MqttBroker.boardTopic = boardTopic;
    if (MqttBroker.server !== null) {
      onReady(MqttBroker.running);
      return;
    }
    AppStorage.setOrCreate('brokerState', 'starting');
    const server: socket.TCPSocketServer = socket.constructTCPSocketServerInstance();
    MqttBroker.server = server;
    server.on('connect', (client: socket.TCPSocketConnection): void => {
      MqttBroker.onConnect(client);
    });
    server.on('error', (err: Error): void => {
      MqttBroker.log('server error ' + MqttBroker.errText(err));
    });
    server.listen({ address: '0.0.0.0', port: MqttBroker.PORT, family: 1 })
      .then((): void => {
        MqttBroker.running = true;
        MqttBroker.lastError = '';
        AppStorage.setOrCreate('brokerState', 'ok');
        AppStorage.setOrCreate('brokerError', '');
        if (MqttBroker.sweepTimer < 0) {
          MqttBroker.lastSweep = Date.now();
          MqttBroker.sweepTimer = setInterval((): void => {
            MqttBroker.sweep();
          }, MqttBroker.SWEEP_MS);
        }
        MqttBroker.log('listening on 0.0.0.0:' + MqttBroker.PORT.toString());
        onReady(true);
      })
      .catch((e: BusinessError): void => {
        MqttBroker.lastError = MqttBroker.errText(e);
        MqttBroker.server = null;
        MqttBroker.running = false;
        AppStorage.setOrCreate('brokerState', 'error');
        AppStorage.setOrCreate('brokerError', MqttBroker.lastError);
        MqttBroker.log('listen failed: ' + MqttBroker.lastError);
        onReady(false);
      });
  }

  // 停止:断开所有客户端并释放端口(改用别处的 broker 时调用)
  static stop(): void {
    if (MqttBroker.sweepTimer >= 0) {
      clearInterval(MqttBroker.sweepTimer);
      MqttBroker.sweepTimer = -1;
    }
    const server: socket.TCPSocketServer | null = MqttBroker.server;
    MqttBroker.server = null;
    MqttBroker.running = false;
    for (const s of MqttBroker.sessions.slice()) {
      MqttBroker.drop(s, 'broker stop');
    }
    if (server !== null) {
      try {
        server.off('connect');
        server.off('error');
        server.close().catch((): void => { /* 忽略 */ });
      } catch (e) {
        // 服务端已经不在了
      }
    }
    AppStorage.setOrCreate('brokerState', 'off');
    MqttBroker.refreshBoard();
  }

  static isRunning(): boolean {
    return MqttBroker.running;
  }

  static getLastError(): string {
    return MqttBroker.lastError;
  }

  // 当前接入的客户端数(含本机 App 客户端)
  static clientCount(): number {
    return MqttBroker.sessions.length;
  }

  // 板子接上了吗:除本机客户端外,有谁订阅了板子主题(yian/control)
  static boardOnline(): boolean {
    for (const s of MqttBroker.sessions) {
      if (MqttBroker.isBoard(s)) {
        return true;
      }
    }
    return false;
  }

  // ---------- 连接 ----------
  private static onConnect(client: socket.TCPSocketConnection): void {
    const s: BrokerSession = new BrokerSession(client, Date.now());
    MqttBroker.sessions.push(s);
    client.on('message', (info: socket.SocketMessageInfo): void => {
      MqttBroker.onData(s, info.message);
    });
    client.on('close', (): void => {
      MqttBroker.drop(s, 'closed by peer');
    });
    client.on('error', (err: Error): void => {
      MqttBroker.drop(s, 'error ' + MqttBroker.errText(err));
    });
    client.getRemoteAddress()
      .then((addr: socket.NetAddress): void => {
        const port: number = addr.port ?? 0;
        s.remote = `${addr.address}:${port.toString()}`;
        // 开发板那头连进来时,这条连接上的"本机地址"就是手机在热点里的 IP(固件自动连网关,这里只做显示)
        if (s.alive && !MqttBroker.isLoopback(addr.address)) {
          client.getLocalAddress()
            .then((mine: socket.NetAddress): void => {
              if (s.alive && mine.address.length > 0 && !MqttBroker.isLoopback(mine.address)) {
                AppStorage.setOrCreate('hotspotIp', mine.address);
              }
            })
            .catch((): void => { /* 拿不到不影响转发 */ });
        }
        MqttBroker.refreshBoard();
      })
      .catch((): void => {
        MqttBroker.refreshBoard();
      });
    MqttBroker.log('client connected, now ' + MqttBroker.sessions.length.toString());
  }

  // 断开一个客户端(已断则无操作),然后重算板子在不在线
  private static drop(s: BrokerSession, why: string): void {
    if (!s.alive) {
      return;
    }
    s.alive = false;
    s.outbox = [];
    const at: number = MqttBroker.sessions.indexOf(s);
    if (at >= 0) {
      MqttBroker.sessions.splice(at, 1);
    }
    try {
      s.conn.off('message');
      s.conn.off('close');
      s.conn.off('error');
      s.conn.close().catch((): void => { /* 忽略 */ });
    } catch (e) {
      // 连接已经不在了
    }
    MqttBroker.log('client gone (' + why + '): ' + MqttBroker.nameOf(s) + ', left ' + MqttBroker.sessions.length.toString());
    MqttBroker.refreshBoard();
  }

  // 发送:同一连接上一次只 send 一包,后面的排队,保证报文顺序
  private static sendRaw(s: BrokerSession, frame: ArrayBuffer): void {
    if (!s.alive) {
      return;
    }
    s.outbox.push(frame);
    MqttBroker.flush(s);
  }

  private static flush(s: BrokerSession): void {
    if (!s.alive || s.sending || s.outbox.length === 0) {
      return;
    }
    const frame: ArrayBuffer = s.outbox[0];
    s.sending = true;
    const done: () => void = (): void => {
      if (!s.alive) {
        return;
      }
      s.sending = false;
      s.outbox.shift();
      MqttBroker.flush(s);
    };
    try {
      s.conn.send({ data: frame })
        .then((): void => {
          done();
        })
        .catch((): void => {
          MqttBroker.drop(s, 'send failed');
        });
    } catch (e) {
      MqttBroker.drop(s, 'send threw');
    }
  }

  private static send(s: BrokerSession, header: number, body: number[]): void {
    MqttBroker.sendRaw(s, MqttClient.packet(header, body));
  }

  // ---------- 收包与解析 ----------
  private static onData(s: BrokerSession, buf: ArrayBuffer): void {
    if (!s.alive) {
      return;
    }
    const view: Uint8Array = new Uint8Array(buf);
    for (let i: number = 0; i < view.length; i++) {
      s.acc.push(view[i]);
    }
    s.lastSeen = Date.now();
    MqttBroker.parse(s);
  }

  // 从累积的字节里逐个取出完整报文:1 字节固定头 + 变长"剩余长度" + 报文体
  private static parse(s: BrokerSession): void {
    while (s.alive) {
      let lenBytes: number = 1;
      let mult: number = 1;
      let remain: number = 0;
      let done: boolean = false;
      let bad: boolean = false;
      while (!done) {
        if (lenBytes >= s.acc.length) {
          return;   // 剩余长度还没收全
        }
        const b: number = s.acc[lenBytes];
        remain += (b & 0x7F) * mult;
        mult *= 128;
        lenBytes++;
        if ((b & 0x80) === 0) {
          done = true;
        } else if (lenBytes > 5) {
          bad = true;
          done = true;
        }
      }
      const total: number = lenBytes + remain;
      if (bad || remain > MqttBroker.MAX_PACKET) {
        MqttBroker.drop(s, 'oversized packet');
        return;
      }
      if (s.acc.length < total) {
        return;   // 报文没收全
      }
      const type: number = s.acc[0];
      const body: number[] = s.acc.slice(lenBytes, total);
      s.acc.splice(0, total);
      MqttBroker.handle(s, type, body);
    }
  }

  private static handle(s: BrokerSession, type: number, body: number[]): void {
    const kind: number = type >> 4;
    if (!s.greeted && kind !== 1) {
      MqttBroker.drop(s, 'first packet is not CONNECT');
      return;
    }
    if (kind === 1) {
      MqttBroker.onConnectPacket(s, body);
    } else if (kind === 3) {
      MqttBroker.onPublish(s, type, body);
    } else if (kind === 8) {
      MqttBroker.onSubscribe(s, body);
    } else if (kind === 10) {
      MqttBroker.onUnsubscribe(s, body);
    } else if (kind === 12) {
      MqttBroker.send(s, 0xD0, []);                 // PINGREQ -> PINGRESP
    } else if (kind === 14) {
      MqttBroker.drop(s, 'DISCONNECT');
    } else if (kind === 6 && body.length >= 2) {
      MqttBroker.send(s, 0x70, [body[0], body[1]]); // PUBREL -> PUBCOMP(QoS2 收尾)
    }
    // 4 / 5 / 7(QoS 应答)等其它报文:忽略
  }

  private static onConnectPacket(s: BrokerSession, body: number[]): void {
    const name: MqttText = new MqttText();
    MqttBroker.readString(body, 0, name);
    let at: number = name.next;
    if (at < 0 || at + 4 > body.length) {
      MqttBroker.drop(s, 'bad CONNECT');
      return;
    }
    const level: number = body[at];
    const flags: number = body[at + 1];
    s.keepAlive = (body[at + 2] << 8) | body[at + 3];
    at += 4;
    // 只认 3.1(MQIsdp)和 3.1.1(MQTT):其它版本按规范回 CONNACK 0x01"不支持的协议版本"后断开
    if ((name.text !== 'MQTT' && name.text !== 'MQIsdp') || (level !== 3 && level !== 4)) {
      MqttBroker.send(s, 0x20, [0x00, 0x01]);
      MqttBroker.drop(s, 'unsupported protocol ' + name.text + ' v' + level.toString());
      return;
    }
    const cid: MqttText = new MqttText();
    MqttBroker.readString(body, at, cid);
    at = cid.next;
    // 遗嘱 / 用户名 / 密码:只跳过,不使用
    if ((at >= 0) && ((flags & 0x04) !== 0)) {      // 遗嘱:主题 + 消息
      const will: MqttText = new MqttText();
      MqttBroker.readString(body, at, will);
      at = will.next;
      if (at >= 0) {
        const willMsg: MqttText = new MqttText();
        MqttBroker.readString(body, at, willMsg);
        at = willMsg.next;
      }
    }
    if ((at >= 0) && ((flags & 0x80) !== 0)) {      // 用户名
      const user: MqttText = new MqttText();
      MqttBroker.readString(body, at, user);
      at = user.next;
    }
    if ((at >= 0) && ((flags & 0x40) !== 0)) {      // 密码
      const pass: MqttText = new MqttText();
      MqttBroker.readString(body, at, pass);
      at = pass.next;
    }
    if (at < 0) {
      MqttBroker.drop(s, 'bad CONNECT');
      return;
    }
    s.greeted = true;
    MqttBroker.nameSeq++;
    s.id = (cid.text.length > 0) ? cid.text : `client_${MqttBroker.nameSeq.toString()}`;
    MqttBroker.send(s, 0x20, [0x00, 0x00]);         // CONNACK:连接成功
    MqttBroker.log('CONNECT ' + MqttBroker.nameOf(s) + ' v' + level.toString() +
      ' keepAlive=' + s.keepAlive.toString());
    MqttBroker.refreshBoard();
  }

  private static onPublish(s: BrokerSession, type: number, body: number[]): void {
    const qos: number = (type >> 1) & 0x03;
    let at: number = 0;
    if (qos > 0) {
      if (body.length < 2) {
        MqttBroker.drop(s, 'bad PUBLISH');
        return;
      }
      // 先答应一声(QoS1 回 PUBACK / QoS2 回 PUBREC),标准客户端才不会重发;转发一律按 QoS0
      MqttBroker.send(s, qos === 1 ? 0x40 : 0x50, [body[0], body[1]]);
      at = 2;
    }
    const topic: MqttText = new MqttText();
    MqttBroker.readString(body, at, topic);
    if (topic.next < 0 || topic.text.length === 0) {
      MqttBroker.drop(s, 'bad PUBLISH');
      return;
    }
    MqttBroker.route(topic.text, body.slice(topic.next));
  }

  private static onSubscribe(s: BrokerSession, body: number[]): void {
    if (body.length < 2) {
      MqttBroker.drop(s, 'bad SUBSCRIBE');
      return;
    }
    const pid: number[] = [body[0], body[1]];
    const granted: number[] = [];
    let at: number = 2;
    let added: number = 0;
    while (at >= 0 && at < body.length) {
      const filter: MqttText = new MqttText();
      MqttBroker.readString(body, at, filter);
      at = filter.next;
      if (at < 0 || at >= body.length) {
        break;   // 过滤器后面应该跟 1 字节 QoS
      }
      at++;     // 请求的 QoS:一律按 QoS0 授予
      if (MqttBroker.validFilter(filter.text)) {
        if (s.subs.indexOf(filter.text) < 0) {
          s.subs.push(filter.text);
        }
        granted.push(0x00);
        added++;
      } else {
        granted.push(0x80);   // 0x80 = 订阅失败
      }
    }
    if (at < 0 || granted.length === 0) {
      MqttBroker.drop(s, 'bad SUBSCRIBE');
      return;
    }
    MqttBroker.send(s, 0x90, pid.concat(granted));
    MqttBroker.log('SUBSCRIBE ' + MqttBroker.nameOf(s) + ' -> ' + s.subs.join(','));
    if (added > 0) {
      MqttBroker.refreshBoard();
    }
  }

  private static onUnsubscribe(s: BrokerSession, body: number[]): void {
    if (body.length < 2) {
      MqttBroker.drop(s, 'bad UNSUBSCRIBE');
      return;
    }
    let at: number = 2;
    const kept: string[] = s.subs.slice();
    while (at >= 0 && at < body.length) {
      const filter: MqttText = new MqttText();
      MqttBroker.readString(body, at, filter);
      at = filter.next;
      const idx: number = kept.indexOf(filter.text);
      if (at >= 0 && idx >= 0) {
        kept.splice(idx, 1);
      }
    }
    s.subs = kept;
    MqttBroker.send(s, 0xB0, [body[0], body[1]]);   // UNSUBACK
    MqttBroker.refreshBoard();
  }

  // 把一条 PUBLISH 转发给所有订阅了该主题的客户端(含发送方自己,和 mini_broker.py 相同)
  private static route(topic: string, payload: number[]): void {
    const body: number[] = [];
    MqttClient.appendStringTo(body, topic);
    for (const b of payload) {
      body.push(b);
    }
    const frame: ArrayBuffer = MqttClient.packet(0x30, body);
    let targets: number = 0;
    for (const s of MqttBroker.sessions) {
      if (s.alive && s.greeted && MqttBroker.subscribed(s.subs, topic)) {
        MqttBroker.sendRaw(s, frame);
        targets++;
      }
    }
    hilog.info(0x0000, 'MqttBroker', 'ROUTE %{public}s -> %{public}d client(s), %{public}d bytes',
      topic, targets, payload.length);
  }

  // 定期清理:对端断电 / 走出热点范围时不会有 close 事件,只能靠"多久没收到它的报文"判断掉线。
  // 按 MQTT 规范给 1.5 倍保活 + 5 秒;连上后 10 秒还不发 CONNECT 的也断开。
  // 板子例外:固件连着的时候每秒发一帧遥测,BOARD_IDLE_MS 什么都不发就是真的掉了(断电 / 走出热点)——
  // 它报的保活是 60 秒,按规范要等 95 秒才翻成"设备离线",太久了
  private static sweep(): void {
    const now: number = Date.now();
    // App 退到后台(锁屏 / 切走)会被系统冻结:冻结期间定时器不走、板子发来的包也堆着不处理。回到前台那一刻
    // 定时器可能先触发,这时每个连接的 lastSeen 都"很旧",照常清理会把好好连着的板子误踢下线
    // (真机上发生过:刚回前台板子就被当成掉线)。所以两次清理之间隔得比周期久得多,就认为中间冻结过:
    // 这一轮只把 lastSeen 续上,等收包事件处理完再按正常节奏判断
    if (MqttBroker.lastSweep > 0 && now - MqttBroker.lastSweep > MqttBroker.SWEEP_MS + 1000) {
      for (const s of MqttBroker.sessions) {
        s.lastSeen = now;
      }
      MqttBroker.lastSweep = now;
      return;
    }
    MqttBroker.lastSweep = now;
    for (const s of MqttBroker.sessions.slice()) {
      const limit: number = s.greeted ? ((s.keepAlive > 0 ? s.keepAlive * 1500 : 60000) + 5000) : 10000;
      if (now - s.lastSeen > (MqttBroker.isBoard(s) ? Math.min(limit, MqttBroker.BOARD_IDLE_MS) : limit)) {
        MqttBroker.drop(s, 'idle');
      }
    }
  }

  // ---------- 状态 ----------
  private static isBoard(s: BrokerSession): boolean {
    return s.alive && s.greeted && s.id !== MqttBroker.localId && s.subs.indexOf(MqttBroker.boardTopic) >= 0;
  }

  // 板子在不在线变了才写 AppStorage(界面靠它显示"设备在线 / 离线")
  private static refreshBoard(): void {
    let online: boolean = false;
    let address: string = '';
    for (const s of MqttBroker.sessions) {
      if (MqttBroker.isBoard(s)) {
        online = true;
        if (address.length === 0) {
          address = s.remote;
        }
      }
    }
    const was: boolean = ((AppStorage.get('boardOnline') as boolean) ?? false);
    if (online !== was) {
      AppStorage.setOrCreate('boardOnline', online);
    }
    if (online) {
      AppStorage.setOrCreate('boardAddress', address);
    }
    hilog.info(0x0000, 'MqttBroker', 'board %{public}s (clients=%{public}d)', online ? 'online' : 'offline',
      MqttBroker.sessions.length);
  }

  // ---------- 小工具 ----------
  private static isLoopback(ip: string): boolean {
    return ip === '127.0.0.1' || ip === '::1';
  }

  private static nameOf(s: BrokerSession): string {
    const who: string = s.id.length > 0 ? s.id : '?';
    return s.remote.length > 0 ? `${who}@${s.remote}` : who;
  }

  // MQTT 主题过滤器匹配:t == topic,或过滤器里的 + / # 通配
  private static subscribed(subs: string[], topic: string): boolean {
    for (const f of subs) {
      if (MqttBroker.topicMatches(f, topic)) {
        return true;
      }
    }
    return false;
  }

  // 过滤器是否合法:+ 和 # 必须独占一层,# 只能在最后一层
  private static validFilter(filter: string): boolean {
    if (filter.length === 0) {
      return false;
    }
    const parts: string[] = filter.split('/');
    for (let i: number = 0; i < parts.length; i++) {
      const p: string = parts[i];
      if (p.indexOf('+') >= 0 && p !== '+') {
        return false;
      }
      if (p.indexOf('#') >= 0 && (p !== '#' || i !== parts.length - 1)) {
        return false;
      }
    }
    return true;
  }

  static topicMatches(filter: string, topic: string): boolean {
    if (!MqttBroker.validFilter(filter)) {
      return false;
    }
    const f: string[] = filter.split('/');
    const t: string[] = topic.split('/');
    for (let i: number = 0; i < f.length; i++) {
      if (f[i] === '#') {
        return true;      // "a/#" 也匹配父层 "a"
      }
      if (i >= t.length || (f[i] !== '+' && f[i] !== t[i])) {
        return false;
      }
    }
    return f.length === t.length;
  }

  // 读 2 字节长度 + UTF-8 内容
  private static readString(body: number[], at: number, out: MqttText): void {
    out.text = '';
    out.next = -1;
    if (at < 0 || at + 2 > body.length) {
      return;
    }
    const len: number = (body[at] << 8) | body[at + 1];
    const end: number = at + 2 + len;
    if (end > body.length) {
      return;
    }
    out.text = MqttClient.fromUtf8(body.slice(at + 2, end));
    out.next = end;
  }

  private static errText(e: Error): string {
    const err = e as BusinessError;
    return `code=${err.code.toString()} ${err.message}`;
  }

  private static log(msg: string): void {
    hilog.info(0x0000, 'MqttBroker', '%{public}s', msg);
  }
}
