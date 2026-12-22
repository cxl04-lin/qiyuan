// 小艺的智能体进程 ↔ App 主进程之间的本机通道。
//
// 背景:系统把扩展能力放在独立进程里(智能体是 com.yian.saiti:agent),拿不到主进程 AppStorage 里的用药、血压、
// 联系人数据。所以主进程(EntryAbility 启动时)在本机回环地址上开一个很小的服务,只做一件事:
// 收到"用户说的一句话" → 用 AssistantBrain 处理(数据、规则、执行都留在主进程,只有这一份)→ 把回话传回去。
// 智能体进程那边(agentability/YianAgentAbility)只负责把小艺的话转过来、把回话交回小艺。
//
// 安全:只听 127.0.0.1;每个请求要带口令(主进程每次启动生成一个,写在只有本应用能读的沙箱文件里),
// 别的应用既读不到口令、请求内容也只有"一句话";一次连接只办一件事,办完就关。
// 主进程没在运行时(刚开机、或被系统回收了)连不上,智能体那边会提示"先打开一次颐养四季"。
import { socket } from '@kit.NetworkKit';
import { common } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AgentConfirm, Store } from './Store';
import { AssistantBrain, BrainHooks, BrainReply } from './AssistantBrain';
import { ChatMsg } from './Model';
import { Persist } from './Persist';

const DOMAIN = 0x0000;
const TAG = 'AgentBridge';
const PORT: number = 47831;
const TOKEN_FILE: string = '/agent_bridge.token';   // 在 context.filesDir 下面;主进程和智能体进程用的是同一个目录
const IDLE_MS: number = 15000;                      // 一条连接最长等这么久,防止空连接占着不放

// 一次请求:kind = ask(答一句话)/ chips(推荐几句常用的话)/ opening(开场白)
export interface BridgeRequest {
  token: string;
  kind: string;
  text: string;
}

// 主进程的回话:ok = false 时 text 是给使用者看的原因(还没登录等),空串就是"这次不用回话"
export interface BridgeReply {
  ok: boolean;
  text: string;
  actionTitle?: string;
  actionBadge?: string;
  actionKind?: string;
  actionDetail?: string;
  chips?: string[];
}

// 一条进来的连接
class BridgeSession {
  conn: socket.TCPSocketConnection;
  buf: number[] = [];
  alive: boolean = true;
  timer: number = -1;

  constructor(conn: socket.TCPSocketConnection) {
    this.conn = conn;
  }
}

// 小艺那边没有确认卡:高风险动作改走口头确认(见 AssistantBrain.think 的 voice 参数),这里的 confirm 不会被调用
const NO_UI_HOOKS: BrainHooks = {
  confirm: async (plan: AgentConfirm): Promise<boolean> => false
};

export class AgentBridge {
  private static server: socket.TCPSocketServer | null = null;
  private static token: string = '';
  private static queue: Promise<void> = Promise.resolve();   // 一次只答一句,前后不穿插

  // ==================== 主进程:服务端 ====================

  // EntryAbility 启动时调用一次(重复调用没有副作用)
  static start(ctx: common.Context): void {
    if (AgentBridge.server !== null) {
      return;
    }
    try {
      // 每次启动换一个口令:主进程重启以后,旧口令就作废了
      AgentBridge.token = AgentBridge.newToken();
      const f = fileIo.openSync(ctx.filesDir + TOKEN_FILE,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      fileIo.writeSync(f.fd, AgentBridge.token);
      fileIo.closeSync(f);
    } catch (e) {
      hilog.error(DOMAIN, TAG, '写口令文件失败: %{public}s', JSON.stringify(e) ?? '');
      return;   // 没有口令就不开门
    }
    AgentBridge.listen();
  }

  private static listen(): void {
    const server: socket.TCPSocketServer = socket.constructTCPSocketServerInstance();
    AgentBridge.server = server;
    server.on('connect', (client: socket.TCPSocketConnection): void => {
      AgentBridge.onConnect(client);
    });
    server.on('error', (err: Error): void => {
      hilog.error(DOMAIN, TAG, 'server error: %{public}s', err.message);
    });
    // 只听本机回环地址:别的手机、别的应用的网络都到不了这里
    server.listen({ address: '127.0.0.1', port: PORT, family: 1 })
      .then((): void => {
        hilog.info(DOMAIN, TAG, 'listening on 127.0.0.1:%{public}d', PORT);
      })
      .catch((e: BusinessError): void => {
        // 多半是上一个主进程刚退出、端口还没放开:稍等再试一次
        hilog.warn(DOMAIN, TAG, 'listen failed: %{public}d %{public}s, retry in 2s', e.code, e.message);
        AgentBridge.server = null;
        setTimeout((): void => {
          if (AgentBridge.server === null) {
            AgentBridge.listen();
          }
        }, 2000);
      });
  }

  private static onConnect(client: socket.TCPSocketConnection): void {
    const s: BridgeSession = new BridgeSession(client);
    client.on('message', (info: socket.SocketMessageInfo): void => {
      AgentBridge.onData(s, info.message);
    });
    client.on('close', (): void => {
      AgentBridge.drop(s);
    });
    client.on('error', (err: Error): void => {
      hilog.warn(DOMAIN, TAG, 'client error: %{public}s', err.message);
      AgentBridge.drop(s);
    });
    s.timer = setTimeout((): void => {
      AgentBridge.drop(s);
    }, IDLE_MS);
  }

  // 攒字节,见到换行就是一条完整的请求(JSON 一行一条)
  private static onData(s: BridgeSession, chunk: ArrayBuffer): void {
    if (!s.alive) {
      return;
    }
    const bytes: Uint8Array = new Uint8Array(chunk);
    for (let i = 0; i < bytes.length; i++) {
      s.buf.push(bytes[i]);
    }
    const at: number = s.buf.indexOf(10);
    if (at < 0) {
      return;
    }
    const line: string = fromUtf8(s.buf.slice(0, at));
    s.buf = s.buf.slice(at + 1);
    hilog.info(DOMAIN, TAG, 'request, %{public}d bytes', line.length);
    AgentBridge.serve(line).then((reply: BridgeReply): void => {
      AgentBridge.reply(s, JSON.stringify(reply) + '\n');
    });
  }

  private static async serve(line: string): Promise<BridgeReply> {
    // 口令不对、内容看不懂:只回一个空的"不成功",不透露任何信息
    let reply: BridgeReply = { ok: false, text: '' };
    try {
      const req: BridgeRequest = JSON.parse(line) as BridgeRequest;
      if (AgentBridge.token.length > 0 && req.token === AgentBridge.token) {
        reply = await AgentBridge.enqueue(req);
      } else {
        hilog.warn(DOMAIN, TAG, '%{public}s', '口令不对,已忽略');
      }
    } catch (e) {
      hilog.warn(DOMAIN, TAG, '请求处理失败: %{public}s', JSON.stringify(e) ?? '');
    }
    return reply;
  }

  // 一次只答一句:排到前一句后面再处理
  private static enqueue(req: BridgeRequest): Promise<BridgeReply> {
    const run: Promise<BridgeReply> = AgentBridge.queue.then((): Promise<BridgeReply> => AgentBridge.serveOne(req));
    AgentBridge.queue = run.then((): void => {
    }, (): void => {
    });
    return run;
  }

  private static async serveOne(req: BridgeRequest): Promise<BridgeReply> {
    const reply: BridgeReply = { ok: false, text: '' };
    try {
      Store.init();   // 幂等
      if (!Persist.isLoggedIn()) {
        reply.text = '这台手机上的颐养四季还没有登录。请先打开颐养四季登录，然后再对我说。';
        return reply;
      }
      const role: string = (AppStorage.get('role') as string) ?? 'elder';
      if (req.kind === 'chips' || req.kind === 'opening') {
        reply.ok = true;
        reply.chips = AgentBridge.chipTexts(role);
        if (req.kind === 'opening') {
          reply.text = AgentBridge.openingText();
        }
        return reply;
      }
      const q: string = req.text.trim();
      if (q.length === 0) {
        reply.ok = true;
        reply.text = '我在。吃药、量血压、给家人打电话，您直接说就行。';
        return reply;
      }
      const elderId: string = Store.activeElderId();
      const history: ChatMsg[] = AssistantBrain.historyOf(elderId);
      Store.heartbeat(`小艺 · ${q}`);
      const brain: BrainReply | null = await AssistantBrain.think(q, role, history, NO_UI_HOOKS, true);
      if (brain !== null) {
        reply.ok = true;
        reply.text = brain.text;
        reply.actionTitle = brain.res.actionTitle;
        reply.actionBadge = brain.res.actionBadge;
        reply.actionKind = brain.res.actionKind;
        reply.actionDetail = brain.res.actionDetail;
        AgentBridge.remember(q, brain, elderId);
      }
    } catch (e) {
      const err = e as BusinessError;
      hilog.error(DOMAIN, TAG, 'think failed: %{public}d %{public}s', err.code ?? 0, err.message ?? '');
      reply.text = '刚才没答上来，请您再说一遍。';
    }
    return reply;
  }

  // 把这次对话记进 App 的"颐养助手"里:页面上看得到这段对话,之后在 App 里追问("那要紧吗")也接得上;
  // 和 App 里问一样,同步投递给家人那一端
  private static remember(question: string, brain: BrainReply, elderId: string): void {
    const bot: ChatMsg = {
      role: 'bot',
      text: brain.text,
      actionTitle: brain.res.actionTitle,
      actionBadge: brain.res.actionBadge,
      actionKind: brain.res.actionKind,
      actionDetail: brain.res.actionDetail,
      elderId: elderId,
      engine: brain.engine,
      topic: brain.topic.length > 0 ? brain.topic : undefined
    };
    const chats: ChatMsg[] = (AppStorage.get('chats') as ChatMsg[]) ?? [];
    const mine: ChatMsg = { role: 'me', text: question, elderId: elderId };
    AppStorage.setOrCreate('chats', chats.concat([mine, bot]));
    Store.sendAiChat(question, brain.text);
  }

  // 按这台手机的角色给几句常用的话
  private static chipTexts(role: string): string[] {
    if (role === 'family') {
      return ['总结今日风险', '提醒老人吃药', '最近血压正常吗'];
    }
    return ['今天该吃什么药', '记血压 136 84', '给家人打电话'];
  }

  // 开场白:按老人今天的用药进度说第一句话
  private static openingText(): string {
    const done: number = Store.takenCount();
    const total: number = Store.totalCount();
    if (total === 0 || done >= total) {
      return `您好，我是颐养助手，${Store.elderName()}今天的药都吃完了，有什么想问的尽管说。`;
    }
    return `您好，我是颐养助手，${Store.elderName()}今天的药已经吃了 ${done} 次、还剩 ${total - done} 次，需要我提醒吗？`;
  }

  private static reply(s: BridgeSession, line: string): void {
    if (!s.alive) {
      return;
    }
    s.conn.send({ data: toBuffer(utf8(line)) })
      .then((): void => {
        AgentBridge.drop(s);
      })
      .catch((): void => {
        AgentBridge.drop(s);
      });
  }

  private static drop(s: BridgeSession): void {
    if (!s.alive) {
      return;
    }
    s.alive = false;
    if (s.timer >= 0) {
      clearTimeout(s.timer);
      s.timer = -1;
    }
    try {
      s.conn.off('message');
      s.conn.off('close');
      s.conn.off('error');
      s.conn.close().catch((): void => {
      });
    } catch (e) {
      // 连接已经不在了
    }
  }

  // ==================== 智能体进程:客户端 ====================

  // 把一件事交给主进程,等它的回话。连不上(主进程没在运行)、超时、口令不对 → 返回 null
  static async ask(ctx: common.Context, kind: string, text: string, timeoutMs: number): Promise<BridgeReply | null> {
    const token: string = AgentBridge.readToken(ctx);
    if (token.length === 0) {
      // 口令文件是主进程启动时写的:没有它,说明这台手机装完以后还没打开过颐养四季
      return null;
    }
    const req: BridgeRequest = { token: token, kind: kind, text: text };
    return AgentBridge.send(utf8(JSON.stringify(req) + '\n'), timeoutMs);
  }

  private static send(bytes: number[], timeoutMs: number): Promise<BridgeReply | null> {
    return new Promise<BridgeReply | null>((resolve: (r: BridgeReply | null) => void) => {
      let settled: boolean = false;
      let timer: number = -1;
      let acc: number[] = [];
      const tcp: socket.TCPSocket = socket.constructTCPSocketInstance();
      const finish = (r: BridgeReply | null): void => {
        if (settled) {
          return;
        }
        settled = true;
        if (timer >= 0) {
          clearTimeout(timer);
          timer = -1;
        }
        try {
          tcp.off('message');
          tcp.off('close');
          tcp.off('error');
          tcp.close().catch((): void => {
          });
        } catch (e) {
          // 连接已经不在了
        }
        resolve(r);
      };
      timer = setTimeout((): void => {
        finish(null);
      }, timeoutMs);
      tcp.on('message', (info: socket.SocketMessageInfo): void => {
        const b: Uint8Array = new Uint8Array(info.message);
        for (let i = 0; i < b.length; i++) {
          acc.push(b[i]);
        }
        const at: number = acc.indexOf(10);
        if (at < 0) {
          return;
        }
        try {
          finish(JSON.parse(fromUtf8(acc.slice(0, at))) as BridgeReply);
        } catch (e) {
          finish(null);
        }
      });
      tcp.on('close', (): void => {
        finish(null);
      });
      tcp.on('error', (): void => {
        finish(null);
      });
      tcp.connect({ address: { address: '127.0.0.1', port: PORT, family: 1 }, timeout: 3000 })
        .then((): Promise<void> => {
          return tcp.send({ data: toBuffer(bytes) });
        })
        .catch((): void => {
          finish(null);
        });
    });
  }

  // 读主进程写下的口令(每次都重新读文件:主进程重启会换口令)
  private static readToken(ctx: common.Context): string {
    try {
      const path: string = ctx.filesDir + TOKEN_FILE;
      if (!fileIo.accessSync(path)) {
        return '';
      }
      return fileIo.readTextSync(path).trim();
    } catch (e) {
      return '';
    }
  }

  private static newToken(): string {
    let s: string = '';
    for (let i = 0; i < 32; i++) {
      s += Math.floor(Math.random() * 16).toString(16);
    }
    return s;
  }
}

// ---------- 字节工具(和 MqttClient 里的同一套写法:手写 UTF-8,避开 util.TextEncoder 在不同 API 版本的差异) ----------

function utf8(s: string): number[] {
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

function fromUtf8(bytes: number[]): string {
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

function toBuffer(bytes: number[]): ArrayBuffer {
  const arr: Uint8Array = new Uint8Array(bytes.length);
  for (let i = 0; i < bytes.length; i++) {
    arr[i] = bytes[i];
  }
  return arr.buffer;
}
