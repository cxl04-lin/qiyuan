// 小艺 ↔ 颐安助手的端侧智能体(端 A2A 的服务端)。
// 用户在小艺 App 或者 App 里的"问小艺"半屏对话中说的一句话,经系统找到这里 → 经 common/AgentBridge 转给 App 主进程
// → 主进程用 AssistantBrain 处理(和 App 里"颐安助手"页面是同一套:会打卡、记血压、打电话、追问,也会先确认高风险动作)
// → 回话原路传回来,再交回小艺显示、播报。
//
// 为什么绕一道:系统把扩展能力放在独立进程里(com.yian.saiti:agent),这里拿不到主进程内存里的用药、血压数据,
// 所以这个类自己不碰业务,只做"收 → 转 → 回";业务全在主进程(见 AgentBridge)。
//
// 工程侧一共四样:这个类 + module.json5 里 type 为 "agent" 的那一项 + resources/base/profile/agent_config.json(名片)
// + EntryAbility 里的 AgentBridge.start()。剩下的在小艺开放平台上做(见 %P%\xiaoyi\接入步骤.md);没做之前小艺里搜不到这个智能体。
// 调试看 HiLog,标签 YianAgent / AgentBridge:正常一次对话会依次出现 onCreate / onConnect / onData / sendData success。
import { AgentExtensionAbility, common, Want } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  createA2AServer, Message, OnDataCallback, Part, RequestContext, Server, TaskState
} from '@kit.AgentFrameworkKit';
import { AgentBridge, BridgeReply } from '../common/AgentBridge';
import { DrugRepo } from '../common/DrugRepo';

const DOMAIN = 0x0000;
const TAG = 'YianAgent';
const ASK_TIMEOUT_MS: number = 60000;     // 端侧大模型有时要想十几秒,给足
const SIDE_TIMEOUT_MS: number = 5000;     // 话题推荐 / 开场白这类不用动脑的

// 话题推荐(chips)的回包内容
interface Chip {
  text: string;
  reply: string;
}

interface ChipData {
  suggestionCandidates: Chip[];
}

// 动态开场白的回包内容
interface OpeningTexts {
  openingText: string;
  openingQuestions: string[];
}

interface OpeningData {
  openingTexts: OpeningTexts;
}

export default class YianAgentAbility extends AgentExtensionAbility {
  private server: Server | null = null;

  // A2A 服务端的事件:Execute = 用户说了一句话;Cancel = 用户点了停止;
  // PerceptionSuggest = 小艺要几条推荐话题;GetOpening = 小艺要动态开场白
  private onA2A: OnDataCallback = (method: string, context: RequestContext): void => {
    this.dispatch(method, context);
  };

  onCreate(want: Want): void {
    hilog.info(DOMAIN, TAG, 'onCreate, process=%{public}s', this.context.processName);
    // 这个进程里的规则问答要查药库:只把包里的药品数据读进内存,不经手数据库(数据库由主进程管)
    DrugRepo.setContext(this.context, false);
    try {
      // 名片(resources/base/profile/agent_config.json)由系统解析好放在 context.agentCard 里
      this.server = createA2AServer(this.context.agentCard, this.onA2A, want);
    } catch (e) {
      const err = e as BusinessError;
      hilog.error(DOMAIN, TAG, 'createA2AServer failed: %{public}d %{public}s', err.code, err.message);
    }
  }

  onConnect(want: Want, proxy: common.AgentHostProxy): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'onConnect');
    this.server?.start();
  }

  // 可选的密钥协商:小艺要加密通道时才会来,密钥算法由 A2A 服务端做,这里只把结果转回去
  onAuth(proxy: common.AgentHostProxy, handshakeData: string): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'onAuth');
    if (this.server === null) {
      return;
    }
    try {
      proxy.authorize(this.server.onAuth(handshakeData));
    } catch (e) {
      const err = e as BusinessError;
      hilog.error(DOMAIN, TAG, 'onAuth failed: %{public}d %{public}s', err.code, err.message);
    }
  }

  onData(proxy: common.AgentHostProxy, data: string): void {
    hilog.info(DOMAIN, TAG, 'onData, %{public}d bytes', data.length);
    if (this.server === null) {
      return;
    }
    // 协议报文交给 A2A 服务端解析,它解析完会回调 onA2A;它生成的回包从这里发回小艺
    this.server.onMessage(data, (response: string): void => {
      proxy.sendData(response);
      hilog.info(DOMAIN, TAG, '%{public}s', 'sendData success');
    });
  }

  onDisconnect(want: Want, proxy: common.AgentHostProxy): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'onDisconnect');
    this.server?.stop();
  }

  onDestroy(): void {
    // start / stop 要配对
    this.server?.stop();
    this.server = null;
  }

  // ==================== 协议分发 ====================

  private dispatch(method: string, context: RequestContext): void {
    const server: Server | null = this.server;
    // 任务号必须是 UUID,照抄小艺给的;它没给(开场白、话题推荐这类)就自己生成一个
    const taskId: string = context.getTaskId() ?? uuid();
    if (server === null) {
      return;
    }
    if (method === 'Cancel') {
      // 小艺那边用户点了停止。这边的一次问答几秒内就结束,直接回"已取消"
      server.updateStatus(taskId, { state: TaskState.CANCELED });
      return;
    }
    if (method === 'PerceptionSuggest') {
      this.suggest(taskId, server).catch((e: BusinessError): void => {
        hilog.error(DOMAIN, TAG, 'suggest failed: %{public}d %{public}s', e.code, e.message);
      });
      return;
    }
    if (method === 'GetOpening') {
      this.opening(taskId, server).catch((e: BusinessError): void => {
        hilog.error(DOMAIN, TAG, 'opening failed: %{public}d %{public}s', e.code, e.message);
      });
      return;
    }
    if (method !== 'Execute') {
      hilog.warn(DOMAIN, TAG, '未处理的指令 %{public}s', method);
      return;
    }
    const question: string = this.questionOf(context);
    hilog.info(DOMAIN, TAG, 'Execute: %{public}s', question);
    // 先回"处理中",让小艺那边知道话收到了;答完再交回话并报告完成
    server.updateStatus(taskId, { state: TaskState.WORKING });
    this.answer(question, taskId, server).catch((e: BusinessError): void => {
      hilog.error(DOMAIN, TAG, 'answer failed: %{public}d %{public}s', e.code, e.message);
    });
  }

  // 用户这句话:优先取小艺整理好的文字,没有再把消息里的文字段拼起来
  private questionOf(context: RequestContext): string {
    const direct: string = context.getUserInput().trim();
    if (direct.length > 0) {
      return direct;
    }
    const msg: Message | undefined = context.getMessage();
    let out: string = '';
    if (msg !== undefined) {
      for (const p of msg.parts) {
        out += p.text ?? '';
      }
    }
    return out.trim();
  }

  // ==================== 三件事 ====================

  // 用户说了一句话:转给主进程,把回话交回去
  private async answer(question: string, taskId: string, server: Server): Promise<void> {
    let text: string = '';
    const reply: BridgeReply | null = await AgentBridge.ask(this.context, 'ask', question, ASK_TIMEOUT_MS);
    if (reply === null) {
      // 主进程没在运行:刚开机、或被系统回收了
      text = '我现在连不上颐安守护。请先打开一次颐安守护，再对我说一遍。';
    } else if (!reply.ok && reply.text.length === 0) {
      text = '好的。';
    } else {
      text = reply.text;
    }
    // 回话放进"产物",再报告任务完成。状态一定要落到"完成"这类终态,不然小艺会一直等
    const part: Part = { text: text, mediaType: 'text/plain' };
    const parts: Part[] = [part];
    server.addArtifact(taskId, { parts: parts, artifactId: uuid(), lastChunk: true });
    server.updateStatus(taskId, { state: TaskState.COMPLETED });
    hilog.info(DOMAIN, TAG, 'answered, %{public}d chars', text.length);
  }

  // 话题推荐:用户正开着颐安守护时唤起小艺,小艺来要几条可以点的建议
  private async suggest(taskId: string, server: Server): Promise<void> {
    const reply: BridgeReply | null = await AgentBridge.ask(this.context, 'chips', '', SIDE_TIMEOUT_MS);
    if (reply !== null && reply.ok && reply.chips !== undefined && reply.chips.length > 0) {
      const list: Chip[] = [];
      for (const t of reply.chips) {
        const chip: Chip = { text: t, reply: t };
        list.push(chip);
      }
      const data: ChipData = { suggestionCandidates: list };
      const part: Part = { data: data, mediaType: 'application/json' };
      const parts: Part[] = [part];
      server.addArtifact(taskId, { parts: parts, artifactId: uuid(), lastChunk: true });
    }
    server.updateStatus(taskId, { state: TaskState.COMPLETED });
  }

  // 动态开场白(在小艺开放平台上勾了"动态开场白"才会来)
  private async opening(taskId: string, server: Server): Promise<void> {
    const reply: BridgeReply | null = await AgentBridge.ask(this.context, 'opening', '', SIDE_TIMEOUT_MS);
    if (reply !== null && reply.ok) {
      const questions: string[] = reply.chips ?? [];
      const texts: OpeningTexts = { openingText: reply.text, openingQuestions: questions };
      const data: OpeningData = { openingTexts: texts };
      const part: Part = { data: data, mediaType: 'application/json' };
      const parts: Part[] = [part];
      server.addArtifact(taskId, { parts: parts, artifactId: uuid(), lastChunk: true });
    }
    server.updateStatus(taskId, { state: TaskState.COMPLETED });
  }
}

// 生成一个 UUID(任务号、产物号都要这个格式)
function uuid(): string {
  const hex: string = '0123456789abcdef';
  let s: string = '';
  for (let i = 0; i < 36; i++) {
    if (i === 8 || i === 13 || i === 18 || i === 23) {
      s += '-';
    } else if (i === 14) {
      s += '4';
    } else if (i === 19) {
      s += hex.charAt((Math.floor(Math.random() * 16) & 0x3) | 0x8);
    } else {
      s += hex.charAt(Math.floor(Math.random() * 16));
    }
  }
  return s;
}
