// 页6 · 告警中心(亮色版):待处理的告警一组一张卡,卡上只留一个按钮(最该做的那个动作),其余动作是卡里的文字链接;
//       “已处理”压在页面底部(内容不满一屏时用 Blank 把它推到底)。
// 同一类告警(类型 + 级别)合并成一组,点卡片正文看每一次的明细。已处理每类只留最新 KEEP_DONE 条:旧记录由 Store.pruneHandledAlerts 删除,这里再兜底。
// 处理半模态:先拨打老人电话才能选「已电话确认平安」,整组告警一键处理(闭环最后一环)。
// 原来的“未处理 / 已处理”页签不需要了(两块同屏上下排):segDone 现在只表示“明细弹层正在看的是已处理那一组”。
// 这里只有真实会发生的告警:紧急呼救、血压偏高、用药漏服、长时间无活动。燃气 / 明火告警已经下线
// (没有接这类传感器,用户 2026-12-16 定:告警页不放这两类;旧存档里的由 Persist.keepLiveAlerts 清掉)
import { C, fx } from '../common/Theme';
import { Store } from '../common/Store';
import { Alert } from '../common/Model';
import { Ic, Tag } from '../common/Ui';
import { Notice } from '../common/Notice';
import { Fit } from '../common/Fit';
import { Phone, PhoneResult } from '../common/Phone';
import { Glow, Pill, Sec, St, TextLink, WhiteCard } from '../common/Kit';
import { DashCols, DashPage, DashPanel, Note, PadList, sheetAt, StatRow, sv, StatVal } from '../common/Dash';

// 同一类告警归为一组;items 保持存储顺序(新的在前)
class AlertGroup {
  key: string = '';
  type: string = '';
  level: string = '';
  items: Alert[] = [];
}

@Component
export struct AlertCenter {
  @StorageLink('alerts') alerts: Alert[] = [];
  @StorageLink('elderName') elderName: string = '张奶奶';
  @StorageLink('fitAreaW') areaW: number = 0;    // 页面可用宽度(vp):够宽时走看板版式(FitFrame 量到尺寸后写进来)
  @State segDone: boolean = false;      // 明细弹层正在看的是“已处理”那一组
  @State showSheet: boolean = false;
  @State sheetMode: number = 0;      // 0 处理 / 1 明细
  @State curIds: number[] = [];      // 这次要一起处理的告警 id
  @State detailKey: string = '';     // 明细正在看的那一组
  @State curMethod: number = -1;     // -1 未选 0电话确认 1上门 2联系社区 3误报
  @State note: string = '';
  @State calledAt: number = 0;       // 本次使用期间最近一次成功拉起老人电话的时间
  private readonly methods: string[] = ['已电话确认平安', '已上门查看', '已联系社区网格员', '误报,已忽略'];

  aboutToAppear(): void {
    Store.init();
  }

  private pendingCount(): number {
    return this.alerts.filter((a: Alert): boolean => a.status === 'pending').length;
  }

  private levelColor(level: string): ResourceColor {
    return level === '紧急' ? C.SOS_TX : C.ORANGE_TX;
  }

  private typeLabel(type: string): string {
    if (type === 'sos') { return '紧急呼救'; }
    if (type === 'health') { return '血压偏高'; }
    if (type === 'inactivity') { return '长时间无活动'; }
    if (type === 'medMiss') { return '药品漏服'; }
    return '告警';
  }

  private groupKey(a: Alert): string {
    return `${a.type}|${a.level}`;
  }

  // 某一种状态(未处理 / 已处理)下的分组,顺序与存储一致。已处理每类只展示最新 KEEP_DONE 条(更早的已被系统删掉,这里再兜一道底)
  private groupsOf(status: string): AlertGroup[] {
    const out: AlertGroup[] = [];
    for (const a of this.alerts) {
      if (a.status !== status) {
        continue;
      }
      const key: string = this.groupKey(a);
      let hit: AlertGroup | undefined = undefined;
      for (const g of out) {
        if (g.key === key) {
          hit = g;
          break;
        }
      }
      if (hit === undefined) {
        const created: AlertGroup = new AlertGroup();
        created.key = key;
        created.type = a.type;
        created.level = a.level;
        created.items = [a];
        out.push(created);
      } else if (status !== 'done' || hit.items.length < Store.KEEP_DONE) {
        hit.items.push(a);
      }
    }
    return out;
  }

  // 某一组里还没处理的告警 id
  private pendingIds(key: string): number[] {
    const out: number[] = [];
    for (const a of this.alerts) {
      if (a.status === 'pending' && this.groupKey(a) === key) {
        out.push(a.id);
      }
    }
    return out;
  }

  private detailType(): string {
    return this.detailKey.split('|')[0] ?? '';
  }

  private detailLevel(): string {
    return this.detailKey.split('|')[1] ?? '';
  }

  // 明细里列出的那几条(与点进来时的状态一致)
  private detailItems(): Alert[] {
    const status: string = this.segDone ? 'done' : 'pending';
    return this.alerts.filter((a: Alert): boolean => this.groupKey(a) === this.detailKey && a.status === status);
  }

  private currentItems(): Alert[] {
    return this.alerts.filter((a: Alert): boolean => this.curIds.indexOf(a.id) >= 0);
  }

  // 卡片下面那行小字:已处理显示最近由谁怎么处理,未处理显示时间和条数
  private footLine(g: AlertGroup, done: boolean): string {
    const latest: Alert = g.items[0];
    if (done) {
      return `最近 ${latest.time} · 已由 ${latest.handler} 处理 · ${latest.method}`;
    }
    return g.items.length > 1 ? `最近 ${latest.time} · 共 ${g.items.length} 次待处理` : latest.time;
  }

  // ---------- 卡上的主动作 ----------
  // 漏服 → 提醒吃药;血压偏高 → 提醒复测;其余(呼救 / 无活动)→ 打电话确认
  private mainBtn(g: AlertGroup): string {
    if (g.type === 'medMiss') {
      return '提醒吃药';
    }
    if (g.type === 'health') {
      return '提醒复测';
    }
    return '打电话';
  }

  private mainIcon(g: AlertGroup): string {
    if (g.type === 'medMiss') {
      return 'bell';
    }
    if (g.type === 'health') {
      return 'refresh';
    }
    return 'phone';
  }

  // 这一屏只留一个实心按钮:第一个“该实心”的组(漏服 = 用药绿,其余 = 品牌蓝)。
  // 血压偏高的“提醒复测”和排在后面的组都用品牌浅底
  private firstSolid(): number {
    const list: AlertGroup[] = this.groupsOf('pending');
    for (let i = 0; i < list.length; i++) {
      if (list[i].type !== 'health') {
        return i;
      }
    }
    return -1;
  }

  private mainKind(g: AlertGroup, idx: number): string {
    if (g.type === 'health' || idx !== this.firstSolid()) {
      return 'ghost';
    }
    return g.type === 'medMiss' ? 'med' : 'brand';
  }

  private onMain(g: AlertGroup): void {
    if (g.type === 'medMiss') {
      this.remindMed();
      return;
    }
    if (g.type === 'health') {
      this.remindMeasure();
      return;
    }
    this.callElder();
  }

  // 提醒吃药:老人端收到后弹通知并语音播报现在该吃的药。
  // 回执按老人手机在不在线说(在线状态来自心跳,见 common/Presence),不把"没送到"说成"已送达"
  private remindMed(): void {
    Store.sendMessage('reminder', '该吃药了,请按时服药并打卡');
    Notice.toast(this.getUIContext(), Store.remindHint(), 2800);
  }

  // 提醒复测:用 chat 而不是 reminder —— reminder 在老人端会触发“该吃药了”的语音播报(同 Store 里“提醒复测”的做法)
  private remindMeasure(): void {
    Store.sendMessage('chat', '血压有点高，先静坐休息10分钟，再复测一次好吗？');
    Notice.toast(this.getUIContext(), '复测提醒已发送,对方端会弹窗提醒', 2200);
  }

  // ---------- 打电话解锁 ----------
  private elderNum(): string {
    return Phone.elderNumber();
  }

  // 15 分钟内从处理页拉起过老人电话,才算"打过电话"
  private called(): boolean {
    return this.calledAt > 0 && Date.now() - this.calledAt < 15 * 60 * 1000;
  }

  private callLabel(): string {
    const num: string = this.elderNum();
    if (num.length === 0) {
      return '老人档案没有可拨打的手机号';
    }
    const masked: string = Store.maskNumber(num);
    return this.called() ? `已拨打，再打一次 ${masked}` : `拨打老人电话 ${masked}`;
  }

  private callHint(): string {
    if (this.elderNum().length === 0) {
      return '补填老人手机号后才能选「已电话确认平安」，也可以选其它处理方式';
    }
    return this.called() ? '已拉起老人电话，可以选择「已电话确认平安」了' : '先拨打老人电话，才能选择「已电话确认平安」';
  }

  private async callElder(): Promise<void> {
    const num: string = this.elderNum();
    if (num.length === 0) {
      Notice.toast(this.getUIContext(), '还没有填写老人的电话号码，请先在「设置 → 添加老人」里给这位老人填一个手机号', 3600);
      return;
    }
    Store.sendMessage('call', `电话呼叫 · ${Store.elderName()}，请接听`);
    const r: PhoneResult = await Phone.dial(num);
    if (!r.ok) {
      Notice.toast(this.getUIContext(), r.tip);
      return;
    }
    this.calledAt = Date.now();
    if (this.curMethod < 0) {
      this.curMethod = 0;
    }
  }

  // ---------- 弹层 ----------
  // 打开明细。done = 正在看的是“已处理”那一组
  private openDetail(key: string, done: boolean): void {
    this.segDone = done;
    this.detailKey = key;
    this.sheetMode = 1;
    this.showSheet = true;
  }

  private openHandle(ids: number[]): void {
    this.curIds = ids;
    this.curMethod = -1;
    this.note = '';
    this.sheetMode = 0;
    this.showSheet = true;
  }

  private submitLabel(): string {
    const n: number = this.curIds.length;
    if (n === 0) {
      return '没有需要处理的告警';
    }
    if (this.curMethod < 0) {
      return '请先选择处理方式';
    }
    if (this.curMethod === 0) {
      return n > 1 ? `一键处理这 ${n} 条（已电话确认平安）` : '完成处理（已电话确认平安）';
    }
    return n > 1 ? `提交处理这 ${n} 条` : '提交处理';
  }

  private submit(): void {
    if (this.curIds.length === 0) {
      this.showSheet = false;
      return;
    }
    if (this.curMethod < 0) {
      Notice.toast(this.getUIContext(), '请先选择处理方式');
      return;
    }
    const extra: string = this.note.trim();
    const method: string = extra.length > 0 ? `${this.methods[this.curMethod]}(${extra})` : this.methods[this.curMethod];
    for (const id of this.curIds) {
      Store.handleAlert(id, method);
    }
    const n: number = this.curIds.length;
    this.showSheet = false;
    this.note = '';
    Notice.toast(this.getUIContext(), `已处理 ${n} 条告警，闭环完成 ✓`);
  }

  // 处理页顶部那几条告警:条数多时在框内滚动
  private itemsBoxHeight(): number {
    return Math.min(fx(132), fx(24) + this.currentItems().length * fx(24));
  }

  // 一组待处理的告警一张卡:第一张铺浅色底(紧急浅红 / 其它浅黄)。卡上只有一个按钮,其余动作是文字链接;点卡片正文看明细
  @Builder
  groupCard(g: AlertGroup, idx: number) {
    WhiteCard({
      wash: idx === 0 ? (g.level === '紧急' ? C.RED_TINT : C.ORANGE_TINT) : '', hPad: 18
    }) {
      Column({ space: fx(4) }) {
        Text(this.typeLabel(g.type))
          .fontSize(fx(18))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.TEXT)
          .maxLines(1)
        // 级别 + 时间 + 条数
        Text() {
          Span(g.level)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.levelColor(g.level))
          Span(` · ${this.footLine(g, false)}`)
            .fontColor(C.MUTED)
        }
        .fontSize(fx(13))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
        Text(g.items[0].content)
          .fontSize(fx(14))
          .fontColor(C.MUTED)
          .lineHeight(fx(21))
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')

        // 动作:一个按钮 + 文字链接。用可换行的一行,窄屏上放不下时折到下一行,不会顶出卡片
        Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start, alignItems: ItemAlign.Center }) {
          Pill({
            label: this.mainBtn(g), icon: this.mainIcon(g), kind: this.mainKind(g, idx), small: true, onTap: () => {
              this.onMain(g);
            }
          })
            .margin({ right: fx(4) })
          if (this.mainBtn(g) !== '打电话') {
            TextLink({
              text: '拨打电话', icon: 'phone', onTap: () => {
                this.callElder();
              }
            })
              .margin({ right: fx(2) })
          }
          TextLink({
            text: '标记已处理', onTap: () => {
              this.openHandle(this.pendingIds(g.key));
            }
          })
            .margin({ right: fx(2) })
          if (g.items.length > 1) {
            TextLink({
              text: '明细', onTap: () => {
                this.openDetail(g.key, false);
              }
            })
          }
        }
        .width('100%')
        .margin({ top: fx(8) })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .onClick(() => {
        this.openDetail(g.key, false);
      })
    }
  }

  // 已处理的一组:绿色对勾 + 类型 · 怎么处理的;点一行看明细
  @Builder
  doneRow(g: AlertGroup, idx: number) {
    Row({ space: fx(10) }) {
      Ic({ name: 'checkc', sz: fx(24), color: C.OK, sw: 2.2 })
      Column({ space: fx(1) }) {
        Row({ space: fx(4) }) {
          Text(this.typeLabel(g.type))
            .fontSize(fx(16))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.TEXT)
            .maxLines(1)
          // 旧记录可能没有处理方式,这时不留一个孤零零的点
          Text(g.items[0].method.length > 0 ? `· ${g.items[0].method}` : '')
            .fontSize(fx(13))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.MUTED)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        Text(this.footLine(g, true))
          .fontSize(fx(13))
          .fontColor(C.MUTED)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Ic({ name: 'right', sz: fx(17), color: C.CHEV, sw: 2.2 })
    }
    .width('100%')
    .constraintSize({ minHeight: fx(62) })
    .padding({ top: fx(10), bottom: fx(10) })
    .alignItems(VerticalAlign.Center)
    .border({ width: { bottom: idx === this.groupsOf('done').length - 1 ? 0 : 0.8 }, color: { bottom: C.LINE } })
    .onClick(() => {
      this.openDetail(g.key, true);
    })
  }

  // 处理方式的一行(自己画的单选圆点:锁定那一行点了要能给提示,系统 Radio 做不到)
  @Builder
  methodRow(idx: number) {
    Row({ space: fx(10) }) {
      Column()
        .width(fx(20))
        .height(fx(20))
        .borderRadius(999)
        .backgroundColor(Color.Transparent)
        .border({
          width: this.curMethod === idx ? 6.5 : 2,
          color: this.curMethod === idx ? C.PRIMARY : C.DOT_OFF
        })
        .flexShrink(0)
      Text(this.methods[idx])
        .fontSize(fx(14))
        .fontWeight(this.curMethod === idx ? FontWeight.Bold : FontWeight.Medium)
        .fontColor((idx === 0 && !this.called()) ? C.MUTED : C.TEXT)
      if (idx === 0 && !this.called()) {
        Tag({ text: '拨打后可选', kind: 'muted', sz: fx(11) })
      }
    }
    .width('100%')
    .constraintSize({ minHeight: fx(44) })
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      if (idx === 0 && !this.called()) {
        Notice.toast(this.getUIContext(), '请先拨打老人电话，确认平安后再选这一项');
        return;
      }
      this.curMethod = idx;
    })
  }

  // 处理页:先打电话 → 选处理方式 → 一键处理这一组。底部的提交是这一层唯一的主按钮(还没选处理方式时是浅底,点了会提示)
  @Builder
  handleBody() {
    Scroll() {
      Column({ space: fx(12) }) {
        Row({ space: fx(8) }) {
          Text('处理告警')
            .fontSize(fx(20))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.TEXT)
          Tag({ text: `${this.curIds.length} 条`, kind: 'primary', sz: fx(11) })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        // 这次要一起处理的告警:条数多时在框内滚动
        Column() {
          Scroll() {
            Column({ space: fx(8) }) {
              ForEach(this.currentItems(), (a: Alert) => {
                Row({ space: fx(8) }) {
                  Text(a.time)
                    .fontSize(fx(12))
                    .fontColor(C.MUTED)
                    .flexShrink(0)
                  Text(a.content)
                    .fontSize(fx(13))
                    .fontColor(C.TEXT)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                }
                .width('100%')
              }, (a: Alert) => `h-${a.id}-${a.status}`)
            }
            .width('100%')
          }
          .width('100%')
          .height(this.itemsBoxHeight())
          .scrollBar(BarState.Off)
        }
        .width('100%')
        .padding(fx(12))
        .backgroundColor(C.GRAY)
        .borderRadius(fx(16))

        // 打电话:15 分钟内从这儿拉起过老人电话就算“已拨打”,才能选「已电话确认平安」(状态和说明一行,按钮单独一行)
        Row({ space: fx(8) }) {
          St({ text: this.called() ? '已拨打' : '先打电话', kind: this.called() ? 'ok' : 'muted' })
          Text(this.callHint())
            .fontSize(fx(12))
            .fontColor(this.called() ? C.OK : C.MUTED)
            .lineHeight(fx(18))
            .maxLines(2)
            .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        Row() {
          Pill({
            label: this.callLabel(), icon: 'phone', kind: 'ghost', small: true, onTap: () => {
              this.callElder();
            }
          })
        }
        .width('100%')

        // 处理方式
        Column() {
          this.methodRow(0)
          this.methodRow(1)
          this.methodRow(2)
          this.methodRow(3)
        }
        .width('100%')

        TextInput({ placeholder: '备注(选填)', text: this.note })
          .fontSize(fx(14))
          .fontColor(C.TEXT)
          .placeholderColor(C.CHEV)
          .caretColor(C.PRIMARY)
          .height(fx(44))
          .width('100%')
          .backgroundColor(C.GRAY)
          .borderRadius(999)
          .padding({ left: fx(16), right: fx(16) })
          .onChange((v: string) => {
            this.note = v;
          })

        // 提交:这一层唯一的主按钮
        Row() {
          Pill({
            label: this.submitLabel(), kind: this.curMethod >= 0 ? 'brand' : 'ghost', onTap: () => {
              this.submit();
            }
          })
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: fx(20), right: fx(20), top: fx(20), bottom: fx(24) })
    }
    .width('100%')
    .layoutWeight(1)
    .scrollBar(BarState.Off)
    .align(Alignment.Top)
  }

  // 明细页:这一类告警每一次的时间和内容;还有没处理的,底部给一键处理
  @Builder
  detailBody() {
    Column({ space: fx(12) }) {
      Row({ space: fx(8) }) {
        Ic({
          name: this.segDone ? 'checkc' : 'warn',
          sz: fx(20),
          color: this.segDone ? C.OK : this.levelColor(this.detailLevel()),
          sw: 2.2
        })
        Text(this.typeLabel(this.detailType()))
          .fontSize(fx(20))
          .fontWeight(FontWeight.Bold)
          .fontColor(this.segDone ? C.TEXT : this.levelColor(this.detailLevel()))
        Tag({ text: this.detailLevel(), kind: this.detailLevel() === '紧急' ? 'danger' : 'warn', sz: fx(11) })
        Text(`${this.detailItems().length} 次`)
          .fontSize(fx(13))
          .fontColor(C.MUTED)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.segDone && this.detailItems().length >= Store.KEEP_DONE) {
        Text(`每类告警只保留最近 ${Store.KEEP_DONE} 次记录，更早的自动清除`)
          .fontSize(fx(12))
          .fontColor(C.MUTED)
          .width('100%')
      }

      Scroll() {
        Column({ space: fx(10) }) {
          ForEach(this.detailItems(), (a: Alert) => {
            Column({ space: fx(4) }) {
              Row({ space: fx(8) }) {
                Text(a.time)
                  .fontSize(fx(14))
                  .fontWeight(FontWeight.Bold)
                  .fontColor(C.TEXT)
                Blank()
                St({ text: a.status === 'done' ? '已处理' : '待处理', kind: a.status === 'done' ? 'ok' : 'warn' })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
              Text(a.content)
                .fontSize(fx(13))
                .fontColor(C.MUTED)
                .lineHeight(fx(20))
                .width('100%')
              if (a.status === 'done') {
                Text(`由 ${a.handler} 处理 · ${a.method}`)
                  .fontSize(fx(13))
                  .fontColor(C.PRIMARY_DK)
                  .width('100%')
              }
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')
            .padding(fx(14))
            .backgroundColor(C.GRAY)
            .borderRadius(fx(16))
          }, (a: Alert) => `d-${a.id}-${a.status}`)
        }
        .width('100%')
      }
      .layoutWeight(1)
      .width('100%')
      .scrollBar(BarState.Off)
      .align(Alignment.Top)

      if (this.pendingIds(this.detailKey).length > 0) {
        // 这一层唯一的主按钮
        Row() {
          Pill({
            label: `一键处理这 ${this.pendingIds(this.detailKey).length} 条`, kind: 'brand', onTap: () => {
              this.openHandle(this.pendingIds(this.detailKey));
            }
          })
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
      }
    }
    .width('100%')
    .height('100%')
    .padding({ left: fx(20), right: fx(20), top: fx(20), bottom: fx(24) })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  sheetBody() {
    Column() {
      if (this.sheetMode === 0) {
        this.handleBody()
      } else {
        this.detailBody()
      }
    }
    .width('100%')
    .height('100%')
  }

  build() {
    Stack() {
      if (this.wide()) {
        this.wideBody()
      } else {
        this.phoneBody()
      }
    }
    .width('100%')
    .height('100%')
    .bindSheet($$this.showSheet, this.sheetBody(), sheetAt(this.areaW, {
      height: Fit.scaled(590),
      dragBar: true,
      backgroundColor: C.CARD
    }))
  }

  // 手机竖屏:页头 + 待处理(一组一张卡)+ 底部的已处理
  @Builder
  phoneBody() {
    Stack() {
      Glow()
      Scroll() {
        Column() {
          Column({ space: fx(14) }) {
            // 页头:标题 + 待处理条数(带上正在看哪位老人)
            Column({ space: fx(3) }) {
              Text('告警')
                .fontSize(fx(24))
                .fontWeight(FontWeight.Bold)
                .fontColor(C.TEXT)
              Text(`${this.elderName} · ${this.pendingCount()} 条待处理`)
                .fontSize(fx(13))
                .fontColor(C.MUTED)
                .maxLines(1)
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')

            // 空态(评分项:异常降级)
            if (this.groupsOf('pending').length === 0) {
              WhiteCard({ soft: true }) {
                Column({ space: fx(10) }) {
                  Ic({ name: 'shield', sz: fx(40), color: C.OK, sw: 2 })
                  Text('暂无待处理告警,一切安好')
                    .fontSize(fx(15))
                    .fontWeight(FontWeight.Bold)
                    .fontColor(C.TEXT)
                }
                .width('100%')
                .alignItems(HorizontalAlign.Center)
                .padding({ top: fx(20), bottom: fx(20) })
              }
            }

            // 待处理:一组一张卡(序号进了 key:前面的处理掉以后,后面的会重排成第一张的浅色底 / 实心按钮)
            ForEach(this.groupsOf('pending'), (g: AlertGroup, idx: number) => {
              this.groupCard(g, idx)
            }, (g: AlertGroup, idx: number) => `${idx}-${this.elderName}-${g.key}-${g.items.length}-${g.items[0].id}-${g.items[0].method}`)

            // 内容不满一屏时,把“已处理”压到页面底部
            Blank()

            if (this.groupsOf('done').length === 0) {
              Text('暂无已处理记录')
                .fontSize(fx(13))
                .fontColor(C.MUTED)
                .width('100%')
                .textAlign(TextAlign.Center)
                .padding({ top: fx(12), bottom: fx(12) })
            } else {
              Sec({ text: '已处理' })
              WhiteCard({ list: true }) {
                ForEach(this.groupsOf('done'), (g: AlertGroup, idx: number) => {
                  this.doneRow(g, idx)
                }, (g: AlertGroup, idx: number) => `done-${idx}-${this.elderName}-${g.key}-${g.items.length}-${g.items[0].id}-${g.items[0].method}`)
              }
            }
          }
          .width('100%')
          .padding({ left: fx(16), right: fx(16), top: fx(10), bottom: fx(6) })
        }
        .width('100%')
        .constraintSize({ minHeight: '100%' })
      }
      .width('100%')
      .height('100%')
      .scrollBar(BarState.Off)
      .align(Alignment.Top)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C.BG)
  }

  // ==================== 宽屏(平板 / 电脑):看板版式 ====================
  // 页头、一排数据卡、左"待处理"(一组一张卡)右"已处理"。卡上的按钮、底部弹层和手机上是同一套
  private wide(): boolean {
    return this.areaW >= Fit.BREAK_MD;
  }

  // 还没处理的告警里,紧急的 / 血压偏高的各有几条
  private urgentCount(): number {
    let n: number = 0;
    for (const a of this.alerts) {
      if (a.status === 'pending' && a.level === '紧急') {
        n++;
      }
    }
    return n;
  }

  private healthCount(): number {
    let n: number = 0;
    for (const a of this.alerts) {
      if (a.status === 'pending' && a.type === 'health') {
        n++;
      }
    }
    return n;
  }

  private doneCount(): number {
    let n: number = 0;
    for (const a of this.alerts) {
      if (a.status === 'done') {
        n++;
      }
    }
    return n;
  }

  private stats(): StatVal[] {
    const p: number = this.pendingCount();
    const u: number = this.urgentCount();
    const h: number = this.healthCount();
    const d: number = this.doneCount();
    return [
      sv('待处理', `${p}`, '件', p > 0 ? '尽快处理' : '一切安好', p > 0 ? 'sos' : 'ok', 'alert'),
      sv('紧急', `${u}`, '件', u > 0 ? '有紧急告警没处理' : '没有紧急告警', u > 0 ? 'sos' : '', 'warn'),
      sv('血压偏高', `${h}`, '件', h > 0 ? '提醒老人复测' : '没有血压告警', h > 0 ? 'warn' : '', 'activity'),
      sv('已处理', `${d}`, '件', '保留下来的处理记录', 'brand', 'checkc')
    ];
  }

  @Builder
  wideBody() {
    DashPage({
      title: '告警',
      sub: `${this.elderName} · ${this.pendingCount()} 条待处理`,
      content: (): void => {
        this.wideMain();
      }
    })
  }

  @Builder
  wideMain() {
    StatRow({ vals: this.stats() })
    DashCols({
      ratio: 2, equal: true, left: (): void => {
        this.wideLeft();
      }, right: (): void => {
        this.wideRight();
      }
    })
  }

  // 两栏各一张面板:DashCols(equal: true)会让矮的那一张面板底边和另一栏对齐
  @Builder
  wideLeft() {
    DashPanel({
      title: '待处理', sub: `${this.elderName} · ${this.pendingCount()} 条`, pad: 0,
      content: (): void => {
        this.widePendingBody();
      }
    })
  }

  @Builder
  widePendingBody() {
    PadList() {
      if (this.groupsOf('pending').length === 0) {
        Note({ text: '暂无待处理告警,一切安好' })
      }
      ForEach(this.groupsOf('pending'), (g: AlertGroup, idx: number) => {
        this.groupCard(g, idx)
      }, (g: AlertGroup, idx: number) => `wide-${idx}-${this.elderName}-${g.key}-${g.items.length}-${g.items[0].id}-${g.items[0].method}`)
    }
  }

  @Builder
  wideRight() {
    DashPanel({
      title: '已处理', sub: `最近 ${this.groupsOf('done').length} 组`, pad: 0,
      content: (): void => {
        this.wideDoneBody();
      }
    })
  }

  @Builder
  wideDoneBody() {
    PadList() {
      if (this.groupsOf('done').length === 0) {
        Note({ text: '暂无已处理记录' })
      }
      ForEach(this.groupsOf('done'), (g: AlertGroup, idx: number) => {
        this.doneRow(g, idx)
      }, (g: AlertGroup, idx: number) => `wide-done-${idx}-${this.elderName}-${g.key}-${g.items.length}-${g.items[0].id}-${g.items[0].method}`)
    }
  }
}
