// 追问接上一句(端侧多轮:不联网、不要 Key)。
// 规则问答靠关键词认话题,"那要紧吗""那怎么办""怎么吃"这类短追问不含关键词,原来会落到"知识库暂未收录"。
// 这里给每条回答记下"聊的是哪件事"(ChatMsg.topic),下一句是追问时就按那件事接着答;
// 只认当前这位老人的最后一条回答:切换老人、或者中间隔了别的话,都不往前硬接。
import { AgentResult, Store } from './Store';
import { Alert, ChatButton, ChatMsg, Medication } from './Model';

export interface LastTopic {
  code: string;    // 话题标识:bp / alert / dizzy …;med:药名 表示某一种药,unk:药名 表示问了药库里没有的药
  drug: string;    // code 里带的药名(没有则空串)
  text: string;    // 上句回答原文(复述用)
}

export interface FollowUpReply {
  text: string;
  topic: string;   // 追问回答完,话题还是原来那个
}

export class FollowUp {
  // 回答原话 → 话题。按规则问答的说法来认,认不出就是空串(规则先后顺序怎么调,都不会把事认错)
  private static SIG_WORDS: string[] = [
    '颐养四季一直陪着您', '不客气', '今日情况：', '血压波动', '体位性低血压', '胸闷、心慌或气短', '控糖建议', '控血脂要点',
    '感冒咳嗽期间', '关节与腰腿保养', '缓解便秘', '胃部不适', '老人喝水讲究', '若不慎摔倒', '今天已服药',
    '先别紧张', '居家安全状况', '最近脉率', '温和运动', '漏服药品', '测血压标准做法', '老年慢病饮食原则',
    '属于发热', '助眠建议', '最新血压'
  ];
  private static SIG_CODES: string[] = [
    '', '', 'status', 'dizzy', 'dizzy', 'chest', 'sugar', 'fat',
    'cold', 'joint', 'constip', 'stomach', 'water', 'fall', 'medplan',
    'bp', 'alert', 'hr', 'exercise', 'missed', 'measure', 'diet',
    'fever', 'sleep', 'bp'
  ];
  // 句子里带着这些词,说明它自己说清了在问哪件事(如"血压要紧吗""头还在晕怎么办"),不算追问,照常走规则问答
  private static TOPIC_WORDS: string[] = [
    '血压', '心率', '脉搏', '脉率', '头', '晕', '睡', '血糖', '血脂', '胆固醇', '告警', '安全', '燃气', '明火',
    '跌倒', '摔', '滑', '感冒', '咳嗽', '喉咙', '嗓子', '发烧', '发热', '体温', '胃', '肚子', '便秘', '腰', '腿',
    '关节', '抽筋', '胸', '心慌', '心悸', '气短', '运动', '散步', '药', '老人', '奶奶', '爷爷'
  ];

  // 这句话是不是在追问上一句。是 → 按上一个话题作答;不是 → 返回 null(照常走关键词指令 / 规则问答)
  static answer(q: string, history: ChatMsg[]): FollowUpReply | null {
    const core: string = FollowUp.core(q);
    const kind: string = FollowUp.kind(core);
    if (kind === '') {
      return null;
    }
    const reply: FollowUpReply = { text: '', topic: '' };
    if (kind === 'ack') {           // "好的""谢谢"不用接话题
      reply.text = FollowUp.ackReply(core);
      return reply;
    }
    const last: ChatMsg | null = FollowUp.lastBot(history);
    if (last === null) {
      return null;
    }
    const t: LastTopic | null = FollowUp.topicOfMsg(last);
    if (kind === 'repeat') {
      reply.text = `我再说一遍：${last.text}`;
      reply.topic = t === null ? '' : t.code;
      return reply;
    }
    if (t === null) {
      return null;
    }
    reply.topic = t.code;
    if (kind === 'status') {        // 家人问"那他呢":报一下整体情况
      reply.text = Store.ask('今天情况怎么样');
      return reply;
    }
    reply.text = FollowUp.onTopic(kind, t);
    return reply.text.length > 0 ? reply : null;
  }

  // 最近的一条回答(不是回答的句子跳过);没有返回 null
  static lastBot(history: ChatMsg[]): ChatMsg | null {
    for (let i = history.length - 1; i >= 0; i--) {
      if (history[i].role === 'bot' && history[i].text.length > 0) {
        return history[i];
      }
    }
    return null;
  }

  // 智能体刚问了"要我…吗"(回答上还挂着按钮),这句"好/要"就是点它给的第一个按钮;不是肯定回答返回 null
  static yesButton(last: ChatMsg, q: string): ChatButton | null {
    if (!FollowUp.isYes(FollowUp.core(q))) {
      return null;
    }
    for (const b of last.buttons ?? []) {
      if (b.act !== 'dismiss') {
        return b;
      }
    }
    return null;
  }

  // 这句话是不是在说"好 / 要 / 可以"(口头确认高风险动作时也用它,见 AssistantBrain)
  static isYesText(q: string): boolean {
    return FollowUp.isYes(FollowUp.core(q));
  }

  static isDismiss(q: string): boolean {
    const core: string = FollowUp.core(q);
    return core === '不用' || core === '不用了' || core === '不要' || core === '不了' || core === '算了' ||
      core === '先不用' || core === '暂时不用' || core === '先不用了' || core === '不用啦';
  }

  // 这条回答聊的是哪件事:优先看回答上记的话题,再看是不是智能体主动开口的那句
  static topicOfMsg(m: ChatMsg): LastTopic | null {
    let code: string = m.topic ?? '';
    if (code.length === 0 && m.proactive !== undefined && m.proactive.length > 0) {
      code = m.proactive === 'bp' ? 'bp' : (m.proactive === 'sec' ? 'alert' : FollowUp.nudgeMed(m));
    }
    if (code.length === 0) {
      return null;
    }
    const t: LastTopic = { code: code, drug: '', text: m.text };
    if (code.indexOf('med:') === 0 || code.indexOf('unk:') === 0) {
      t.drug = code.substring(4);
    }
    return t;
  }

  // 规则问答的回答 → 话题(给回答打标记用);question 是问的那句话,用来把话题认准;认不出返回空串
  static topicOfAnswer(answer: string, question: string = ''): string {
    if (answer.length === 0 || answer.indexOf('暂未收录') >= 0) {
      return '';
    }
    const quoted: string = FollowUp.quoted(answer);
    if (quoted.length > 0 && (answer.indexOf('常规剂量') >= 0 || answer.indexOf('的用药计划里') >= 0)) {
      return `med:${quoted}`;
    }
    if (quoted.length > 0 && answer.indexOf('还没有收录进端侧药库') >= 0) {
      return `unk:${quoted}`;
    }
    for (let i = 0; i < FollowUp.SIG_WORDS.length; i++) {
      if (answer.indexOf(FollowUp.SIG_WORDS[i]) >= 0) {
        return FollowUp.refine(FollowUp.SIG_CODES[i], question);
      }
    }
    return '';
  }

  // "血压怎么样"问的是血压,只是规则问答先按"整体情况"那条答了:只问了一件事时,按问的把它认准
  private static refine(code: string, question: string): string {
    if (code !== 'status' || question.length === 0) {
      return code;
    }
    const aboutBp: boolean = question.indexOf('血压') >= 0;
    const aboutMed: boolean = question.indexOf('药') >= 0 || question.indexOf('吃') >= 0;
    const aboutAlert: boolean = question.indexOf('告警') >= 0 || question.indexOf('安全') >= 0 || question.indexOf('环境') >= 0;
    if (aboutBp && !aboutMed && !aboutAlert) {
      return 'bp';
    }
    if (aboutMed && !aboutBp && !aboutAlert) {
      return 'medplan';
    }
    if (aboutAlert && !aboutBp && !aboutMed) {
      return 'alert';
    }
    return 'status';
  }

  // 工具执行结果 → 话题:记了血压就聊血压,别的工具动作不挂话题
  static topicOfResult(res: AgentResult): string {
    const all: string = `${res.actionTitle ?? ''} ${res.reply ?? ''}`;
    if (all.indexOf('血压') >= 0) {
      return 'bp';
    }
    if (all.indexOf('风险评估') >= 0) {
      return 'status';
    }
    if (all.indexOf('用药打卡') >= 0 || all.indexOf('服药提醒') >= 0) {
      return 'medplan';
    }
    return '';
  }

  // ---------- 按话题作答 ----------
  private static onTopic(kind: string, t: LastTopic): string {
    const topic: string = t.code.indexOf('med:') === 0 ? 'med' : t.code;
    if (kind === 'sev') {
      return FollowUp.severity(topic);
    }
    if (kind === 'advice') {
      return FollowUp.advice(topic, t.text);
    }
    if (kind === 'cause') {
      return FollowUp.cause(topic);
    }
    // "怎么吃":问的是上一种药,直接用药库 / 用药计划里的准确说法
    if (topic === 'med') {
      return FollowUp.usage(t.drug);
    }
    if (t.code.indexOf('unk:') === 0) {
      return `「${t.drug}」的用法我这边没有收录，不能凭空告诉您。请按药盒说明书或者医生处方来吃，拿不准就问社区医生、药师。`;
    }
    if (topic === 'medplan') {
      const meds: Medication[] = (AppStorage.get('meds') as Medication[]) ?? [];
      return meds.length === 1 ? FollowUp.usage(meds[0].name) : Store.ask('今天用药了吗');
    }
    return '';     // 其余话题的"怎么吃"交给规则问答(答的是饮食)
  }

  private static severity(topic: string): string {
    if (topic === 'bp') {
      const bp: string = Store.lastBp();
      if (Store.lastAbnormal()) {
        return `${FollowUp.who()}最新一次血压是 ${bp}，偏高。偶尔一次偏高先别慌：安静坐着休息 10 分钟再测一次。` +
          '如果还是高（收缩压 ≥160），或者有头晕、胸闷，就要尽快就医，并且告诉家人。';
      }
      return `${FollowUp.who()}最新一次血压是 ${bp}，在正常范围，不用太担心。每天按时吃药、吃得清淡少盐，坚持量血压就好。`;
    }
    if (topic === 'med') {
      return '药得按医生定的时间和剂量吃，不能自己加量、减量或者停掉。如果吃错了量，或者吃完有明显不舒服，要马上告诉家人，严重的直接去医院。';
    }
    if (topic === 'alert') {
      const pending: Alert[] = Store.pendingAlerts();
      if (pending.length > 0) {
        return `要紧。现在还有 ${pending.length} 条告警没处理：「${pending[0].content}」。先确认老人是否安全，拿不准就打个电话，或者上门看看。`;
      }
      return '现在没有未处理的告警，不用太担心。老人手机桌面上可以放一张“紧急呼救”卡片，老人一点，家人就会收到提醒。';
    }
    if (topic === 'chest') {
      return '要紧！胸闷、胸痛、心慌不能硬撑。先停下手里的活动，安静坐着。5 分钟还不缓解，或者出大汗、左肩背疼，马上点桌面上的「紧急呼救」卡片并拨打 120。';
    }
    if (topic === 'dizzy') {
      const bp: string = Store.lastBp();
      if (Store.lastAbnormal()) {
        return `最近血压 ${bp} 偏高，头晕可能和血压有关，不能大意。先坐下或者半躺着休息，10 分钟后复测血压；` +
          '如果一直晕，或者看东西模糊、说话不清，要马上求助就医。';
      }
      return `先别慌，${FollowUp.who()}最近血压 ${bp} 平稳，多半是起得太猛或者没休息好。慢坐片刻、喝点温水；` +
        '如果一直不缓解，或者伴恶心、说话不清，要马上求助就医。';
    }
    if (topic === 'fall') {
      return '摔倒可大可小。要是现在还疼、起不来，或者头晕恶心，别硬撑，马上叫人，或者点桌面上的「紧急呼救」卡片；能自己起来也要慢慢来，先坐一会儿再站。';
    }
    if (topic === 'missed') {
      return '漏服一次一般不至于出大事，关键是别补双倍。离下一次服药还早，想起时就补上；快到下一次了，就跳过这次。拿不准就问医生或药师。';
    }
    return '这个一般不算急事，但也别一直拖着。如果越来越重、一直不见好，或者心里没底，就告诉家人，或者去医院看看。';
  }

  private static advice(topic: string, lastText: string): string {
    if (topic === 'bp') {
      if (Store.lastAbnormal()) {
        return '先安静休息 10 分钟，再测一次血压。平时记住三条：盐每天少于 5 克、降压药按时吃、不自己加量。收缩压一直 ≥160，或者头晕胸闷，要尽快就医。';
      }
      return '现在血压平稳，继续保持就行：吃得清淡少盐、药按时吃、每天量一次血压。';
    }
    if (topic === 'med') {
      return '按医生定的时间和剂量吃，不要自己加量、减量或者停药。漏服了也不要一次吃双倍：离下次服药还早就补上，快到下次就跳过。';
    }
    if (topic === 'alert') {
      const pending: Alert[] = Store.pendingAlerts();
      if (pending.length > 0) {
        return `先处理最要紧的那条：「${pending[0].content}」。先打电话确认老人安全，再在「告警」页标记已处理。`;
      }
      return '平时多打电话问问、提醒按时吃药。老人手机桌面上可以放一张“紧急呼救”卡片，老人一点您就会收到提醒，他的手机也会自动拨号。有告警会第一时间提醒您。';
    }
    if (topic === 'chest') {
      return '先停下手里的活动，安静坐着深呼吸，别一个人硬撑。5 分钟还不缓解，或者出大汗、左肩背疼，马上点桌面上的「紧急呼救」卡片并拨打 120。';
    }
    return `我再说一遍：${lastText}`;     // 症状、生活起居这些话题:刚才那句本身就是该怎么办
  }

  private static cause(topic: string): string {
    if (topic === 'bp') {
      if (Store.lastAbnormal()) {
        return '血压高的常见原因：盐吃多了、降压药没按时吃、没睡好、情绪激动，或者刚活动过。安静一会儿再测一次，如果还是高，再告诉家人。';
      }
      return '血压平稳，说明最近休息和用药都比较规律，这是好事，继续保持。';
    }
    if (topic === 'alert') {
      const pending: Alert[] = Store.pendingAlerts();
      if (pending.length > 0) {
        return `告警来自老人手动求助、血压偏高或者用药没打卡。这一条是：「${pending[0].content}」。先弄清楚是哪一种，再决定怎么处理。`;
      }
      return '现在没有未处理的告警。之前的记录可以在「告警」页里查看是谁、什么时候处理的。';
    }
    if (topic === 'med') {
      return '为什么吃这个药，要由医生根据病情来判断，我这边说不准。想弄明白的话，可以问开药的医生。';
    }
    return '原因可能有好几种，我这边说不准。不放心的话告诉家人，或者问问社区医生，更稳妥。';
  }

  private static usage(name: string): string {
    const hit: string = Store.ask(`${name}怎么吃`);
    if (hit.indexOf(`「${name}」`) === 0) {
      return hit;
    }
    return `「${name}」的用法我这边没有收录，不能凭空告诉您。请按药盒说明书或者医生处方来吃，拿不准就问社区医生、药师。`;
  }

  private static ackReply(core: string): string {
    if (FollowUp.hasAny(core, ['谢谢', '多谢', '辛苦'])) {
      return '不客气，有需要随时叫我。';
    }
    if (core === '好' || core === '好的' || core === '行' || core === '可以' || core === '能行') {
      return FollowUp.who() === '您'
        ? '好的。想记血压、吃药打卡或者联系家人，直接跟我说就行。'
        : '好的。想看老人的血压、提醒吃药或者打电话，直接跟我说就行。';
    }
    return '好的，我记下了。有需要随时叫我。';
  }

  // ---------- 认句子 ----------
  // 去掉标点和语气词,去掉开头的"那/这个",方便后面对照
  private static core(q: string): string {
    let s: string = q.replace(/[，。！？,.!?、；;：:\s“”"'‘’]/g, '');
    s = s.replace(/^(那个|这个|那么|那|这)/, '');
    s = s.replace(/(呢|啊|呀|哦|吧|吗|啦|呗|嘛)$/, '');
    if (s.length > 1 && s.endsWith('不')) {
      s = s.substring(0, s.length - 1);      // "要紧不""严重不"
    }
    return s;
  }

  // 句子属于哪种追问:sev 要紧吗 / advice 怎么办 / cause 为什么 / usage 怎么吃 / repeat 再说一遍 / status 他呢 / ack 好的
  private static kind(core: string): string {
    if (core.length === 0 || core.length > 12) {
      return '';
    }
    if (FollowUp.isAck(core)) {
      return 'ack';
    }
    if (FollowUp.hasAny(core, ['再说一遍', '再讲一遍', '再说一次', '再讲一次', '再重复', '重复一', '什么意思', '没听清', '没听懂', '没明白', '听不清'])) {
      return 'repeat';
    }
    if (!FollowUp.hasAny(core, FollowUp.TOPIC_WORDS)) {
      if (FollowUp.endsAny(core, ['要紧', '严重', '危险', '有问题', '有事', '没事', '碍事', '厉害', '出事', '大碍', '问题'])) {
        return 'sev';
      }
      if (FollowUp.endsAny(core, ['怎么办', '怎么处理', '怎么调理', '怎么治', '怎么做', '如何是好', '咋办']) ||
        FollowUp.hasAny(core, ['注意什么', '注意哪些', '该注意', '要注意', '什么建议'])) {
        return 'advice';
      }
      if (core.indexOf('为什么') === 0 || core.indexOf('为啥') === 0 || core.indexOf('怎么会') === 0 ||
        core.indexOf('什么原因') === 0 || core.indexOf('怎么回事') === 0) {
        return 'cause';
      }
      // (core 已去掉句尾的"呢",所以"他呢"在这里是"他")
      if (core === '他' || core === '她' || core === '他怎么样' || core === '她怎么样' ||
        core === '他还好吗' || core === '她还好吗' || core === '他还好吗') {
        return 'status';
      }
    }
    // 用法追问:句子里点了具体药名的交给规则问答按药名回答,这里只接"没点名"的
    if (!Store.preferRuleAnswer(core) &&
      FollowUp.hasAny(core, ['怎么吃', '怎么服', '怎么用', '什么时候吃', '几点吃', '吃多少', '饭前', '饭后', '空腹', '能停', '可以停',
        '副作用', '禁忌', '不良反应', '能不能一起', '能一起吃'])) {
      return 'usage';
    }
    return '';
  }

  private static isAck(core: string): boolean {
    if (core.length > 6) {
      return false;
    }
    if (/^[嗯哦哈]+$/.test(core)) {
      return true;
    }
    return core === '好' || core === '好的' || core === '好嘞' || core === '好呀' || core === '好啊' || core === '行' || core === '行的' ||
      core === '可以' || core === '知道了' || core === '知道' || core === '明白' || core === '明白了' || core === '懂了' ||
      core === '谢谢' || core === '谢谢你' || core === '多谢' || core === '辛苦' || core === '辛苦了' || core === '不用了' ||
      core === '没事了' || core === '好的谢谢' || core === 'ok' || core === 'OK' || core === '是' || core === '是的' ||
      core === '对' || core === '对的';
  }

  private static isYes(core: string): boolean {
    return core === '好' || core === '好的' || core === '好嘞' || core === '好呀' || core === '好啊' || core === '要' || core === '要的' ||
      core === '行' || core === '行的' || core === '可以' || core === '可以的' || core === '能行' || core === '嗯' || core === '是' ||
      core === '是的' || core === '对' || core === '对的' || core === '麻烦了' || core === '那就麻烦你了';
  }

  // 某种药:主动开口的消息上,"一键打卡"按钮记着是哪味药
  private static nudgeMed(m: ChatMsg): string {
    const meds: Medication[] = (AppStorage.get('meds') as Medication[]) ?? [];
    for (const b of m.buttons ?? []) {
      if (b.act === 'taken' && b.target !== undefined) {
        for (const med of meds) {
          if (med.id.toString() === b.target) {
            return `med:${med.name}`;
          }
        }
      }
    }
    return 'medplan';
  }

  private static quoted(text: string): string {
    const from: number = text.indexOf('「');
    const to: number = text.indexOf('」');
    return (from >= 0 && to > from + 1) ? text.substring(from + 1, to).trim() : '';
  }

  // 称呼:老人端说"您",家人端说老人的名字
  private static who(): string {
    return ((AppStorage.get('role') as string) ?? 'elder') === 'family' ? Store.elderName() : '您';
  }

  private static hasAny(s: string, words: string[]): boolean {
    return words.some((w: string): boolean => s.indexOf(w) >= 0);
  }

  private static endsAny(s: string, words: string[]): boolean {
    return words.some((w: string): boolean => s.endsWith(w));
  }
}
