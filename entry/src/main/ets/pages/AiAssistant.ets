// 颐安助手(老人端 / 家人端共用,亮色版):伙伴页头 + 对话(气泡、已执行的动作卡、待办的按钮)+ 底部建议问题和输入栏。
// 进页面时智能体先做一次到点检查、主动开口;远程消警/发周报/家人端SOS 执行前弹确认卡。
// 问答和办事的全过程在 common/AssistantBrain(不带界面,小艺那边的端侧智能体也用它);这里只管把结果显示出来。
// "问小艺"入口暂时没放:它引的 @kit.AgentFrameworkKit 在电脑(2in1)上没有,这一页一打开就崩。
// "颐安助手"智能体在小艺开放平台发布、填了 ID 之后,再把这里和 views/ElderHome 对 XiaoyiEntry 的引用加回来。
// 界面规则:助手气泡纯白、我的气泡品牌色;每条消息最多一个实心小按钮(待办的动作本身),其余是描边小胶囊;
// 页面底部只有一个发送的圆钮。工程里没有语音识别,所以输入栏只有文字输入 + 发送,不做“按住说话”。
import { router } from '@kit.ArkUI';
import { C, fx, gBrand, shBtn, shCard, shSm, sr } from '../common/Theme';
import { AgentConfirm, AgentResult, Store } from '../common/Store';
import { AiAskParams, ChatButton, ChatMsg } from '../common/Model';
import { AssistantBrain, BrainHooks, BrainReply } from '../common/AssistantBrain';
import { SpeechPlayer } from '../common/SpeechPlayer';
import { Ic, Orb } from '../common/Ui';
import { FitFrame } from '../common/Fit';
import { CircleBtn, Glow, Pill, Tile } from '../common/Kit';
import { goMainTab, sheetAt, SubPage } from '../common/Dash';
import { NAV_ITEMS as ELDER_NAV } from './ElderMain';
import { NAV_ITEMS as FAMILY_NAV } from './FamilyMain';

// 描边的小胶囊:底部一排建议问题
@Component
struct AiChip {
  @Prop label: string = '';
  onTap: () => void = (): void => {
  };

  build() {
    Text(this.label)
      .fontSize(sr(15, 14))
      .fontWeight(FontWeight.Bold)
      .fontColor(C.PRIMARY_DK)
      .maxLines(1)
      .padding({ left: sr(14, 12), right: sr(14, 12), top: sr(9, 8), bottom: sr(9, 8) })
      .backgroundColor(C.RAISED)
      .border({ width: 1.5, color: C.LINE })
      .borderRadius(999)
      .flexShrink(0)
      .onClick(() => {
        this.onTap();
      })
  }
}

// 品牌色渐变的圆钮:输入栏右侧的“发送”
@Component
struct AiRoundBtn {
  @Prop icon: string = '';
  onTap: () => void = (): void => {
  };

  build() {
    Row() {
      Ic({ name: this.icon, sz: fx(20), color: C.WHITE, sw: 2.4 })
    }
    .width(sr(44, 40))
    .height(sr(44, 40))
    .justifyContent(FlexAlign.Center)
    .borderRadius(999)
    .linearGradient(gBrand())
    .shadow(shBtn())
    .flexShrink(0)
    .onClick(() => {
      this.onTap();
    })
  }
}

// 状态:一个点加一个词。Kit 的 St 只有 ok / warn / muted,这里的消息还要标“紧急”(danger)
@Component
struct AiStateDot {
  @Prop text: string = '';
  @Prop kind: string = 'muted';    // ok / warn / danger / muted

  private wordColor(): ResourceColor {
    if (this.kind === 'ok') {
      return C.OK;
    }
    if (this.kind === 'warn') {
      return C.ORANGE_TX;
    }
    if (this.kind === 'danger') {
      return C.SOS_TX;
    }
    return C.MUTED;
  }

  private dotColor(): ResourceColor {
    if (this.kind === 'ok') {
      return C.OK;
    }
    if (this.kind === 'warn') {
      return C.WARN_BAR;
    }
    if (this.kind === 'danger') {
      return C.SOS;
    }
    return C.DOT_OFF;
  }

  build() {
    Row({ space: sr(6, 5) }) {
      Column()
        .width(sr(8, 7))
        .height(sr(8, 7))
        .borderRadius(999)
        .backgroundColor(this.dotColor())
      Text(this.text)
        .fontSize(sr(14, 12))
        .fontWeight(FontWeight.Bold)
        .fontColor(this.wordColor())
        .maxLines(1)
    }
    .alignItems(VerticalAlign.Center)
    .flexShrink(0)
  }
}

@Entry
@Component
struct AiAssistant {
  @StorageLink('role') role: string = 'elder';
  @StorageLink('fitAreaW') areaW: number = 0;   // 页面可用宽度(vp):够宽时确认卡限宽(见 common/Dash 的 sheetAt)
  @StorageLink('chats') chats: ChatMsg[] = [];
  @State inputText: string = '';
  @State isThinking: boolean = false;   // 等待智能体处理中
  // 高风险动作确认卡(半模态):confirmShow 控制显隐,confirmPlan 是卡上展示的内容
  @State confirmShow: boolean = false;
  @State confirmPlan: AgentConfirm = { tool: '', title: '', targetLabel: '', target: '', effect: '' };
  private confirmResolve: ((ok: boolean) => void) | null = null;   // 正等着确认结果的那次执行
  private scroller: Scroller = new Scroller();
  private pendingScroll: boolean = false;   // 进页面时就该滚到底(主动开口的消息在底部)

  // 根据当前角色返回可执行快捷指令:既能提问,也能一句话直接代办业务动作
  private quickPrompts(): string[] {
    if (this.role === 'family') {
      return [
        '总结今日风险',
        '把周报发给家人',
        '提醒奶奶吃药',
        '奶奶吃药了吗',
        '最近血压正常吗'
      ];
    }
    return ['记血压 136 84 脉率 76', '午饭的药吃了', '给女儿打电话', '发送服药提醒', '头晕怎么办'];
  }

  aboutToAppear(): void {
    Store.init();
    // 从添加药品页"问 AI 这药怎么吃"进来:带药名的问题预填进输入框(只预填,等用户点发送)
    this.inputText = this.prefill();
    this.deliverProactive();
  }

  aboutToDisappear(): void {
    SpeechPlayer.stop();
    this.settleConfirm(false);   // 页面都退了,别让等确认的那次执行一直挂着
  }

  // 路由参数 ask:其他页面想让智能体页预填到输入框的问题;没有就返回空串
  private prefill(): string {
    try {
      const params: AiAskParams = router.getParams() as AiAskParams;
      return params?.ask ?? '';
    } catch (e) {
      return '';
    }
  }

  // 智能体主动开口:进页面时做一次到点检查,有事就直接往对话里插一条(安防告警同时朗读出来)
  private deliverProactive(): void {
    const msg: ChatMsg | null = Store.proactiveCheck(this.role);
    if (msg === null) {
      return;
    }
    this.chats = this.chats.concat([msg]);
    if (msg.proactive === 'sec') {
      SpeechPlayer.speakLines([msg.text], () => {}, () => {});
    }
    this.scrollToBottom();
  }

  // 最近几轮对话,给大模型和追问当上下文(取法在 AssistantBrain.historyOf:只取当前这位老人的)
  private recentHistory(elderId: string): ChatMsg[] {
    return AssistantBrain.historyOf(elderId);
  }

  // 智能体要做高风险动作时,页面这边要做的事:弹确认卡;等使用者点的时候先收起"思考中"
  private brainHooks(): BrainHooks {
    const hooks: BrainHooks = {
      confirm: async (plan: AgentConfirm): Promise<boolean> => {
        this.isThinking = false;
        const ok: boolean = await this.confirmAction(plan);
        this.isThinking = true;
        return ok;
      },
      beforeTap: (m: ChatMsg): void => {
        this.removeButtons(m);
      }
    };
    return hooks;
  }

  // 弹出高风险动作确认卡,等用户点"确认执行"(true)或取消/下滑关闭(false)
  private confirmAction(plan: AgentConfirm): Promise<boolean> {
    this.settleConfirm(false);   // 上一张还没关就先按取消处理,别让那次执行一直挂着
    this.confirmPlan = plan;
    return new Promise<boolean>((resolve: (ok: boolean) => void) => {
      this.confirmResolve = resolve;
      this.confirmShow = true;
    });
  }

  // 关掉确认卡并把结果交给等着的执行;卡被下滑/点关闭时也走这里(按取消处理)
  private settleConfirm(ok: boolean): void {
    const resolve: ((ok: boolean) => void) | null = this.confirmResolve;
    this.confirmResolve = null;
    this.confirmShow = false;
    if (resolve !== null) {
      resolve(ok);
    }
  }

  private sendInput(): void {
    const q: string = this.inputText.trim();
    this.inputText = '';
    this.ask(q);
  }

  // 主动开口的消息角标:让人一眼看出这句是智能体先说的,不是在回答谁
  private proactiveLabel(kind: string): string {
    if (kind === 'sec') { return '主动播报 · 安防告警'; }
    if (kind === 'bp') { return '主动提醒 · 血压偏高'; }
    return '主动提醒 · 该吃药了';
  }

  // 主动开口的消息标什么颜色:安防告警 = 紧急,血压偏高 = 留意,该吃药了 = 灰
  private proactiveKind(kind: string): string {
    if (kind === 'sec') { return 'danger'; }
    if (kind === 'bp') { return 'warn'; }
    return 'muted';
  }

  // 已执行动作的状态颜色:ok 绿 / warn 琥珀 / danger 红,其它灰
  private stateKind(kind: string): string {
    if (kind === 'ok') { return 'ok'; }
    if (kind === 'warn') { return 'warn'; }
    if (kind === 'danger') { return 'danger'; }
    return 'muted';
  }

  // 已执行动作卡左边的图标
  private actionIcon(kind: string): string {
    if (kind === 'warn') { return 'warn'; }
    if (kind === 'danger') { return 'alert'; }
    return 'checkc';
  }

  // 这条消息上的按钮里哪个是实心的:最多一个,是待办的动作本身;"暂不用"是描边。
  // (以前"远程消警"也是描边;燃气 / 明火告警下线后这个按钮一起去掉了)
  private solidIndex(m: ChatMsg): number {
    if (m.buttons === undefined) {
      return -1;
    }
    for (let i = 0; i < m.buttons.length; i++) {
      if (m.buttons[i].act !== 'dismiss') {
        return i;
      }
    }
    return -1;
  }

  // 按钮的样子:吃药打卡是用药绿,紧急的是红,其它是品牌蓝;"暂不用"是描边
  private btnKind(m: ChatMsg, b: ChatButton, idx: number): string {
    if (idx !== this.solidIndex(m)) {
      return 'line';
    }
    if (b.act === 'taken') {
      return 'med';
    }
    return m.actionKind === 'danger' ? 'sos' : 'brand';
  }

  // topic:这句回答聊的是哪件事(bp / med:药名 …),下一句是追问时接着答
  private pushBot(text: string, res?: AgentResult, engine: string = '', topic: string = ''): void {
    const bot: ChatMsg = {
      role: 'bot',
      text: text,
      actionTitle: res?.actionTitle,
      actionBadge: res?.actionBadge,
      actionKind: res?.actionKind,
      actionDetail: res?.actionDetail,
      elderId: Store.activeElderId(),
      engine: engine,
      topic: topic.length > 0 ? topic : undefined
    };
    this.chats = this.chats.concat([bot]);
  }

  // 回答出处:一眼看出这句是端侧大模型、云端大模型,还是端侧规则问答答的
  private engineLabel(engine: string): string {
    if (engine === 'llm') { return '端侧大模型 · 离线'; }
    if (engine === 'cloud') { return '云端大模型'; }
    return '端侧知识库';
  }

  // 对话区滚到底:新消息在底部。等布局更新后再滚;页面刚进来 Scroller 可能还没挂到 Scroll 上,
  // 由 Scroll 的 onAppear 兜底补滚一次(pendingScroll 滚过才清)
  private scrollToBottom(): void {
    this.pendingScroll = true;
    setTimeout(() => {
      this.scroller.scrollEdge(Edge.Bottom);
    }, 60);
  }

  private async ask(q: string, speakReply: boolean = false): Promise<void> {
    if (q.length === 0) { return; }
    // 先留好历史快照(当前这句下面才追加),追问和端侧/云端大模型都靠它接住"那要紧吗"这类话
    const elderId: string = Store.activeElderId();
    const history: ChatMsg[] = this.recentHistory(elderId);
    const mine: ChatMsg = { role: 'me', text: q, elderId: elderId };
    this.chats = this.chats.concat([mine]);
    this.scrollToBottom();
    Store.heartbeat(`智能体 · ${q}`);
    this.isThinking = true;

    // 答话 / 办事 / 确认都在 AssistantBrain 里;回一句"好"等于点上一句给的按钮,回"不用了"就是收起
    let reply: BrainReply | null = null;
    try {
      reply = await AssistantBrain.think(q, this.role, history, this.brainHooks());
    } catch (e) {
      reply = AssistantBrain.failure(e);
    }
    this.isThinking = false;
    if (reply === null) {
      return;
    }

    this.pushBot(reply.text, reply.res, reply.handled ? '' : reply.engine, reply.topic);
    // 把这次问答/执行同步投递给对方端
    Store.sendAiChat(q, reply.text);
    // 若通过语音提问,或工具执行结果本身就是一条语音提醒(如服药提醒),自动朗读回答
    if ((speakReply || reply.res.voice === true) && reply.text.length > 0) {
      SpeechPlayer.speakLines([reply.text], () => {}, () => {});
    }
    this.scrollToBottom();
  }

  // 点主动开口消息上的按钮:先摘掉按钮(防连点,也免得事后还能点),再执行
  private async tapButton(m: ChatMsg, b: ChatButton): Promise<void> {
    this.removeButtons(m);
    if (b.act === 'dismiss') {
      return;
    }
    this.isThinking = true;
    let reply: BrainReply | null = null;
    try {
      reply = await AssistantBrain.tap(b, this.role, this.brainHooks());
    } catch (e) {
      reply = AssistantBrain.failure(e);
    }
    this.isThinking = false;
    if (reply === null) {
      return;
    }
    this.pushBot(reply.text, reply.res);
    this.scrollToBottom();
  }

  // 去掉这条消息上的按钮:ArkTS 不支持对象展开,逐字段拷贝一份不带 buttons 的
  private removeButtons(m: ChatMsg): void {
    const id: string | undefined = m.id;
    this.chats = this.chats.map((c: ChatMsg): ChatMsg => {
      if (c.id === undefined || c.id !== id || c.buttons === undefined) {
        return c;
      }
      return {
        role: c.role, text: c.text, kind: c.kind, fromRole: c.fromRole, time: c.time, read: c.read, id: c.id,
        actionTitle: c.actionTitle, actionBadge: c.actionBadge, actionKind: c.actionKind, actionDetail: c.actionDetail,
        elderId: c.elderId, proactive: c.proactive, engine: c.engine, topic: c.topic
      };
    });
  }

  // ==================== 界面 ====================

  // 页头:伙伴形象 + 标题 + "问小艺"(智能体发布了才有)+ 右上角白色圆钮(关闭 = 返回上一页)
  @Builder
  header() {
    Row({ space: sr(12, 10) }) {
      Orb({ sz: fx(46) })
      Column({ space: sr(2, 2) }) {
        Text('颐安助手')
          .fontSize(sr(23, 21))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.TEXT)
          .maxLines(1)
        Text('说一句话就能办')
          .fontSize(sr(14, 13))
          .fontWeight(FontWeight.Medium)
          .fontColor(C.MUTED)
          .maxLines(1)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      CircleBtn({
        icon: 'x', kind: 'white', d: 40, onTap: () => {
          router.back();
        }
      })
    }
    .width('100%')
    .padding({ left: sr(16, 14), right: sr(16, 14), top: sr(10, 8), bottom: sr(8, 6) })
  }

  // 本周健康解读:固定在页头下方的一条(主动服务,一进页面就看得到)。设计稿的助手页没画这张卡,
  // 但对话区一打开就滚到底部,收进对话里等于看不到了,所以留在这里,不带按钮
  @Builder
  weeklyStrip() {
    Row() {
      Column({ space: sr(3, 2) }) {
        Row({ space: sr(6, 5) }) {
          Ic({ name: 'spark', sz: sr(16, 14), color: C.PRIMARY, sw: 2 })
          Text('本周健康解读')
            .fontSize(sr(13, 12))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.PRIMARY)
        }
        .alignItems(VerticalAlign.Center)
        Text(Store.weeklySummary())
          .fontSize(sr(16, 15))
          .fontColor(C.TEXT)
          .lineHeight(sr(23, 21))
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Text('可以直接吩咐：录血压、吃药打卡、打电话、发周报')
          .fontSize(sr(13, 12))
          .fontColor(C.MUTED)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      .padding({ left: sr(14, 12), right: sr(14, 12), top: sr(10, 8), bottom: sr(10, 8) })
      .backgroundColor(C.CARD)
      .borderRadius(fx(18))
      .shadow(shSm())
    }
    .width('100%')
    .padding({ left: sr(16, 14), right: sr(16, 14), bottom: sr(4, 3) })
  }

  // 我说的话:品牌色渐变的气泡,靠右
  @Builder
  mineRow(m: ChatMsg) {
    Row() {
      Blank()
      Text(m.text)
        .fontSize(sr(18, 16))
        .fontWeight(FontWeight.Bold)
        .fontColor(C.WHITE)
        .lineHeight(sr(27, 24))
        .constraintSize({ maxWidth: '80%' })
        .padding({ left: sr(15, 14), right: sr(15, 14), top: sr(12, 10), bottom: sr(12, 10) })
        .borderRadius({ topLeft: fx(20), topRight: fx(6), bottomLeft: fx(20), bottomRight: fx(20) })
        .linearGradient(gBrand())
        .shadow(shBtn())
    }
    .width('100%')
  }

  // 已执行的动作卡:左边图标块,右边动作名 + 状态(一个点加一个词)+ 详情
  @Builder
  actionCard(m: ChatMsg) {
    Row({ space: sr(10, 9) }) {
      Tile({ icon: this.actionIcon(m.actionKind ?? 'primary'), d: 36 })
      Column({ space: sr(3, 2) }) {
        Text(m.actionTitle ?? '')
          .fontSize(sr(16, 15))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.TEXT)
          .lineHeight(sr(22, 19))
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Row({ space: sr(8, 6) }) {
          if (m.actionBadge && m.actionBadge.length > 0) {
            AiStateDot({ text: m.actionBadge, kind: this.stateKind(m.actionKind ?? 'primary') })
          }
          if (m.actionDetail && m.actionDetail.length > 0) {
            Text(m.actionDetail)
              .fontSize(sr(12, 11))
              .fontColor(C.MUTED)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
          }
        }
        .alignItems(VerticalAlign.Center)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
    .padding({ left: sr(12, 10), right: sr(12, 10), top: sr(9, 8), bottom: sr(9, 8) })
    .backgroundColor(C.CARD)
    .borderRadius(fx(18))
    .shadow(shCard())
  }

  // 助手说的话:纯白气泡;下面依次是已执行的动作卡、待办的按钮、出处和“朗读”
  @Builder
  botRow(m: ChatMsg) {
    Row({ space: sr(8, 7) }) {
      Orb({ sz: fx(28) })
      Column({ space: sr(6, 5) }) {
        // 主动开口的消息:先标一句这是什么(一个点加一个词)
        if (m.proactive !== undefined && m.proactive.length > 0) {
          AiStateDot({ text: this.proactiveLabel(m.proactive), kind: this.proactiveKind(m.proactive) })
        }
        Text(m.text)
          .fontSize(sr(18, 16))
          .fontColor(C.TEXT)
          .lineHeight(sr(27, 24))
          .constraintSize({ maxWidth: '100%' })
          .padding({ left: sr(15, 14), right: sr(15, 14), top: sr(12, 10), bottom: sr(12, 10) })
          .backgroundColor(C.CARD)
          .borderRadius({ topLeft: fx(6), topRight: fx(20), bottomLeft: fx(20), bottomRight: fx(20) })
          .shadow(shSm())
        if (m.actionTitle && m.actionTitle.length > 0) {
          this.actionCard(m)
        }
        // 主动开口消息附带的待执行按钮(点过即从消息上移除):最多一个实心,其余描边
        if (m.buttons !== undefined && m.buttons.length > 0) {
          Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
            ForEach(m.buttons, (b: ChatButton, bi: number) => {
              Pill({
                label: b.label,
                kind: this.btnKind(m, b, bi),
                small: true,
                onTap: () => {
                  this.tapButton(m, b);
                }
              })
                .margin({ right: sr(8, 7), bottom: sr(8, 7) })
            }, (b: ChatButton) => `${b.act}-${b.label}`)
          }
          .width('100%')
        }
        // 气泡下的小字:回答出处(工具执行的不标)+ 朗读这一句
        Row({ space: sr(10, 8) }) {
          if (m.engine !== undefined && m.engine.length > 0) {
            Text(this.engineLabel(m.engine))
              .fontSize(sr(12, 11))
              .fontWeight(FontWeight.Medium)
              .fontColor(C.MUTED)
              .maxLines(1)
          }
          Row({ space: sr(4, 3) }) {
            Ic({ name: 'volume', sz: sr(14, 13), color: C.PRIMARY_DK, sw: 2.2 })
            Text('朗读')
              .fontSize(sr(12, 11))
              .fontWeight(FontWeight.Bold)
              .fontColor(C.PRIMARY_DK)
          }
          .alignItems(VerticalAlign.Center)
          .onClick(() => {
            SpeechPlayer.speakLines([m.text], () => {}, () => {});
          })
        }
        .alignItems(VerticalAlign.Center)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }

  // 等智能体回答的时候
  @Builder
  thinkingRow() {
    Row({ space: sr(8, 7) }) {
      Orb({ sz: fx(28) })
      Row({ space: sr(8, 7) }) {
        LoadingProgress().width(sr(20, 18)).height(sr(20, 18)).color(C.PRIMARY)
        Text('正在思考…')
          .fontSize(sr(16, 14))
          .fontWeight(FontWeight.Medium)
          .fontColor(C.MUTED)
      }
      .padding({ left: sr(15, 14), right: sr(15, 14), top: sr(12, 10), bottom: sr(12, 10) })
      .backgroundColor(C.CARD)
      .borderRadius({ topLeft: fx(6), topRight: fx(20), bottomLeft: fx(20), bottomRight: fx(20) })
      .shadow(shSm())
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }

  // 底部:一排建议问题(按角色共 5 条,一行放不下,横向能滑)+ 输入栏(输入框胶囊 + 右侧一个发送的圆钮)。
  // 工程里没有语音识别,所以不做“按住说话”;文字输入后按键盘的发送键或点圆钮都是 sendInput()
  @Builder
  inputBar() {
    Column({ space: sr(10, 8) }) {
      Scroll() {
        Row({ space: sr(8, 7) }) {
          ForEach(this.quickPrompts(), (q: string) => {
            AiChip({
              label: q, onTap: () => {
                this.ask(q);
              }
            })
          }, (q: string) => q)
        }
        .padding({ left: sr(2, 2), right: sr(2, 2) })
      }
      .width('100%')
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)

      Row({ space: sr(8, 7) }) {
        TextInput({
          placeholder: this.role === 'family' ? `问问${Store.elderName()}的情况或下达指令…` : '输入健康问题或直接吩咐…',
          text: this.inputText
        })
          .fontSize(sr(17, 16))
          .fontColor(C.TEXT)
          .placeholderColor(C.CHEV)
          .backgroundColor(Color.Transparent)
          .padding({ left: 0, right: 0 })
          .height(sr(44, 40))
          .layoutWeight(1)
          .onChange((v: string) => {
            this.inputText = v;
          })
          .onSubmit(() => {
            this.sendInput();
          })
        AiRoundBtn({
          icon: 'send', onTap: () => {
            this.sendInput();
          }
        })
      }
      .width('100%')
      .padding({ left: fx(20), right: sr(6, 5), top: sr(6, 5), bottom: sr(6, 5) })
      .backgroundColor(C.RAISED)
      .borderRadius(999)
      .shadow(shCard())
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding({ left: sr(16, 14), right: sr(16, 14), top: sr(8, 6), bottom: sr(16, 14) })
  }

  // 高风险动作确认卡:把"动作 / 目标设备或接收人 / 会发生什么"摆清楚,再让用户点确认
  @Builder
  confirmRow(label: string, value: string) {
    Row({ space: sr(10, 8) }) {
      Text(label)
        .fontSize(sr(13, 12))
        .fontWeight(FontWeight.Medium)
        .fontColor(C.MUTED)
        .width(sr(76, 70))
      Text(value)
        .fontSize(sr(16, 14))
        .fontWeight(FontWeight.Bold)
        .fontColor(C.TEXT)
        .lineHeight(sr(22, 19))
        .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }

  @Builder
  confirmSheet() {
    Column({ space: sr(14, 12) }) {
      Row({ space: sr(8, 7) }) {
        Ic({ name: 'alert', sz: sr(22, 20), color: C.SOS, sw: 2.2 })
        Text('执行前请确认')
          .fontSize(sr(20, 18))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.TEXT)
      }
      .width('100%')

      Column({ space: sr(10, 8) }) {
        this.confirmRow('动作', this.confirmPlan.title)
        this.confirmRow(this.confirmPlan.targetLabel, this.confirmPlan.target)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding(sr(14, 12))
      .backgroundColor(C.RED_TINT)
      .borderRadius(fx(16))

      Text(this.confirmPlan.effect)
        .fontSize(sr(15, 14))
        .fontColor(C.TEXT)
        .lineHeight(sr(22, 20))
        .width('100%')

      // 弹层里只有一个实心按钮:确认执行(红);取消是浅底的
      Row({ space: sr(10, 8) }) {
        Pill({
          label: '取消', kind: 'ghost', onTap: () => {
            this.settleConfirm(false);
          }
        })
        Pill({
          label: '确认执行', kind: 'sos', onTap: () => {
            this.settleConfirm(true);
          }
        })
      }
      .width('100%')
      .justifyContent(FlexAlign.End)
    }
    .width('100%')
    .padding({ left: fx(22), right: fx(22), top: fx(18), bottom: fx(24) })
    .alignItems(HorizontalAlign.Start)
  }

  // 页面主体:外面套一层适配外框,平板上按手机版式等比放大(见下面的 build)
  @Builder
  pageBody() {
    // 光晕只有 220 高、按贴着页面顶部画的,所以 Stack 写明顶部对齐(默认是居中,会把光晕放到屏幕中部)
    Stack({ alignContent: Alignment.Top }) {
      Glow()
      Column() {
        this.header()
        this.weeklyStrip()

        // 对话区(新消息在底部,自动跟到底)
        Scroll(this.scroller) {
          Column({ space: sr(14, 12) }) {
            ForEach(this.chats, (m: ChatMsg, i: number) => {
              if (m.role === 'me') {
                this.mineRow(m)
              } else {
                this.botRow(m)
              }
            }, (m: ChatMsg, i: number) => `${i}-${m.role}-${m.id ?? ''}-${m.actionTitle ?? ''}-${(m.buttons ?? []).length}`)

            if (this.isThinking) {
              this.thinkingRow()
            }
          }
          .width('100%')
          .padding({ left: sr(16, 14), right: sr(16, 14), top: sr(12, 10), bottom: sr(12, 10) })
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .align(Alignment.Top)
        .onAppear(() => {
          if (this.pendingScroll) {
            this.pendingScroll = false;
            this.scroller.scrollEdge(Edge.Bottom);
          }
        })

        this.inputBar()
      }
      .width('100%')
      .height('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C.BG)
    .bindSheet($$this.confirmShow, this.confirmSheet(), sheetAt(this.areaW, {
      height: SheetSize.FIT_CONTENT,
      dragBar: true,
      showClose: false,
      backgroundColor: C.CARD,
      onDisappear: () => {
        this.settleConfirm(false);
      }
    }))
  }

  build() {
    Column() {
      FitFrame() {
        // 宽屏(平板 / 电脑):左边是主界面那条侧边导航,这一页的内容居中限宽;手机上就是原来的整页
        SubPage({
          items: this.role === 'family' ? FAMILY_NAV : ELDER_NAV,
          role: this.role,
          name: this.role === 'family' ? Store.familyName() : Store.elderName(),
          onPick: (idx: number): void => {
            goMainTab(this.role, idx);
          },
          content: (): void => { this.pageBody(); }
        })
      }
    }
    .width('100%')
    .height('100%')
  }
}
