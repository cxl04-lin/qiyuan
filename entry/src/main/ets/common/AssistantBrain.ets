// 颐养助手的"脑子":一次问答 / 办事的全过程,不带任何界面。
// 颐养助手页面(pages/AiAssistant)和小艺那边的端侧智能体(agentability/YianAgentAbility)共用这一份,
// 所以"在小艺里问"和"在 App 里问",答话、办事、确认的规则完全一致。
// 问答顺序:端侧大模型(鸿蒙自带,离线、不要 Key) → 云端大模型(配了 Key 才用) → 端侧规则问答。
// 追问("那要紧吗""那怎么办")按上一句聊的事接着答(见 FollowUp);智能体问了"要我…吗",回"好"等于点按钮。
// 高风险动作(发周报 / 家人端SOS)先确认再执行:页面弹确认卡;小艺里没有卡片,
// 改成口头确认——先回一句"要…吗",下一句说"确认"才执行(见 think() 的 voice 参数)。
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AgentConfirm, AgentResult, Store } from './Store';
import { ChatButton, ChatMsg } from './Model';
import { DoubaoConfig } from './DoubaoConfig';
import { DoubaoService } from './DoubaoService';
import { OnDeviceChat } from './OnDeviceChat';
import { FollowUp, FollowUpReply } from './FollowUp';

const DOMAIN = 0x0000;
const TAG = 'AssistantBrain';

// 一次问答 / 办事的结果
export interface BrainReply {
  text: string;        // 回给使用者的那句话
  res: AgentResult;    // 执行详情:有 actionTitle 时页面上画成"已执行"的动作卡
  handled: boolean;    // 这次真的执行了工具动作(打卡 / 录血压 / 打电话 …)
  engine: string;      // 这句话是谁答的:rule=端侧规则 / llm=端侧大模型 / cloud=云端大模型;空串 = 不标出处
  topic: string;       // 这句话聊的是哪件事,下一句追问时接着答
  waiting: AgentConfirm | null;   // 非空 = 正在等使用者确认一个高风险动作(只在语音确认模式下会有)
}

// 页面 / 小艺各自要做的界面动作
export interface BrainHooks {
  // 高风险动作的确认:返回 true 才执行(语音确认模式下不会被调用)
  confirm: (plan: AgentConfirm) => Promise<boolean>;
  // 点消息上的按钮之前:页面用它先把消息上的按钮摘掉(防连点)
  beforeTap?: (msg: ChatMsg) => void;
}

// 正等口头确认的那个动作(小艺里没有确认卡)
interface WaitConfirm {
  plan: AgentConfirm;
  question: string;            // 当时使用者的原话;确认后照着它再执行一次
  button: ChatButton | null;   // 是点按钮触发的,就记下这个按钮(此时 question 为空)
  role: string;
  at: number;
}

export class AssistantBrain {
  private static readonly WAIT_MS: number = 120000;   // 口头确认等 2 分钟,过了就作废
  private static waiting: WaitConfirm | null = null;

  // 最近几轮对话,给大模型和追问当上下文:只取本机上这位老人产生的对话(带 elderId),
  // 家人端切换老人后不把上一位老人的话头带过去;对端同步来的问答没有这个标记,也不带
  static historyOf(elderId: string): ChatMsg[] {
    const out: ChatMsg[] = [];
    const chats: ChatMsg[] = (AppStorage.get('chats') as ChatMsg[]) ?? [];
    for (const m of chats) {
      if (m.elderId === elderId && m.text.length > 0 && (m.role === 'me' || m.role === 'bot')) {
        out.push(m);
      }
    }
    return out.slice(-DoubaoService.HISTORY_TURNS * 2);
  }

  // 一句话进来:可能是在回答"确认吗"、点按钮、追问、办一件事,或者就是提问。
  // 返回 null = 这次不用回话(使用者点了"暂不用"之类)。
  // voice = true 表示走语音确认(那边没有确认卡):高风险动作先问一句,下一句说"确认"才执行
  static async think(q: string, role: string, history: ChatMsg[], hooks: BrainHooks,
    voice: boolean = false): Promise<BrainReply | null> {
    if (q.length === 0) {
      return null;
    }
    // 上一句问了"确认要…吗":这句说"确认"就执行,说"取消"就作废;问别的就当作新问题,原先等确认的也不算了
    const w: WaitConfirm | null = AssistantBrain.waiting;
    if (w !== null) {
      AssistantBrain.waiting = null;
      if (FollowUp.isDismiss(q)) {
        return AssistantBrain.say(`好的，已取消，没有执行「${w.plan.title}」。`, '', '');
      }
      if (AssistantBrain.isConfirmYes(q) && Date.now() - w.at <= AssistantBrain.WAIT_MS) {
        const done: AgentResult | null = w.button !== null
          ? Store.runNudgeButton(w.button, true) : await Store.runAgent(w.question, w.role, true);
        if (done !== null) {
          return AssistantBrain.fromResult(done.reply, done);
        }
      }
    }

    // 智能体刚问了"要我…吗"(那句回答上还挂着按钮):回一句"好/要"就是点它给的按钮,回"不用了"就是收起。
    const lastBot: ChatMsg | null = FollowUp.lastBot(history);
    if (lastBot !== null && lastBot.buttons !== undefined && lastBot.buttons.length > 0) {
      const dismiss: ChatButton | undefined = FollowUp.isDismiss(q)
        ? lastBot.buttons.find((b: ChatButton): boolean => b.act === 'dismiss') : undefined;
      if (dismiss !== undefined) {
        hooks.beforeTap?.(lastBot);
        return AssistantBrain.tap(dismiss, role, hooks, voice);
      }
      const yes: ChatButton | null = FollowUp.yesButton(lastBot, q);
      if (yes !== null) {
        hooks.beforeTap?.(lastBot);
        return AssistantBrain.tap(yes, role, hooks, voice);
      }
    }

    // 追问("那要紧吗""那怎么办""怎么吃"):接上一句聊的事作答,不走关键词指令
    const follow: FollowUpReply | null = FollowUp.answer(q, history);
    if (follow !== null) {
      return AssistantBrain.say(follow.text, follow.topic);
    }

    // 优先走端侧养老智能体(支持直接执行录血压/打卡/呼叫/分享周报/远程消警等工具动作)
    let res: AgentResult = await Store.runAgent(q, role);
    if (res.confirm !== undefined) {
      // 高风险动作(发周报/家人端SOS):确认后才真正执行
      const plan: AgentConfirm = res.confirm;
      if (voice) {
        AssistantBrain.waiting = { plan: plan, question: q, button: null, role: role, at: Date.now() };
        const asked: BrainReply = AssistantBrain.say(AssistantBrain.askConfirm(plan));
        asked.waiting = plan;
        return asked;
      }
      if (await hooks.confirm(plan)) {
        res = await Store.runAgent(q, role, true);
      } else {
        return AssistantBrain.say(`好的，已取消，没有执行「${plan.title}」。`, '', '');
      }
      return AssistantBrain.fromResult(res.reply, res);
    }

    // 没执行工具才算"问答":先问手机本地的端侧大模型(离线、不要 Key),答不上再问云端(要配了 Key),
    // 最后才是端侧规则问答。问的是药库里有的药时直接用规则的准确答案
    const handled: boolean = res.actionTitle !== undefined && res.actionTitle.length > 0;
    let answer: string = res.reply;
    let engine: string = 'rule';   // 这条回答是谁答的:rule=端侧规则 / llm=端侧大模型 / cloud=云端大模型
    if (!handled && !Store.preferRuleAnswer(q)) {
      const local: string = await OnDeviceChat.ask(q, Store.elderContext(), role, history);
      if (local.length > 0) {
        answer = local;
        engine = 'llm';
      } else if (DoubaoConfig.configured()) {
        const cloud: string = await DoubaoService.ask(q, Store.elderContext(), role, history);
        if (cloud.length > 0) {
          answer = cloud;
          engine = 'cloud';
        }
      }
    }
    // 给这句回答记下"聊的是哪件事";端侧/云端大模型自己带上下文,不用记
    const topic: string = engine === 'rule' ? (handled ? FollowUp.topicOfResult(res) : FollowUp.topicOfAnswer(answer, q)) : '';
    const out: BrainReply = {
      text: answer, res: res, handled: handled, engine: engine, topic: topic, waiting: null
    };
    return out;
  }

  // 执行消息上的一个按钮(页面上点了它,或者使用者回了"好")
  static async tap(b: ChatButton, role: string, hooks: BrainHooks, voice: boolean = false): Promise<BrainReply | null> {
    let res: AgentResult | null = Store.runNudgeButton(b);
    if (res !== null && res.confirm !== undefined) {
      const plan: AgentConfirm = res.confirm;
      if (voice) {
        AssistantBrain.waiting = { plan: plan, question: '', button: b, role: role, at: Date.now() };
        const asked: BrainReply = AssistantBrain.say(AssistantBrain.askConfirm(plan));
        asked.waiting = plan;
        return asked;
      }
      if (await hooks.confirm(plan)) {
        res = Store.runNudgeButton(b, true);
      } else {
        return AssistantBrain.say(`好的，已取消，没有执行「${plan.title}」。`, '', '');
      }
    }
    if (res === null) {
      return null;
    }
    return AssistantBrain.fromResult(res.reply, res);
  }

  // 口头确认时的问法:把确认卡上的内容念出来
  private static askConfirm(plan: AgentConfirm): string {
    return `${plan.title}是需要先确认的操作。${plan.targetLabel}：${plan.target}。${plan.effect}` +
      '确认请说“确认”，不做请说“取消”。';
  }

  // 口头说"确认":比"好 / 要"多认几个"确认 / 确定 / 执行"
  private static isConfirmYes(q: string): boolean {
    if (FollowUp.isYesText(q)) {
      return true;
    }
    const s: string = q.replace(/[，。！？,.!?、\s]/g, '');
    return s === '确认' || s === '确认吧' || s === '确认执行' || s === '确定' || s === '确定的' || s === '执行' ||
      s === '执行吧' || s === '继续' || s === '可以执行';
  }

  // 只是回一句话(追问、取消……):没有动作卡。engine 空串 = 页面上不标出处
  private static say(text: string, topic: string = '', engine: string = 'rule'): BrainReply {
    const out: BrainReply = { text: text, res: { reply: '' }, handled: false, engine: engine, topic: topic, waiting: null };
    return out;
  }

  // 工具动作的结果:有 actionTitle 就画成"已执行"的动作卡,不标出处
  private static fromResult(text: string, res: AgentResult): BrainReply {
    const handled: boolean = res.actionTitle !== undefined && res.actionTitle.length > 0;
    const out: BrainReply = {
      text: text, res: res, handled: handled, engine: 'rule',
      topic: handled ? FollowUp.topicOfResult(res) : FollowUp.topicOfAnswer(text, ''), waiting: null
    };
    return out;
  }

  // 给调用方兜底用:出错时的一句回话(不让使用者干等)
  static failure(e: Object): BrainReply {
    const err = e as BusinessError;
    hilog.error(DOMAIN, TAG, 'think failed: %{public}d %{public}s', err.code ?? 0, err.message ?? '');
    return AssistantBrain.say('刚才没答上来，请您再说一遍。', '', '');
  }
}
