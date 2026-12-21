// 精简 MQTT 3.1.1 客户端(QoS0),基于 @ohos.net.socket TCP,无三方依赖。
// 现场演示够用:CONNECT/CONNACK、PUBLISH、SUBSCRIBE/SUBACK、PING 心跳、断线重连。
// 不实现 QoS1/2 发布、遗嘱、TLS —— 演示环境是局域网明文 broker,不需要。
// MQTT 放在手机上时连的是本机内嵌 broker(MqttBroker,127.0.0.1:1883);也照常能连电脑 / 别的手机上的 broker。
import { socket } from '@kit.NetworkKit';

export type MqttMessageCallback = (topic: string, payload: string) => void;
export type MqttStatusCallback = (connected: boolean) => void;

export class MqttClient {
  private host: string;
  private port: number;
  private clientId: string;
  private tcp: socket.TCPSocket | null = null;
  private state: boolean = false;
  private acc: number[] = [];
  private msgCb: MqttMessageCallback;
  private statusCb: MqttStatusCallback;
  private pingTimer: number = -1;
  private retryTimer: number = -1;
  private subs: string[] = [];
  private nextId: number = 1;
  private useLocalFallback: boolean = false;

  constructor(host: string, port: number, clientId: string,
    msgCb: MqttMessageCallback, statusCb: MqttStatusCallback) {
    this.host = host;
    this.port = port;
    this.clientId = clientId;
    this.msgCb = msgCb;
    this.statusCb = statusCb;
  }

  isConnected(): boolean {
    return this.state;
  }

  connect(): void {
    if (this.tcp !== null) {
      return;
    }
    const tcp: socket.TCPSocket = socket.constructTCPSocketInstance();
    this.tcp = tcp;
    tcp.on('message', (info: socket.SocketMessageInfo): void => {
      this.onData(info.message);
    });
    tcp.on('close', (): void => {
      this.onDisconnected();
    });
    tcp.on('error', (): void => {
      this.onDisconnected();
    });
    const targetHost: string = (this.useLocalFallback && this.host !== '127.0.0.1') ? '127.0.0.1' : this.host;
    tcp.connect({ address: { address: targetHost, port: this.port, family: 1 }, timeout: 3000 })
      .then((): void => {
        this.state = true;
        this.acc = [];
        this.sendPacket(MqttClient.buildConnect(this.clientId));
        for (const t of this.subs) {
          this.doSubscribe(t);
        }
        this.startPing();
        this.statusCb(true);
      })
      .catch((): void => {
        if (this.host !== '127.0.0.1') {
          this.useLocalFallback = !this.useLocalFallback;
        }
        this.onDisconnected();
      });
  }

  disconnect(): void {
    if (this.retryTimer >= 0) {
      clearTimeout(this.retryTimer);
      this.retryTimer = -1;
    }
    this.stopPing();
    const dead: socket.TCPSocket | null = this.tcp;
    this.tcp = null;
    this.state = false;
    if (dead !== null) {
      dead.close().catch((): void => { /* 忽略 */ });
    }
  }

  subscribe(topic: string): void {
    if (this.subs.indexOf(topic) < 0) {
      this.subs.push(topic);
    }
    if (this.state) {
      this.doSubscribe(topic);
    }
  }

  publish(topic: string, payload: string): void {
    if (!this.state) {
      return;
    }
    const body: number[] = [];
    this.appendString(body, topic);
    const bytes: number[] = MqttClient.utf8(payload);
    for (const b of bytes) {
      body.push(b);
    }
    this.sendPacket(MqttClient.packet(0x30, body));
  }

  // ---------- 私有 ----------
  private doSubscribe(topic: string): void {
    const body: number[] = [];
    body.push((this.nextId >> 8) & 0xFF, this.nextId & 0xFF);
    this.appendString(body, topic);
    body.push(0x00);
    this.sendPacket(MqttClient.packet(0x82, body));
    this.nextId++;
  }

  private sendPacket(buf: ArrayBuffer): void {
    if (this.tcp === null) {
      return;
    }
    this.tcp.send({ data: buf }).catch((): void => { /* 忽略 */ });
  }

  private onDisconnected(): void {
    const dead: socket.TCPSocket | null = this.tcp;
    if (dead === null) {
      return;
    }
    this.tcp = null;
    this.state = false;
    this.stopPing();
    dead.close().catch((): void => { /* 忽略 */ });
    this.statusCb(false);
    this.scheduleRetry();
  }

  private scheduleRetry(): void {
    if (this.retryTimer >= 0) {
      return;
    }
    this.retryTimer = setTimeout((): void => {
      this.retryTimer = -1;
      this.connect();
    }, 5000);
  }

  private startPing(): void {
    this.stopPing();
    this.pingTimer = setInterval((): void => {
      if (this.state) {
        this.sendPacket(MqttClient.packet(0xC0, []));
      }
    }, 30000);
  }

  private stopPing(): void {
    if (this.pingTimer >= 0) {
      clearInterval(this.pingTimer);
      this.pingTimer = -1;
    }
  }

  // TCP 可能粘包/分包,先累积再逐包解析
  private onData(buf: ArrayBuffer): void {
    const view: Uint8Array = new Uint8Array(buf);
    for (let i = 0; i < view.length; i++) {
      this.acc.push(view[i]);
    }
    while (this.acc.length >= 2) {
      const type: number = this.acc[0];
      let mult: number = 1;
      let remain: number = 0;
      let lenBytes: number = 0;
      let done: boolean = false;
      while (!done) {
        if (1 + lenBytes >= this.acc.length) {
          return;
        }
        const b: number = this.acc[1 + lenBytes];
        remain += (b & 0x7F) * mult;
        mult *= 128;
        lenBytes++;
        if ((b & 0x80) === 0) {
          done = true;
        }
      }
      const total: number = 1 + lenBytes + remain;
      if (this.acc.length < total) {
        return;
      }
      const body: number[] = this.acc.slice(1 + lenBytes, total);
      this.acc.splice(0, total);
      this.handlePacket(type, body);
    }
  }

  private handlePacket(type: number, body: number[]): void {
    // 首字节 = 报文类型(高 4 位) + 标志位(低 4 位)。PUBLISH 带上 DUP / QoS / RETAIN 标志时首字节不是 0x30,
    // 只认 0x30 会把标准工具(MQTTX 等)按 QoS1 或保留消息发来的消息整条丢掉
    if ((type & 0xF0) === 0x30) {
      // PUBLISH:QoS1/2 时主题前面多 2 字节报文标识;先回 PUBACK / PUBREC,对方才不会重发
      const qos: number = (type >> 1) & 0x03;
      let at: number = 0;
      if (qos > 0) {
        if (body.length < 2) {
          return;
        }
        this.sendPacket(MqttClient.packet(qos === 1 ? 0x40 : 0x50, [body[0], body[1]]));
        at = 2;
      }
      if (body.length < at + 2) {
        return;
      }
      const tlen: number = (body[at] << 8) | body[at + 1];
      if (body.length < at + 2 + tlen) {
        return;
      }
      const topic: string = MqttClient.fromUtf8(body.slice(at + 2, at + 2 + tlen));
      const payload: string = MqttClient.fromUtf8(body.slice(at + 2 + tlen));
      this.msgCb(topic, payload);
    } else if (type === 0x62 && body.length >= 2) {
      this.sendPacket(MqttClient.packet(0x70, [body[0], body[1]]));   // PUBREL -> PUBCOMP(QoS2 收尾)
    }
    // 0x20 CONNACK / 0x90 SUBACK / 0xD0 PINGRESP 只需忽略
  }

  private appendString(out: number[], s: string): void {
    MqttClient.appendStringTo(out, s);
  }

  private static buildConnect(clientId: string): ArrayBuffer {
    const body: number[] = [];
    MqttClient.appendStringTo(body, 'MQTT');
    body.push(0x04);         // MQTT 3.1.1
    body.push(0x02);         // Clean Session
    body.push(0x00, 0x3C);   // Keep Alive 60s
    MqttClient.appendStringTo(body, clientId);
    return MqttClient.packet(0x10, body);
  }

  // ---------- 报文编解码(不私有:内嵌 broker MqttBroker 与这里共用同一套) ----------

  static appendStringTo(out: number[], s: string): void {
    const bytes: number[] = MqttClient.utf8(s);
    out.push((bytes.length >> 8) & 0xFF, bytes.length & 0xFF);
    for (const b of bytes) {
      out.push(b);
    }
  }

  static packet(header: number, body: number[]): ArrayBuffer {
    const rl: number[] = [];
    let x: number = body.length;
    do {
      let b: number = x % 128;
      x = Math.floor(x / 128);
      if (x > 0) {
        b = b | 0x80;
      }
      rl.push(b);
    } while (x > 0);
    const arr: Uint8Array = new Uint8Array(1 + rl.length + body.length);
    arr[0] = header;
    let i: number = 1;
    for (const b of rl) {
      arr[i] = b;
      i++;
    }
    for (const b of body) {
      arr[i] = b;
      i++;
    }
    return arr.buffer;
  }

  // 手写 UTF-8 编解码,避开 util.TextEncoder 在不同 API 版本的差异
  static utf8(s: string): number[] {
    const out: number[] = [];
    let i: number = 0;
    while (i < s.length) {
      const c: number = s.charCodeAt(i);
      if (c < 0x80) {
        out.push(c);
      } else if (c < 0x800) {
        out.push(0xC0 | (c >> 6), 0x80 | (c & 0x3F));
      } else if (c >= 0xD800 && c <= 0xDBFF && i + 1 < s.length) {
        const c2: number = s.charCodeAt(i + 1);
        const cp: number = 0x10000 + ((c - 0xD800) << 10) + (c2 - 0xDC00);
        out.push(0xF0 | (cp >> 18), 0x80 | ((cp >> 12) & 0x3F),
          0x80 | ((cp >> 6) & 0x3F), 0x80 | (cp & 0x3F));
        i++;
      } else {
        out.push(0xE0 | (c >> 12), 0x80 | ((c >> 6) & 0x3F), 0x80 | (c & 0x3F));
      }
      i++;
    }
    return out;
  }

  static fromUtf8(bytes: number[]): string {
    let s: string = '';
    let i: number = 0;
    while (i < bytes.length) {
      const b: number = bytes[i];
      if (b < 0x80) {
        s += String.fromCharCode(b);
        i++;
      } else if (b < 0xE0 && i + 1 < bytes.length) {
        s += String.fromCharCode(((b & 0x1F) << 6) | (bytes[i + 1] & 0x3F));
        i += 2;
      } else if (b < 0xF0 && i + 2 < bytes.length) {
        s += String.fromCharCode(((b & 0x0F) << 12) | ((bytes[i + 1] & 0x3F) << 6) | (bytes[i + 2] & 0x3F));
        i += 3;
      } else if (i + 3 < bytes.length) {
        const cp: number = ((b & 0x07) << 18) | ((bytes[i + 1] & 0x3F) << 12) |
          ((bytes[i + 2] & 0x3F) << 6) | (bytes[i + 3] & 0x3F);
        const v: number = cp - 0x10000;
        s += String.fromCharCode(0xD800 + (v >> 10), 0xDC00 + (v & 0x3FF));
        i += 4;
      } else {
        i++;
      }
    }
    return s;
  }
}
