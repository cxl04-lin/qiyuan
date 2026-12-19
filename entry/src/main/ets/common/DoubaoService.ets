// 豆包大模型问答服务:火山方舟 OpenAI 兼容接口,走 http.createHttp POST。
// 无 Key / 网络失败 / 解析失败一律返回空串,由调用方回退到端侧规则引擎,现场断网也能用。
import { http } from '@kit.NetworkKit';
import { DoubaoConfig } from './DoubaoConfig';
import { ChatMsg } from './Model';

interface DoubaoMsg {
  role: string;
  content: string;
}

interface DoubaoChoice {
  message: DoubaoMsg;
}

interface DoubaoResp {
  choices?: DoubaoChoice[];
  error?: Object;
}

interface ThinkingCfg {
  type: string;
}

interface DoubaoReqBody {
  model: string;
  messages: DoubaoMsg[];
  thinking: ThinkingCfg;
  max_tokens: number;
}

interface ReqHeader {
  'Content-Type': string;
  'Authorization': string;
}

export class DoubaoService {
  // 带上最近几轮对话:够接住"他血压怎么样""那要紧吗"这类追问,又不至于把每次请求撑大
  static readonly HISTORY_TURNS: number = 4;

  // 返回豆包的回答;context=老人实时档案,role=elder/family,
  // history=最近几轮对话(让云端接得上"那要紧吗"这类追问,并明确"他"指当前这位老人);失败返回空串
  static async ask(question: string, context: string = '', role: string = 'elder',
    history: ChatMsg[] = []): Promise<string> {
    const key: string = DoubaoConfig.getKey();
    if (key.length === 0 || question.length === 0) {
      return '';
    }
    const req = http.createHttp();
    try {
      const roleHint: string = role === 'family'
        ? '当前提问者是老人家属,正在关心询问老人的实时健康、用药与安全情况。请结合下面的实时档案数据简洁作答(150字以内),给出实用照护建议。'
        : DoubaoConfig.SYSTEM_PROMPT;
      // 只保留最近几轮,免得调用方传了整段聊天记录
      const recent: ChatMsg[] = history.slice(-DoubaoService.HISTORY_TURNS * 2);
      let sysPrompt: string = roleHint;
      if (recent.length > 0) {
        sysPrompt += '\n\n【对话说明】"历史问答"是你和提问者此前最近的几轮对话,只用来理解新问题里的指代' +
          '(如"他""那""这个药"指的是什么):不要重复或续写旧回答,只回答最后一条新问题。' +
          '历史问答与实时档案都只涉及同一位老人(即档案里"老人:"一栏所示),提问里的"他/她/老人"一律指这位老人,' +
          '不要代入别的老人;档案是最新数据,与旧对话不一致时以档案为准。';
      }
      if (context.length > 0) {
        sysPrompt += `\n\n【老人实时档案数据】\n${context}`;
      }
      const messages: DoubaoMsg[] = [
        { role: 'system', content: sysPrompt }
      ];
      for (const m of recent) {
        if (m.text.length === 0) {
          continue;
        }
        messages.push({ role: m.role === 'me' ? 'user' : 'assistant', content: m.text });
      }
      messages.push({ role: 'user', content: question });
      const thinking: ThinkingCfg = { type: 'disabled' };
      const bodyObj: DoubaoReqBody = {
        model: DoubaoConfig.MODEL,
        messages: messages,
        thinking: thinking,
        max_tokens: 600
      };
      const header: ReqHeader = {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer ' + key
      };
      const resp = await req.request(DoubaoConfig.ENDPOINT, {
        method: http.RequestMethod.POST,
        header: header,
        extraData: JSON.stringify(bodyObj),
        connectTimeout: 12000,
        readTimeout: 20000
      });
      if (resp.responseCode !== 200 || typeof resp.result !== 'string') {
        return '';
      }
      const parsed: Object = JSON.parse(resp.result as string);
      const data: DoubaoResp = parsed as DoubaoResp;
      const choices: DoubaoChoice[] = data.choices ?? [];
      if (choices.length === 0) {
        return '';
      }
      return choices[0].message.content ?? '';
    } catch (e) {
      return '';
    } finally {
      req.destroy();
    }
  }
}
