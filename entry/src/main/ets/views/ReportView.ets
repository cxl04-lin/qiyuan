// 页8 · 健康报告(家人端,亮色版):血压卡(平均血压 + 柱状图 + 达标情况)、服药依从性卡(环形进度),
//       底部一行“颐安周报” + 一个白色圆钮分享。周报 / 月报切换是页头右边一个安静的分段控件。
// 原来的 KPI(平均心率 / 血压达标率)并进了血压卡下面的一行小字;周 / 月结论就是底部周报那一行的正文(和分享出去的是同一段话)。
// 日志上没有日期,所以不写“12-10 至 12-16”和星期几:周 = 最近 7 次血压,月 = 全部;“达标 4/7 天”相应写成“达标 N/M 次”。
import { C, fx, gBrand, shBtn, sr } from '../common/Theme';
import { Store } from '../common/Store';
import { DrugServer, FamilyAccount } from '../common/DrugServer';
import { Alert, DayLog, Dose, Medication } from '../common/Model';
import { Ic } from '../common/Ui';
import { Notice } from '../common/Notice';
import { CircleBtn, Glow, St, Tile, WhiteCard } from '../common/Kit';
import { Fit } from '../common/Fit';
import { DashCols, DashPage, DashPanel, StatRow, sv, StatVal } from '../common/Dash';

// 周 / 月切换:安静的分段控件(样式同设置页里的分段控件),@Link 绑定页面上的 monthly
@Component
struct RangeSeg {
  @Link monthly: boolean;

  build() {
    Row({ space: fx(2) }) {
      Text('周')
        .fontSize(fx(12))
        .fontWeight(this.monthly ? FontWeight.Medium : FontWeight.Bold)
        .fontColor(this.monthly ? C.MUTED : C.PRIMARY_DK)
        .backgroundColor(this.monthly ? Color.Transparent : C.RAISED)
        .borderRadius(999)
        .padding({ left: fx(10), right: fx(10), top: fx(5), bottom: fx(5) })
        .onClick(() => {
          this.monthly = false;
        })
      Text('月')
        .fontSize(fx(12))
        .fontWeight(this.monthly ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.monthly ? C.PRIMARY_DK : C.MUTED)
        .backgroundColor(this.monthly ? C.RAISED : Color.Transparent)
        .borderRadius(999)
        .padding({ left: fx(10), right: fx(10), top: fx(5), bottom: fx(5) })
        .onClick(() => {
          this.monthly = true;
        })
    }
    .padding(fx(2))
    .borderRadius(999)
    .backgroundColor(C.GRAY)
    .flexShrink(0)
  }
}

// 周报分享弹层的底板:半透明遮罩(点空白处关闭)+ 中间一张白色大圆角卡
@Component
struct ShareMask {
  onClose: () => void = (): void => {
  };
  @BuilderParam content: () => void = this.none;

  @Builder
  none() {
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('rgba(23,34,59,0.42)')
        .onClick(() => {
          this.onClose();
        })
      // 卡片最高不超过屏幕的 86%:候选家人很多时内容在卡内滚动,底部的“确认分享”不会被顶出屏幕
      Column() {
        Scroll() {
          this.content()
        }
        .width('100%')
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.None)
        .align(Alignment.Top)
      }
      .width('88%')
      .constraintSize({ maxWidth: fx(560), maxHeight: '86%' })
      .onClick(() => {
        // 阻止点卡片内部时误关弹层
      })
    }
    .width('100%')
    .height('100%')
  }
}

@Component
export struct ReportView {
  @StorageLink('logs') logs: DayLog[] = [];
  @StorageLink('meds') meds: Medication[] = [];
  @StorageLink('alerts') alerts: Alert[] = [];
  @StorageLink('elderName') elderName: string = '张奶奶';
  @StorageLink('familyRelation') familyRelation: string = '';
  @StorageLink('familyName') familyName: string = '';
  @StorageLink('thStd') thStd: boolean = true;   // 血压判定标准:真 = ≥140/90,假 = ≥135/85(柱状图里的偏高线跟着变)
  @State showReport: boolean = false;
  @State monthly: boolean = false;
  @State shareTarget: string = '';
  @State cands: string[] = [];
  // 正在向后台分享:按钮立即变为"正在分享…"并变淡,挡住等待期间的重复点击
  @State sharing: boolean = false;
  @StorageLink('fitAreaW') areaW: number = 0;    // 页面可用宽度(vp):够宽时走看板版式(FitFrame 量到尺寸后写进来)

  // 主按钮按下时的即时视觉反馈(点击即有回应,不依赖网络快慢)
  @Styles
  btnPressed() {
    .opacity(0.75)
  }

  @Styles
  btnNormal() {
    .opacity(1)
  }

  // 周报里的第二行(弹层上预览的和 confirmShare 实际发出去的是同一句话)。
  // 打卡率按真实的打卡记录算;没有记录就如实写,不拿写死的数充数
  private reportDetail(): string {
    const n: number = Store.medCompliance();
    if (n < 0) {
      return '本周还没有服药打卡记录。';
    }
    return `本周用药依从性${n}%(最近 7 天${Store.medWeekText()})。`;
  }

  // 确认分享:点击后立刻进入"正在分享"态,结束后按真实结果提示(送达后台 / 已进补传队列)
  private async confirmShare(): Promise<void> {
    if (this.sharing) {
      return;
    }
    const target: string = this.shareTarget.trim();
    if (target.length === 0) {
      Notice.toast(this.getUIContext(), '请先选择或输入接收周报的家人');
      return;
    }
    this.sharing = true;
    const summary: string = Store.weeklySummary();
    const detail: string = this.reportDetail();
    let ok: boolean = false;
    try {
      ok = await Store.shareWeeklyReport(target, summary, detail);
    } finally {
      this.sharing = false;
    }
    this.showReport = false;
    Notice.toast(this.getUIContext(), ok ? `周报已分享给${target}(已同步后台与对方消息中心)` : `后台暂未连上,周报已存入本机消息中心,连上后自动补传`, 2400);
  }

  private selfLabel(): string {
    if (this.familyName.length === 0) {
      return '我';
    }
    return this.familyRelation.length > 0 ? `${this.familyRelation} ${this.familyName}` : this.familyName;
  }

  // 打开分享弹窗:生成排除自己的候选列表,并异步合并后台已登记的其他家人账号
  private openShare(): void {
    const local: string[] = Store.shareCandidateLabels();
    this.cands = local;
    this.shareTarget = local.length > 0 ? local[0] : '';
    this.showReport = true;
    this.mergeServerFamily();
  }

  private async mergeServerFamily(): Promise<void> {
    const remote: FamilyAccount[] = await DrugServer.fetchFamily(Store.elderName());
    if (remote.length === 0) {
      return;
    }
    const myPhone: string = Store.loginPhone();
    const myName: string = this.familyName;
    const merged: string[] = this.cands.slice(0);
    for (const f of remote) {
      if (f.name.length === 0 || (myPhone.length > 0 && f.phone === myPhone) || (myName.length > 0 && f.name === myName)) {
        continue;
      }
      const label: string = f.relation.length > 0 ? `${f.relation} ${f.name}` : f.name;
      if (!merged.includes(label)) {
        merged.push(label);
      }
    }
    this.cands = merged;
    if (this.shareTarget.length === 0 && merged.length > 0) {
      this.shareTarget = merged[0];
    }
  }

  // 环形图旁边的一句:最近 7 天打卡情况 + 今天还差哪顿没吃
  private complianceNote(): string {
    const week: string = Store.medCompliance() < 0 ? '最近 7 天还没有打卡记录' : `最近 7 天${Store.medWeekText()}`;
    if (this.meds.length === 0) {
      return `${week} · 还没有用药计划`;
    }
    // 今天还差哪顿没吃:按时间排最先的那一顿(一天几次的药带自己那个时间点)
    const due: Dose | null = Store.dueDoseOf(this.meds);
    if (due === null) {
      return `${week} · 今天的药都吃完了`;
    }
    const m: Medication | null = Store.medOf(due, this.meds);
    return `${week} · 待服：${due.time} ${m !== null ? m.name : ''}`;
  }

  // 最近 7 天一次都没打过卡:环形图不拿 0% 充数,显示"--"
  private complianceEmpty(): boolean {
    return Store.medCompliance() < 0;
  }

  private complianceState(): string {
    if (this.complianceEmpty()) {
      return '待统计';
    }
    return Store.medCompliance() >= 80 ? '良好' : '需关注';
  }

  private complianceKind(): string {
    if (this.complianceEmpty()) {
      return 'muted';
    }
    return Store.medCompliance() >= 80 ? 'ok' : 'warn';
  }

  // 周 = 最近 7 次血压,月 = 全部
  private viewLogs(): DayLog[] {
    return this.monthly ? this.logs : this.logs.slice(Math.max(0, this.logs.length - 7));
  }

  // 这一范围内血压正常(达标)的次数
  private bpOk(): number {
    let n: number = 0;
    for (const d of this.viewLogs()) {
      if (!Store.abnormal(d.sys, d.dia)) {
        n++;
      }
    }
    return n;
  }

  // 平均血压偏高时,大数字换成琥珀色
  private bpAvgWarn(): boolean {
    return this.viewLogs().length > 0 && Store.abnormal(Store.avgOf(this.viewLogs()), Store.avgDiaOf(this.viewLogs()));
  }

  private subTitle(): string {
    const n: number = this.viewLogs().length;
    if (n === 0) {
      return `${this.elderName} · 还没有血压记录`;
    }
    return this.monthly ? `${this.elderName} · 本月 · 全部 ${n} 次血压` : `${this.elderName} · 本周 · 最近 ${n} 次血压`;
  }

  // 偏高线画在哪个值上(和家人端“告警阈值”里的设置一致)
  private thVal(): number {
    return this.thStd ? 140 : 135;
  }

  // 收缩压 100~175 映射到柱高 6~84(图高 84)
  private barH(sys: number): number {
    const t: number = Math.max(0, Math.min(1, (sys - 100) / 75));
    return Math.round(fx(6) + t * fx(78));
  }

  private thY(): number {
    const t: number = Math.max(0, Math.min(1, (this.thVal() - 100) / 75));
    return fx(84) - Math.round(fx(6) + t * fx(78));
  }

  aboutToAppear(): void {
    Store.init();
    this.cands = Store.shareCandidateLabels();
    if (this.shareTarget.length === 0 && this.cands.length > 0) {
      this.shareTarget = this.cands[0];
    }
  }

  // 柱状图:偏高的柱子是琥珀色,最右一根(最近一次)是血压蓝,虚线是偏高线(周 = 最近 7 次,柱子粗一些;月 = 全部,柱子细一些)
  @Builder
  bpBars() {
    Stack({ alignContent: Alignment.Bottom }) {
      Row({ space: this.monthly ? fx(3) : fx(8) }) {
        ForEach(this.viewLogs(), (d: DayLog, idx: number) => {
          Column()
            .layoutWeight(1)
            .height(this.barH(d.sys))
            .borderRadius({ topLeft: this.monthly ? fx(3) : fx(7), topRight: this.monthly ? fx(3) : fx(7) })
            .backgroundColor(idx === this.viewLogs().length - 1 ? C.BP : (Store.abnormal(d.sys, d.dia) ? C.WARN_BAR : C.BAR_BG))
        }, (d: DayLog) => `${this.elderName}-${this.monthly ? 'm' : 'w'}-${d.day}-${d.sys}-${d.dia}-${this.thStd ? '1' : '0'}`)
      }
      .width('100%')
      .height(fx(84))
      .alignItems(VerticalAlign.Bottom)

      Column()
        .width('100%')
        .height(0)
        .border({ width: { top: 1.5 }, color: { top: C.WARN_BAR }, style: { top: BorderStyle.Dashed } })
        .position({ x: 0, y: this.thY() })
      Row() {
        Text(`${this.thVal()}`)
          .fontSize(fx(11))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.ORANGE_TX)
      }
      .width('100%')
      .justifyContent(FlexAlign.End)
      .position({ x: 0, y: this.thY() - fx(15) })
    }
    .width('100%')
    .height(fx(84))
  }

  // 三项统计:平均心率 / 血压达标率 / 偏高线
  @Builder
  statRow() {
    Row() {
      Text(`平均脉率 ${Store.avgHrOf(this.viewLogs())}`)
        .fontSize(fx(13))
        .fontColor(C.MUTED)
        .layoutWeight(1)
      Text(`血压达标 ${Store.okRateOf(this.viewLogs())}%`)
        .fontSize(fx(13))
        .fontColor(C.MUTED)
        .layoutWeight(1)
        .textAlign(TextAlign.Center)
      Text(`偏高线 ${this.thVal()}`)
        .fontSize(fx(13))
        .fontColor(C.MUTED)
        .layoutWeight(1)
        .textAlign(TextAlign.End)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  // 血压卡:标题 + 达标情况(一个点加一个词)、这一阶段的平均血压、柱状图、一行统计
  @Builder
  bpCard() {
    WhiteCard() {
      Column({ space: fx(8) }) {
        Row() {
          Column({ space: fx(1) }) {
            Text('血压')
              .fontSize(fx(17))
              .fontWeight(FontWeight.Bold)
              .fontColor(C.TEXT)
            Text(this.monthly ? '本月平均' : '本周平均')
              .fontSize(fx(13))
              .fontColor(C.MUTED)
          }
          .alignItems(HorizontalAlign.Start)
          Blank()
          if (this.viewLogs().length > 0) {
            St({
              text: `达标 ${this.bpOk()}/${this.viewLogs().length} 次`,
              kind: this.bpOk() === this.viewLogs().length ? 'ok' : 'warn'
            })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Row({ space: fx(6) }) {
          Text(this.viewLogs().length > 0 ? `${Store.avgOf(this.viewLogs())}` : '--')
            .fontSize(fx(52))
            .fontWeight(FontWeight.Bold)
            .fontColor(this.bpAvgWarn() ? C.ORANGE_TX : C.BP_TX)
          Text('/')
            .fontSize(fx(52))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.CHEV)
          Text(this.viewLogs().length > 0 ? `${Store.avgDiaOf(this.viewLogs())}` : '--')
            .fontSize(fx(52))
            .fontWeight(FontWeight.Bold)
            .fontColor(this.bpAvgWarn() ? C.ORANGE_TX : C.BP_TX)
          Text('mmHg')
            .fontSize(fx(15))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.MUTED)
            .margin({ bottom: fx(9) })
        }
        .alignItems(VerticalAlign.Bottom)

        if (this.viewLogs().length === 0) {
          Text('暂无历史血压趋势，录入血压后将在此自动绘制柱状图')
            .fontSize(fx(14))
            .fontColor(C.MUTED)
            .width('100%')
            .textAlign(TextAlign.Center)
            .padding({ top: fx(20), bottom: fx(20) })
        } else {
          this.bpBars()
          // 日志上没有日期,只标出方向:左边早、右边近
          Row() {
            Text('较早')
              .fontSize(fx(12))
              .fontWeight(FontWeight.Bold)
              .fontColor(C.MUTED)
            Blank()
            Text('最近')
              .fontSize(fx(12))
              .fontWeight(FontWeight.Bold)
              .fontColor(C.MUTED)
          }
          .width('100%')
          this.statRow()
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }

  // 用药打卡卡:环形进度(用药绿,按真实的打卡记录算;没有记录时是"--")+ 最近 7 天和今天的打卡情况
  @Builder
  medCard() {
    WhiteCard() {
      Row({ space: fx(16) }) {
        Stack({ alignContent: Alignment.Center }) {
          Progress({ value: Math.max(0, Store.medCompliance()), total: 100, type: ProgressType.Ring })
            .width(fx(86))
            .height(fx(86))
            .color(C.MED)
            .backgroundColor(C.MED_T)
            .style({ strokeWidth: 10, enableSmoothEffect: false })
          Text(this.complianceEmpty() ? '--' : `${Store.medCompliance()}%`)
            .fontSize(fx(21))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.MED_TX)
        }
        .width(fx(86))
        .height(fx(86))
        .flexShrink(0)

        Column({ space: fx(4) }) {
          Row({ space: fx(8) }) {
            Text('用药打卡')
              .fontSize(fx(16))
              .fontWeight(FontWeight.Bold)
              .fontColor(C.TEXT)
            St({ text: this.complianceState(), kind: this.complianceKind() })
          }
          .alignItems(VerticalAlign.Center)
          Text(this.complianceNote())
            .fontSize(fx(13))
            .fontColor(C.MUTED)
            .lineHeight(fx(19))
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
  }

  // 底部:颐安周报一行(正文就是要分享出去的那段话)+ 一个白色圆钮分享
  @Builder
  reportRow() {
    WhiteCard({ soft: true }) {
      Row({ space: fx(12) }) {
        Column({ space: fx(2) }) {
          Text(`颐安周报 · ${this.elderName}`)
            .fontSize(fx(17))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.TEXT)
            .maxLines(1)
          Text(this.monthly ? Store.monthlySummary() : Store.weeklySummary())
            .fontSize(fx(13))
            .fontColor(C.MUTED)
            .lineHeight(fx(19))
            .maxLines(3)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        CircleBtn({
          icon: 'share', kind: 'white', d: 40, onTap: () => {
            this.openShare();
          }
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
  }

  // “确认分享”:分享弹层里唯一的主按钮(按下时有即时反馈,不依赖网络快慢)
  @Builder
  shareButton() {
    Row({ space: fx(6) }) {
      Ic({ name: 'share', sz: fx(18), color: C.WHITE, sw: 2.6 })
      Text(this.sharing ? '正在分享…' : '确认分享')
        .fontSize(fx(16))
        .fontWeight(FontWeight.Bold)
        .fontColor(C.WHITE)
        .maxLines(1)
    }
    .width('100%')
    .height(fx(42))
    .justifyContent(FlexAlign.Center)
    .borderRadius(999)
    .linearGradient(gBrand())
    .shadow(shBtn())
    .stateStyles({ normal: this.btnNormal, pressed: this.btnPressed })
    .onClick(() => {
      this.confirmShare();
    })
  }

  build() {
    Stack() {
      if (this.wide()) {
        this.wideBody()
      } else {
        this.phoneBody()
      }
      this.shareOverlay()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C.BG)
  }

  // 手机竖屏:页头 + 血压卡 + 用药打卡卡 + 底部的周报
  @Builder
  phoneBody() {
    Stack() {
      Glow()
      Scroll() {
        Column() {
          Column({ space: fx(14) }) {
            // 页头:标题 + 这一位老人 · 本周 / 本月;右边是安静的分段控件
            Row() {
              Column({ space: fx(3) }) {
                Text('报告')
                  .fontSize(fx(22))
                  .fontWeight(FontWeight.Bold)
                  .fontColor(C.TEXT)
                Text(this.subTitle())
                  .fontSize(fx(13))
                  .fontColor(C.MUTED)
                  .maxLines(1)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              RangeSeg({ monthly: this.monthly })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            this.bpCard()

            this.medCard()

            // 内容不满一屏时,把周报那一行压到页面底部
            Blank()

            this.reportRow()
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
  }

  // ==================== 宽屏(平板 / 电脑):看板版式 ====================
  // 页头(周 / 月切换)、一排数据卡、左血压卡右用药打卡卡、整行周报
  private wide(): boolean {
    return this.areaW >= Fit.BREAK_MD;
  }

  private stats(): StatVal[] {
    const logs: DayLog[] = this.viewLogs();
    const has: boolean = logs.length > 0;
    const comp: number = Store.medCompliance();
    return [
      sv('平均血压', has ? `${Store.avgOf(logs)}/${Store.avgDiaOf(logs)}` : '--/--', 'mmHg',
        this.monthly ? '本月全部记录' : '最近 7 次', this.bpAvgWarn() ? 'warn' : 'bp', 'bp'),
      sv('达标率', has ? `${Store.okRateOf(logs)}` : '--', '%', has ? `${this.bpOk()} / ${logs.length} 次正常` : '还没有血压记录',
        has ? (this.bpOk() === logs.length ? 'ok' : 'warn') : '', 'checkc'),
      sv('平均脉率', has ? `${Store.avgHrOf(logs)}` : '--', '次/分', this.monthly ? '本月' : '本周', 'heart', 'activity'),
      sv('打卡率', comp < 0 ? '--' : `${comp}`, '%', comp < 0 ? '最近 7 天还没有打卡记录' : `最近 7 天${Store.medWeekText()}`,
        comp < 0 ? '' : (comp >= 80 ? 'ok' : 'warn'), 'pill')
    ];
  }

  @Builder
  wideHead() {
    RangeSeg({ monthly: this.monthly })
  }

  @Builder
  wideBody() {
    DashPage({
      title: '报告',
      sub: this.subTitle(),
      right: (): void => {
        this.wideHead();
      },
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
        this.bpCard();
      }, right: (): void => {
        this.wideRight();
      }
    })
    this.reportRow()
  }

  // 右栏:用药打卡卡 + 怎么看这份报告(两栏的最后都是卡片,DashCols equal 会让矮的一栏底边对齐)
  @Builder
  wideRight() {
    Column({ space: fx(14) }) {
      this.medCard()
      DashPanel({
        title: '怎么看这份报告', pad: 18,
        content: (): void => {
          this.wideTipsBody();
        }
      })
    }
    .width('100%')
  }

  // 解读里的一行:小圆点 + 一句话
  @Builder
  tipRow(text: string) {
    Row({ space: fx(8) }) {
      Column()
        .width(fx(6))
        .height(fx(6))
        .borderRadius(999)
        .backgroundColor(C.PRIMARY)
        .flexShrink(0)
      Text(text)
        .fontSize(sr(14, 13))
        .fontColor(C.TEXT)
        .lineHeight(sr(21, 19))
        .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }

  @Builder
  wideTipsBody() {
    Column({ space: fx(10) }) {
      this.tipRow(`收缩压到 ${this.thVal()}、舒张压到 ${this.thStd ? 90 : 85} mmHg 就算偏高,柱状图里是琥珀色`)
      this.tipRow('最近 7 天的服药打卡率达到 80% 算良好,低于它要留意')
      this.tipRow('最下面那一行是这一段的周报,点右边的圆钮可以分享给其他家人')
    }
    .width('100%')
  }

  // 周报分享弹层,盖在整页上(手机 / 宽屏共用)
  @Builder
  shareOverlay() {
      if (this.showReport) {
        ShareMask({
          onClose: () => {
            // 正在分享时不让关,等结果回来
            if (!this.sharing) {
              this.showReport = false;
            }
          }
        }) {
          Column({ space: fx(12) }) {
            // 标题行,右边一个白色圆钮关闭
            Row({ space: fx(10) }) {
              Tile({ icon: 'file', d: 36 })
              Text(`颐安周报 · ${Store.elderName()}`)
                .fontSize(fx(17))
                .fontWeight(FontWeight.Bold)
                .fontColor(C.TEXT)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
              CircleBtn({
                icon: 'x', kind: 'white', d: 36, onTap: () => {
                  if (!this.sharing) {
                    this.showReport = false;
                  }
                }
              })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Text(Store.weeklySummary())
              .fontSize(fx(14))
              .fontColor(C.TEXT)
              .lineHeight(fx(22))
              .width('100%')
            Text(this.reportDetail())
              .fontSize(fx(14))
              .fontColor(C.TEXT)
              .lineHeight(fx(22))
              .width('100%')

            // 分享给谁:候选家人点一下选中,也可以直接输入
            Column({ space: fx(8) }) {
              Text(`由 ${this.selfLabel()} 分享给：`)
                .fontSize(fx(13))
                .fontWeight(FontWeight.Bold)
                .fontColor(C.PRIMARY_DK)
              Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
                ForEach(this.cands, (name: string) => {
                  Text(name)
                    .fontSize(fx(13))
                    .fontWeight(this.shareTarget === name ? FontWeight.Bold : FontWeight.Medium)
                    .fontColor(this.shareTarget === name ? C.PRIMARY_DK : C.TEXT)
                    .backgroundColor(this.shareTarget === name ? C.TINT : C.GRAY)
                    .border({ width: 1.5, color: this.shareTarget === name ? C.PRIMARY : Color.Transparent })
                    .borderRadius(999)
                    .padding({ left: fx(12), right: fx(12), top: fx(6), bottom: fx(6) })
                    .margin({ right: fx(6), bottom: fx(6) })
                    .onClick(() => {
                      this.shareTarget = name;
                    })
                }, (name: string) => name)
              }
              .width('100%')
              TextInput({ placeholder: '输入其他家人姓名,如:儿子 张志强', text: this.shareTarget })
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
                  this.shareTarget = v;
                })
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)

            Text('将同步发送到该家人账号的「消息中心」并弹窗提醒(支持双账号/双设备接收)')
              .fontSize(fx(12))
              .fontColor(C.MUTED)
              .width('100%')

            // 正在分享时整颗按钮变淡(外层管透明度,内层管按下的反馈)
            Column() {
              this.shareButton()
            }
            .width('100%')
            .opacity(this.sharing ? 0.5 : 1)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(fx(22))
          .backgroundColor(C.CARD)
          .borderRadius(fx(26))
        }
      }
  }
}
