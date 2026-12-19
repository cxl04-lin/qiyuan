// 端侧大模型问答(HarmonyOS 数据增强套件 localChatModel):模型在手机本地运行,不联网、不要 Key,健康数据不出设备。
// 接口只有一个"问题"输入(没有系统提示词和角色之分),所以回答要求、老人档案、最近几轮对话都拼进同一段文字里;
// 单次提问建议不超过 4500 字节(约 1500 个汉字),超了先丢最早的对话。
// 任何失败(机型不支持 / 模型没就绪 / 超时 / 忙)一律返回空串,由调用方退回云端或端侧规则问答。
import { localChatModel } from '@kit.DataAugmentationKit';
import { AsyncCallback, BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { ChatMsg } from './Model';

const DOMAIN: number = 0x0002;
const TAG: string = 'OnDeviceChat';

export class OnDeviceChat {
  // 一次提问的内容上限(接口建议 4500 字节),留出余量
  static readonly MAX_BYTES: number = 4200;
  // 带进对话的最近几轮
  static readonly HISTORY_TURNS: number = 4;
  // 初始化(加载模型)和单次回答各等多久:超时按失败处理,不让"正在思考"一直转
  private static readonly INIT_TIMEOUT_MS: number = 20000;
  private static readonly CHAT_TIMEOUT_MS: number = 45000;
  // 初始化失败后隔多久才允许再试(比如模型还没下载完)
  private static readonly RETRY_AFTER_MS: number = 15000;

  private static ready: boolean = false;
  private static failedAt: number = 0;
  private static seq: number = 0;

  // 返回端侧模型的回答;context=老人实时档案,role=elder/family,history=最近几轮对话;不可用或失败返回空串
  static async ask(question: string, context: string = '', role: string = 'elder',
    history: ChatMsg[] = []): Promise<string> {
    if (question.trim().length === 0 || !(await OnDeviceChat.ensureReady())) {
      return '';
    }
    const prompt: string = OnDeviceChat.buildPrompt(question, context, role, history);
    OnDeviceChat.seq = (OnDeviceChat.seq + 1) % 65536;
    const info: localChatModel.QuestionInfo = { questionId: OnDeviceChat.seq, content: prompt };
    const config: localChatModel.Config = { isStream: false };
    const started: number = Date.now();
    const answer: Promise<string> = new Promise<string>((resolve: (text: string) => void, reject: (err: BusinessError) => void) => {
      let buf: string = '';
      const onAnswer: AsyncCallback<localChatModel.Answer> = (err: BusinessError, data: localChatModel.Answer) => {
        if (err) {
          reject(err);
          return;
        }
        buf += data.content ?? '';
        if (data.isFinished) {
          resolve(buf);
        }
      };
      localChatModel.chat(info, config, onAnswer).catch((e: BusinessError) => {
        reject(e);
      });
    });
    try {
      const text: string = await OnDeviceChat.timed(answer, OnDeviceChat.CHAT_TIMEOUT_MS, '');
      hilog.info(DOMAIN, TAG, 'local chat answered in %{public}d ms, %{public}d chars', Date.now() - started, text.length);
      return text.trim();
    } catch (e) {
      const err = e as BusinessError;
      hilog.error(DOMAIN, TAG, 'local chat failed: %{public}d %{public}s', err.code, err.message);
      return '';
    }
  }

  // 端侧模型是否就绪。第一次提问时才初始化(可能要现加载模型);失败后隔一段时间再试
  static async ensureReady(): Promise<boolean> {
    if (OnDeviceChat.ready) {
      return true;
    }
    if (OnDeviceChat.failedAt > 0 && Date.now() - OnDeviceChat.failedAt < OnDeviceChat.RETRY_AFTER_MS) {
      return false;
    }
    if (!canIUse('SystemCapability.DataAugmentation.LocalChatModel')) {
      hilog.info(DOMAIN, TAG, 'local chat model is not supported on this device');
      OnDeviceChat.failedAt = Date.now();
      return false;
    }
    try {
      OnDeviceChat.ready = await OnDeviceChat.timed(localChatModel.init(), OnDeviceChat.INIT_TIMEOUT_MS, false);
      hilog.info(DOMAIN, TAG, 'local chat model init: %{public}s', OnDeviceChat.ready.toString());
    } catch (e) {
      const err = e as BusinessError;
      hilog.error(DOMAIN, TAG, 'local chat model init failed: %{public}d %{public}s', err.code, err.message);
      OnDeviceChat.ready = false;
    }
    if (!OnDeviceChat.ready) {
      OnDeviceChat.failedAt = Date.now();
    }
    return OnDeviceChat.ready;
  }

  // 拼出给端侧模型的整段提问:回答要求 + 老人档案 + 最近几轮对话 + 要求 + 新问题,整体不超过 MAX_BYTES。
  // 档案最多占剩余空间的一半(过长就截短);对话从最新的一轮往前放,放不下的不带
  static buildPrompt(question: string, context: string, role: string, history: ChatMsg[]): string {
    const roleHint: string = role === 'family'
      ? '当前提问的人是老人家属,正在关心老人的健康、用药和安全,请结合档案给出实用的照护建议。'
      : '当前提问的人就是档案里的老人,请用简洁、口语化、老人听得懂的话回答。';
    const head: string = '你是居家养老健康助手。请回答最后的一个问题,用中文,150字以内。' + roleHint +
      '只能依据下面的档案和对话谈这位老人的情况,不要编造数据;' +
      '涉及用药和疾病要提醒遵医嘱、必要时就医,不编造药品剂量;' +
      '出现胸痛、呼吸困难、意识不清这类紧急情况,要提醒立即呼救或拨打120。' +
      '你不能替人办事(不能记录数据、打电话、发提醒),对方想办这类事时,告诉他直接说出指令,比如"记血压 136 84"。';
    const noteBlock: string = '\n\n【要求】对话只用来理解指代:问题里的"他/她/老人"都指档案里这位老人,不要代入别人;' +
      '只回答最后一个问题,不要重复旧回答。';
    const questionBlock: string = `\n【问题】${OnDeviceChat.oneLine(question, 300)}`;
    const ctxLabel: string = '\n\n【老人实时档案】\n';
    const dialogueLabel: string = '\n\n【最近的对话】\n';
    // 两段标题不管用不用都先算进去,留余量
    const fixedBytes: number = OnDeviceChat.utf8Len(head) + OnDeviceChat.utf8Len(noteBlock) +
      OnDeviceChat.utf8Len(questionBlock) + OnDeviceChat.utf8Len(ctxLabel) + OnDeviceChat.utf8Len(dialogueLabel);

    let ctxBlock: string = '';
    if (context.length > 0) {
      const room: number = OnDeviceChat.MAX_BYTES - fixedBytes;
      ctxBlock = ctxLabel + OnDeviceChat.clipToBytes(context, Math.max(0, Math.floor(room / 2)));
    }

    const turns: string[] = [];
    for (const m of history) {
      if (m.text.length > 0) {
        turns.push((m.role === 'me' ? '问:' : '答:') + OnDeviceChat.oneLine(m.text, 120));
      }
    }
    // 从最新的一轮(数组末尾)往前放,放不下就停,保证留下的对话是连续的
    let roomLeft: number = OnDeviceChat.MAX_BYTES - fixedBytes - OnDeviceChat.utf8Len(ctxBlock);
    const kept: string[] = [];
    for (let i = turns.length - 1; i >= 0; i--) {
      const lineBytes: number = OnDeviceChat.utf8Len(turns[i]) + (kept.length > 0 ? 1 : 0);
      if (lineBytes > roomLeft) {
        break;
      }
      kept.unshift(turns[i]);
      roomLeft -= lineBytes;
    }
    return head + ctxBlock + (kept.length > 0 ? dialogueLabel + kept.join('\n') : '') + noteBlock + questionBlock;
  }

  // 给一个 Promise 加超时:到点按 fallbackValue 处理
  private static timed<T>(p: Promise<T>, ms: number, fallbackValue: T): Promise<T> {
    const timer: Promise<T> = new Promise<T>((resolve: (v: T) => void) => {
      setTimeout(() => {
        resolve(fallbackValue);
      }, ms);
    });
    return Promise.race([p, timer]);
  }

  // 压成一行并截到 maxChars 个字
  private static oneLine(text: string, maxChars: number): string {
    const flat: string = text.replace(/\s+/g, ' ').trim();
    return flat.length > maxChars ? flat.substring(0, maxChars) + '…' : flat;
  }

  // 按字节截断(不会把一个汉字切成两半),截过就补省略号
  private static clipToBytes(text: string, maxBytes: number): string {
    if (OnDeviceChat.utf8Len(text) <= maxBytes) {
      return text;
    }
    let used: number = 0;
    let end: number = 0;
    for (let i = 0; i < text.length; i++) {
      const c: number = text.charCodeAt(i);
      const bytes: number = (c < 0x80) ? 1 : ((c < 0x800) ? 2 : ((c >= 0xD800 && c <= 0xDBFF) ? 4 : 3));
      if (used + bytes > maxBytes - 3) {
        break;
      }
      used += bytes;
      end = i + 1;
      if (bytes === 4) {
        end = ++i + 1;
      }
    }
    return text.substring(0, end) + '…';
  }

  // UTF-8 字节数(接口的上限按字节算,一个汉字 3 字节)
  static utf8Len(text: string): number {
    let n: number = 0;
    for (let i = 0; i < text.length; i++) {
      const c: number = text.charCodeAt(i);
      if (c < 0x80) {
        n += 1;
      } else if (c < 0x800) {
        n += 2;
      } else if (c >= 0xD800 && c <= 0xDBFF) {
        n += 4;
        i++;
      } else {
        n += 3;
      }
    }
    return n;
  }
}
