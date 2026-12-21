// 页5 · 家人守护总览(亮色版,常规字号):老人姓名 → 三项数字(今日用药 / 最新血压 / 待处理)→ 需要处理的一件事
//       → “打电话”“提醒吃药”两个按钮 → 今日养生(老人今天适合喝的那一杯)→ 本周报告 / 问助手两行。
//       老人今天的情况一屏看完,老人刚打的卡、发来的消息在顶部横幅里出现。
// 设计稿上没画的功能都没丢:告警中心、报告、设置各在自己的标签页;提醒复测在告警页;点头像 / 名字切换查看哪位老人(含“管理老人”)。
// 这一屏的数据都是"当前查看的这一位老人"的:换了老人,数字、用药、养生茶跟着换,上一位老人的横幅收起、消息只留档(2026-12-20 用户要求)。
// 居家环境(明火 / 燃气)按“去掉南向传感器”的方案不再展示,远程消警的链接也一并去掉。
// 文案只写真实数据:目前没有手表 / 血压计接入,所以是“最新血压”,不写“实时”“手表在线”。
import { router } from '@kit.ArkUI';
import { C, fx, gBrand, shBtn, shCard, shLg, sr } from '../common/Theme';
import { Store } from '../common/Store';
import { Alert, DayLog, Dose, ElderProfile, HealthRecord, Medication, TeaParams } from '../common/Model';
import { Ic } from '../common/Ui';
import { Notice, NoticeData } from '../common/Notice';
import { Avatar, Glow, Pill, RowItem, St, WhiteCard } from '../common/Kit';
import { Fit } from '../common/Fit';
import { CareDB, Tea } from '../common/CareDB';
import { CareCheck } from '../common/CareCheck';
import { CarePics } from '../common/CarePics';
import { Presence } from '../common/Presence';
import { ActionCard, DashCols, DashPage, DashPanel, Note, PadList, QPill, StatRow, sv, StatVal } from '../common/Dash';
import { TabIx } from '../common/TabIx';

@Component
export struct FamilyOverview {
  @StorageLink('alerts') alerts: Alert[] = [];
  @StorageLink('peerOnline') peerOnline: boolean = false;     // 老人手机在不在线(心跳,见 common/Presence)
  @StorageLink('meds') meds: Medication[] = [];            // 订阅:老人端打卡后刷新"今日用药"和"需要处理的事"
  @StorageLink('records') records: HealthRecord[] = [];    // 订阅:血压变化后刷新"最新血压"
  @StorageLink('logs') logs: DayLog[] = [];                // 订阅:本周报告那一行随老人切换刷新
  @StorageLink('familyTab') @Watch('onTabChange') familyTab: number = 0;
  @StorageLink('elderName') elderName: string = '张奶奶';
  @StorageLink('elderAge') elderAge: number = 72;
  @StorageLink('elderLiveAlone') elderLiveAlone: boolean = true;
  @StorageLink('boundElders') boundElders: ElderProfile[] = [];
  @StorageLink('activeElderId') activeElderId: string = '';
  // 药库是从本机数据库异步读出来的:读完才能算出"今天这杯茶和老人在吃的药有没有交叉"(见 careState)
  @StorageLink('drugDbReady') dbReady: boolean = false;
  @State showElderMenu: boolean = false;   // 页头的切换老人下拉菜单
  @State headerH: number = 44;             // 页头的实际高度:下拉菜单紧贴在它下面(字体放大后页头跟着变高)
  @StorageLink('fitAreaW') areaW: number = 0;    // 页面可用宽度(vp):够宽时走看板版式(FitFrame 量到尺寸后写进来)

  aboutToAppear(): void {
    Store.init();
  }

  // 切到别的标签页时收起下拉菜单,免得切回来还挂着
  onTabChange(): void {
    this.showElderMenu = false;
  }

  private pendingCount(): number {
    return this.alerts.filter((a: Alert): boolean => a.status === 'pending').length;
  }

  // "老人手机在不在":得是当前查看的这位老人自己的手机(绑了几位老人时,另一位老人的手机在线不算到这位头上,见 Presence.onlineFor)
  private elderOnline(): boolean {
    return this.peerOnline && Presence.onlineFor(this.elderName);
  }

  // 最该先处理的一条待处理告警:紧急的排最前,同级里新的在前
  private latestPending(): Alert | null {
    for (const a of this.alerts) {
      if (a.status === 'pending' && a.level === '紧急') {
        return a;
      }
    }
    for (const a of this.alerts) {
      if (a.status === 'pending') {
        return a;
      }
    }
    return null;
  }

  private typeLabel(type: string): string {
    if (type === 'sos') { return '紧急呼救'; }
    if (type === 'health') { return '血压偏高'; }
    if (type === 'inactivity') { return '长时间无活动'; }
    if (type === 'medMiss') { return '药品漏服'; }
    return '告警';
  }

  // ---------- 今天的情况 ----------
  // 下一顿(今天还没吃、按时间排最先的那一顿;都吃完了是 null)。还没到点也会返回它
  private dueDose(): Dose | null {
    return Store.dueDoseOf(this.meds);
  }

  // "早 8:00" → "早间"、"午 12:00" → "午间"、"晚 18:30" → "晚间"
  private mealWord(d: Dose): string {
    const t: string = d.time;
    if (t.startsWith('早')) { return '早间'; }
    if (t.startsWith('午')) { return '午间'; }
    if (t.startsWith('晚')) { return '晚间'; }
    return t;
  }

  // 这一顿到点多久了:"8 分钟前""2 小时前"
  private agoText(d: Dose): string {
    const now: Date = new Date();
    const mins: number = now.getHours() * 60 + now.getMinutes() - Store.timeMinutes(d.time);
    if (mins < 1) { return '刚到点'; }
    if (mins < 60) { return `${mins} 分钟前`; }
    return `${Math.floor(mins / 60)} 小时前`;
  }

  private takenCount(): number {
    return Store.takenCountOf(this.meds);
  }

  private totalCount(): number {
    return Store.totalCountOf(this.meds);
  }

  private lastBpAbn(): boolean {
    return this.records.length > 0 && this.records[0].abnormal;
  }

  private weekAvgText(): string {
    const w: DayLog[] = this.logs.slice(Math.max(0, this.logs.length - 7));
    return w.length > 0 ? `${Store.avgOf(w)}/${Store.avgDiaOf(w)}` : '--/--';
  }

  private reportSub(): string {
    const w: DayLog[] = this.logs.slice(Math.max(0, this.logs.length - 7));
    const bp: string = w.length > 0 ? `血压平均 ${this.weekAvgText()}` : '还没有血压记录';
    return `${bp} · 用药${Store.medWeekText()}`;
  }

  // ---------- 需要处理的一件事 ----------
  // 有待处理的告警先看告警;没有的话是"该吃的药还没吃";都没有就报平安
  private alertTitle(): string {
    const a: Alert | null = this.latestPending();
    if (a !== null) {
      return this.typeLabel(a.type);
    }
    if (this.meds.length === 0) {
      return '还没有用药计划';
    }
    const due: Dose | null = this.dueDose();
    if (due === null) {
      return '一切安好';
    }
    return Store.timeDueNow(due.time) ? `${this.mealWord(due)}用药还没吃` : `下一次用药 ${due.time}`;
  }

  private alertSub(): string {
    const a: Alert | null = this.latestPending();
    if (a !== null) {
      const more: string = this.pendingCount() > 1 ? ` · 共 ${this.pendingCount()} 条待处理` : '';
      return `${a.content} · ${a.time}${more}`;
    }
    if (this.meds.length === 0) {
      return '老人在手机上添加药品后，这里会显示用药进度';
    }
    const due: Dose | null = this.dueDose();
    if (due === null) {
      return '今天的药都吃完了，没有待处理的告警';
    }
    const m: Medication | null = Store.medOf(due, this.meds);
    if (Store.timeDueNow(due.time)) {
      return `${due.time} 的${m !== null ? m.name : '药'}还没打卡 · ${this.agoText(due)}`;
    }
    return `${m !== null ? m.name : ''} ${m !== null ? m.dose : ''} · ${due.time}`;
  }

  // 浅色底:紧急告警浅红、要留意的浅黄、一切安好浅绿、还没到点 / 没有用药计划白底
  private alertWash(): ResourceColor {
    const a: Alert | null = this.latestPending();
    if (a !== null) {
      return a.level === '紧急' ? C.RED_TINT : C.ORANGE_TINT;
    }
    if (this.meds.length === 0) {
      return '';
    }
    const due: Dose | null = this.dueDose();
    if (due === null) {
      return C.OK_TINT;
    }
    return Store.timeDueNow(due.time) ? C.ORANGE_TINT : '';
  }

  // 这张卡点一下要不要跳去告警页(有告警、或者该吃的药还没吃时才有下一步)
  private alertTap(): boolean {
    if (this.latestPending() !== null) {
      return true;
    }
    const due: Dose | null = this.dueDose();
    return due !== null && Store.timeDueNow(due.time);
  }

  // ---------- 两个按钮 ----------
  // 打电话:拨打当前查看老人的真实号码
  private callElder(): void {
    Store.dialElder(this.getUIContext());
  }

  // 提醒吃药:老人端顶部会弹提醒条(上面带"已吃药"按钮)并语音播报现在该吃的药
  private remindMed(): void {
    Store.sendMessage('reminder', '该吃药了,请按时服药并打卡');
    // 不在家人手机上发服药通知:老人端收到这条提醒时自己会弹通知并语音播报。
    // 回执按老人手机在不在线说(在线状态来自心跳,见 common/Presence),不把"没送到"说成"已送达"
    Notice.toast(this.getUIContext(), Store.remindHint(), 2800);
  }

  private btnBg(primary: boolean): LinearGradientOptions {
    if (primary) {
      return gBrand();
    }
    return { angle: 180, colors: [[C.TINT, 0], [C.TINT, 1]] };
  }

  private btnSh(primary: boolean): ShadowOptions {
    if (primary) {
      return shBtn();
    }
    return { radius: 0, color: 'rgba(0,0,0,0)', offsetY: 0 };
  }

  // ---------- 今日养生 ----------
  // 老人今天适合喝的那一杯:和老人端养生页"今日一杯"是同一套选法(当季、适合老人、避开和"在吃的药"
  // 要"先问医生"的茶,按日期轮换,见 CareCheck.today)。按老人算,不看这台手机是老人端还是家人端
  private careTea(): Tea | null {
    const d: Date = new Date();
    return CareCheck.today(CareDB.seasonNow(d.getMonth() + 1), 'elder', CareCheck.dayIndex(d), CareCheck.medsOf(this.meds));
  }

  private teaNow(): Tea {
    return this.careTea() as Tea;
  }

  // 这杯茶和老人在吃的药的交叉等级:0 没交叉 / 1 要留意(2 的不会被选进来)
  private careLevel(): number {
    return CareCheck.worst(CareCheck.cautions(this.teaNow(), CareCheck.medsOf(this.meds)));
  }

  // 茶名后面的小标:药库读完之前不写"和药不冲突"(还没算出来)。
  // 字数按手机版量过:照片 84 + 这一列约 198 宽,"今日一杯"加上小标一行放得下("和现在的药不冲突"8 个字会顶出去)
  private careState(): string {
    if (this.careLevel() >= 1) {
      return '和药要留意';
    }
    return this.dbReady ? '和药不冲突' : '';
  }

  private openCare(): void {
    if (this.careTea() === null) {
      return;
    }
    const p: TeaParams = { id: this.teaNow().id };
    router.pushUrl({ url: 'pages/TeaDetail', params: p });
  }

  // 今日养生的一行:茶的照片 + "今日一杯"小标和药的关系 + 茶名 + 适合谁,点一下进做法页。
  // 手机上放在白卡里(照片 84),宽屏面板里照片小一号
  @Builder
  careRow(pic: number) {
    Row({ space: fx(14) }) {
      Image(CarePics.tea(this.teaNow().id))
        .width(fx(pic))
        .height(fx(pic))
        .borderRadius(fx(Math.round(pic / 4.2)))
        .objectFit(ImageFit.Cover)
        .draggable(false)
      Column({ space: fx(4) }) {
        Row({ space: fx(8) }) {
          Row({ space: fx(6) }) {
            Ic({ name: 'sun', sz: fx(16), color: C.CARE_TX, sw: 2.4 })
            Text('今日一杯')
              .fontSize(fx(13))
              .fontWeight(FontWeight.Bold)
              .fontColor(C.CARE_TX)
          }
          .alignItems(VerticalAlign.Center)
          if (this.careState().length > 0) {
            St({ text: this.careState(), kind: this.careLevel() >= 1 ? 'warn' : 'ok' })
          }
        }
        .alignItems(VerticalAlign.Center)
        Text(this.teaNow().name)
          .fontSize(fx(19))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.TEXT)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.teaNow().forText)
          .fontSize(fx(13))
          .fontColor(C.MUTED)
          .lineHeight(fx(19))
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Ic({ name: 'right', sz: fx(18), color: C.CHEV, sw: 2.4 })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      this.openCare();
    })
  }

  // 手机上的"今日养生"卡(没有适合的茶时整张不画)
  @Builder
  careCard() {
    if (this.careTea() !== null) {
      WhiteCard() {
        this.careRow(84)
      }
    }
  }

  // 宽屏"今日养生"面板里的内容
  @Builder
  wideCareBody() {
    if (this.careTea() === null) {
      Note({ text: '这个季节还没有适合老人的茶饮' })
    } else {
      this.careRow(72)
    }
  }

  // 页头:头像 + 老人名字 + 年龄 · 居住情况。绑了多位老人时点头像或名字弹出切换菜单;只绑一位时点了没反应
  @Builder
  headRow() {
    Row({ space: fx(12) }) {
      Avatar({ text: this.elderName.length > 0 ? this.elderName.slice(0, 1) : '张', d: 46 })
      Column({ space: fx(2) }) {
        Row({ space: fx(4) }) {
          Text(this.elderName)
            .fontSize(fx(22))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.TEXT)
            .maxLines(1)
          if (this.boundElders.length > 1) {
            Ic({ name: 'down', sz: fx(14), color: C.MUTED, sw: 2.4 })
          }
        }
        .alignItems(VerticalAlign.Center)
        Text(`${this.elderAge} 岁 · ${this.elderLiveAlone ? '独居' : '家人同住'}`)
          .fontSize(fx(13))
          .fontColor(C.MUTED)
          .maxLines(1)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      // 老人手机在不在线(心跳报上来的真实状态):在线时提醒能马上送到,离线时提醒可能收不到
      St({ text: this.elderOnline() ? '老人手机在线' : '老人手机离线', kind: this.elderOnline() ? 'ok' : 'muted' })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .constraintSize({ minHeight: fx(50) })
    .onClick(() => {
      if (this.boundElders.length > 1) {
        this.showElderMenu = !this.showElderMenu;
      }
    })
    .onAreaChange((_old: Area, now: Area): void => {
      const h: number = Number(now.height);
      if (h > 0) {
        this.headerH = h;
      }
    })
  }

  // 三项数字里的一栏:标签 / 数字 / 小一号的后缀
  @Builder
  statCell(label: string, value: string, small: string, first: boolean, color: ResourceColor) {
    Column({ space: fx(4) }) {
      Text(label)
        .fontSize(fx(12.5))
        .fontWeight(FontWeight.Bold)
        .fontColor(C.MUTED)
        .maxLines(1)
      Row({ space: fx(2) }) {
        Text(value)
          .fontSize(fx(24))
          .fontWeight(FontWeight.Bold)
          .fontColor(color)
          .maxLines(1)
        if (small.length > 0) {
          Text(small)
            .fontSize(fx(14))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.MUTED)
            .maxLines(1)
            .margin({ bottom: fx(2) })
        }
      }
      .alignItems(VerticalAlign.Bottom)
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Center)
    .padding({ top: fx(14), bottom: fx(14) })
    .border({ width: { left: first ? 0 : 0.8 }, color: { left: C.LINE } })
  }

  // 三项数字:今日用药 / 最新血压 / 待处理。数值在 builder 里现算(读的是页面订阅着的 this.meds / records / alerts),老人端一打卡就刷新
  @Builder
  statsCard() {
    WhiteCard({ hPad: 4 }) {
      Row() {
        this.statCell('今日用药',
          this.totalCount() > 0 ? `${this.takenCount()}` : '--',
          this.totalCount() > 0 ? `/${this.totalCount()}` : '', true, this.takenCount() >= this.totalCount() ? C.MED_TX : C.TEXT)
        this.statCell('最新血压',
          this.records.length > 0 ? `${this.records[0].sys}` : '--',
          this.records.length > 0 ? `/${this.records[0].dia}` : '', false, this.lastBpAbn() ? C.ORANGE_TX : C.BP_TX)
        this.statCell('待处理', `${this.pendingCount()}`, this.pendingCount() > 0 ? ' 件' : '', false,
          this.pendingCount() > 0 ? C.SOS_TX : C.TEXT)
      }
      .width('100%')
    }
  }

  // 需要处理的一件事(或者报平安):有下一步时右边一个箭头,点一下去告警页
  @Builder
  alertCard() {
    Row({ space: fx(10) }) {
      Column({ space: fx(3) }) {
        Text(this.alertTitle())
          .fontSize(fx(16))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.TEXT)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.alertSub())
          .fontSize(fx(13))
          .fontColor(C.MUTED)
          .lineHeight(fx(19))
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      if (this.alertTap()) {
        Ic({ name: 'right', sz: fx(18), color: C.CHEV, sw: 2.2 })
      }
    }
    .width('100%')
    .padding({ left: fx(18), right: fx(18), top: fx(16), bottom: fx(16) })
    .borderRadius(fx(24))
    .linearGradient({ angle: 100, colors: [[this.alertWash() === '' ? C.CARD : this.alertWash(), 0], [C.CARD, 0.72]] })
    .shadow(shCard())
    .onClick(() => {
      if (this.alertTap()) {
        this.familyTab = TabIx.F_ALERT;
      }
    })
  }

  // “打电话”(这一屏唯一的主按钮)和“提醒吃药”(安静的浅底按钮),一人一半宽
  @Builder
  halfBtn(label: string, icon: string, primary: boolean, onTap: () => void) {
    Row({ space: fx(6) }) {
      Ic({ name: icon, sz: fx(19), color: primary ? C.WHITE : C.PRIMARY_DK, sw: 2.6 })
      Text(label)
        .fontSize(fx(16))
        .fontWeight(FontWeight.Bold)
        .fontColor(primary ? C.WHITE : C.PRIMARY_DK)
        .maxLines(1)
    }
    .layoutWeight(1)
    .height(fx(46))
    .justifyContent(FlexAlign.Center)
    .borderRadius(999)
    .linearGradient(this.btnBg(primary))
    .shadow(this.btnSh(primary))
    .onClick(() => {
      onTap();
    })
  }

  // 切换老人的下拉菜单(绑了多位老人时点头像 / 名字弹出);点外面收起
  @Builder
  elderMenu() {
    Column()
      .width('100%')
      .height('100%')
      .backgroundColor(Color.Transparent)
      .onClick(() => {
        this.showElderMenu = false;
      })
    Column() {
      this.elderMenuCard()
    }
    .width('100%')
    .padding({ left: fx(16), right: fx(16) })
    .position({ x: 0, y: fx(10) + this.headerH + fx(4) })
  }

  // 下拉菜单里那张卡本身
  @Builder
  elderMenuCard() {
    Column() {
      ForEach(this.boundElders, (e: ElderProfile) => {
        Row({ space: fx(10) }) {
          Avatar({ text: e.name.length > 0 ? e.name.slice(0, 1) : '老', d: 38 })
          Text(e.name)
            .fontSize(fx(16))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.TEXT)
            .maxLines(1)
          Text(`${e.age}岁`)
            .fontSize(fx(13))
            .fontColor(C.MUTED)
          Blank()
          if (e.id === this.activeElderId) {
            Ic({ name: 'check', sz: fx(18), color: C.PRIMARY_DK, sw: 2.6 })
          }
        }
        .width('100%')
        .constraintSize({ minHeight: fx(52) })
        .padding({ left: fx(14), right: fx(14) })
        .alignItems(VerticalAlign.Center)
        .onClick(async () => {
          this.showElderMenu = false;
          if (e.id !== this.activeElderId) {
            await Store.switchElder(e.id);
            // 顶上还留着上一位老人的吃药打卡 / 提醒 / 周报横幅:收起来,这一屏只留当前这位老人的。
            // 紧急告警和来电不分是哪位老人的,留着;没说是哪位老人的横幅也不动
            Notice.dismissMessagesUnless((d: NoticeData): boolean =>
              d.kind === 'sos' || d.kind === 'call' || d.elderId.length === 0 || d.elderId === e.id);
            Notice.toast(this.getUIContext(), `已切换查看：${e.name}`, 1500);
          }
        })
      }, (e: ElderProfile) => `${e.id}-${e.name}-${this.activeElderId === e.id}`)

      Row()
        .width('100%')
        .height(0.8)
        .backgroundColor(C.LINE)

      Row({ space: fx(6) }) {
        Ic({ name: 'sliders', sz: fx(16), color: C.PRIMARY_DK, sw: 2 })
        Text('管理老人（添加 / 解绑）')
          .fontSize(fx(14))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.PRIMARY_DK)
        Blank()
        Ic({ name: 'right', sz: fx(15), color: C.CHEV, sw: 2 })
      }
      .width('100%')
      .constraintSize({ minHeight: fx(48) })
      .padding({ left: fx(14), right: fx(14) })
      .alignItems(VerticalAlign.Center)
      .onClick(() => {
        this.showElderMenu = false;
        this.familyTab = TabIx.F_ME;
      })
    }
    .width('100%')
    .backgroundColor(C.CARD)
    .borderRadius(fx(24))
    .clip(true)
    .shadow(shLg())
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      if (this.wide()) {
        this.wideBody()
      } else {
        this.phoneBody()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C.BG)
  }

  // 手机竖屏:页头 + 三项数字 + 需要处理的一件事 + 打电话 / 提醒吃药 + 两个入口
  @Builder
  phoneBody() {
    Stack({ alignContent: Alignment.Top }) {
      // 页面主体
      Glow()
      Scroll() {
        Column({ space: fx(14) }) {
          this.headRow()

          this.statsCard()

          this.alertCard()

          Row({ space: fx(10) }) {
            this.halfBtn('打电话', 'phone', true, (): void => {
              this.callElder();
            })
            this.halfBtn('提醒吃药', 'bell', false, (): void => {
              this.remindMed();
            })
          }
          .width('100%')

          this.careCard()

          WhiteCard({ list: true }) {
            RowItem({
              icon: 'chart', title: '本周报告', sub: this.reportSub(), onTap: () => {
                this.familyTab = TabIx.F_REPORT;
              }
            })
            // 问助手:家人也能问(老人今天怎么样、这种药怎么吃)。原来是一个圆钮,现在收成安静的一行
            RowItem({
              icon: 'spark', title: '问助手', sub: '老人今天的情况、药怎么吃，都可以问', last: true, onTap: () => {
                router.pushUrl({ url: 'pages/AiAssistant' });
              }
            })
          }
        }
        .width('100%')
        .padding({ left: fx(16), right: fx(16), top: fx(10), bottom: fx(6) })
      }
      .width('100%')
      .height('100%')
      .scrollBar(BarState.Off)
      .align(Alignment.Top)

      // 切换老人的下拉菜单作为浮层盖在页面上
      if (this.showElderMenu) {
        this.elderMenu()
      }
    }
    .width('100%')
    .height('100%')
  }

  // ==================== 宽屏(平板 / 电脑):看板版式 ====================
  // 页头(老人 + 老人手机在不在线 + 打电话 / 提醒吃药)、一排数据卡、左"需要处理 + 今日用药"右"本周报告 / 问助手 / 本周血压"
  private wide(): boolean {
    return this.areaW >= Fit.BREAK_MD;
  }

  // 本周(最近 7 条)的血压记录,老的在前
  private week(): DayLog[] {
    return this.logs.slice(Math.max(0, this.logs.length - 7));
  }

  private stats(): StatVal[] {
    const t: number = this.takenCount();
    const n: number = this.totalCount();
    const hr: number = Store.lastHrOf(this.records);
    const pend: number = this.pendingCount();
    const top: Alert | null = this.latestPending();
    return [
      sv('今日用药', n > 0 ? `${t}/${n}` : '--/--', '次', n === 0 ? '还没有用药计划' : (t >= n ? '都吃完了' : `还差 ${n - t} 次`),
        n > 0 && t >= n ? 'ok' : 'med', 'pill'),
      sv('最新血压', this.records.length > 0 ? `${this.records[0].sys}/${this.records[0].dia}` : '--/--', 'mmHg',
        this.records.length > 0 ? this.records[0].label : '还没量过', this.lastBpAbn() ? 'warn' : 'bp', 'bp'),
      sv('待处理', `${pend}`, '件', pend > 0 ? (top !== null && top.level === '紧急' ? '有紧急告警' : '去告警页处理') : '没有待处理的告警',
        pend > 0 ? 'sos' : 'ok', 'alert'),
      sv('脉率', hr > 0 ? `${hr}` : '--', '次/分', hr > 0 ? '最近一次量到的' : '还没量过', 'heart', 'activity')
    ];
  }

  private nameOf(d: Dose): string {
    const m: Medication | null = Store.medOf(d, this.meds);
    return m !== null ? m.name : '';
  }

  private doneOf(d: Dose): boolean {
    const m: Medication | null = Store.medOf(d, this.meds);
    return m !== null && Store.isDoseTakenToday(m, d.idx);
  }

  // 收缩压 100~175 映射到柱高 8~72
  private barH(sys: number): number {
    const t: number = Math.max(0, Math.min(1, (sys - 100) / 75));
    return Math.round(fx(8) + t * fx(64));
  }

  @Builder
  wideHead() {
    Row({ space: fx(8) }) {
      St({ text: this.elderOnline() ? '老人手机在线' : '老人手机离线', kind: this.elderOnline() ? 'ok' : 'muted' })
      QPill({
        label: '提醒吃药', icon: 'bell', onTap: (): void => {
          this.remindMed();
        }
      })
      // 打电话:这一屏唯一的实心按钮
      Pill({
        label: '打电话', icon: 'phone', kind: 'brand', small: true, onTap: (): void => {
          this.callElder();
        }
      })
    }
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  wideBody() {
    Stack({ alignContent: Alignment.Top }) {
      DashPage({
        title: this.elderName,
        sub: `${this.elderAge}岁 · ${this.elderLiveAlone ? '独居' : '家人同住'}`,
        avatar: this.elderName.length > 0 ? this.elderName.slice(0, 1) : '张',
        caret: this.boundElders.length > 1,
        right: (): void => {
          this.wideHead();
        },
        content: (): void => {
          this.wideMain();
        },
        onTitle: (): void => {
          // 绑了多位老人:点头像或名字弹出切换菜单
          if (this.boundElders.length > 1) {
            this.showElderMenu = !this.showElderMenu;
          }
        }
      })

      // 切换老人的下拉菜单:盖在页面上,贴着页头下面、靠左(点外面收起)
      if (this.showElderMenu) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor(Color.Transparent)
          .onClick(() => {
            this.showElderMenu = false;
          })
        Row() {
          Column() {
            this.elderMenuCard()
          }
          .width(fx(320))
        }
        .width('100%')
        .padding({ left: fx(24), top: fx(80) })
        .alignItems(VerticalAlign.Top)
        .hitTestBehavior(HitTestMode.Transparent)
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  wideMain() {
    StatRow({
      vals: this.stats(), onTap: (idx: number): void => {
        // 数据卡:点"待处理"去告警页,其余的不响应(下面面板里就是)
        if (idx === 2) {
          this.familyTab = TabIx.F_ALERT;
        }
      }
    })
    DashCols({
      ratio: 2, equal: true, left: (): void => {
        this.wideLeft();
      }, right: (): void => {
        this.wideRight();
      }
    })
  }

  // 左栏:没吃的药提醒 + "今日用药" + "今日养生"(两栏的最后都是卡片:DashCols equal 会把矮的一栏的底边补齐)
  @Builder
  wideLeft() {
    Column({ space: fx(14) }) {
      this.alertCard()
      DashPanel({
        title: '今日用药', sub: `已服 ${this.takenCount()} 次 · 共 ${this.totalCount()} 次`, pad: 0,
        content: (): void => {
          this.wideDoseBody();
        }
      })
      DashPanel({
        title: '今日养生', sub: `${this.seasonWord()} · 按老人在吃的药避开了要问医生的`, pad: 18,
        content: (): void => {
          this.wideCareBody();
        }
      })
    }
    .width('100%')
  }

  // 现在是什么季("冬季" / "夏季" …):今日养生面板的小标
  private seasonWord(): string {
    const s: string = CareDB.seasonNow(new Date().getMonth() + 1);
    return s.length > 0 ? `${s}季` : '';
  }

  // 老人今天的每一顿:时间 · 药 · 吃了没(老人端一打卡这里就刷新)
  @Builder
  wideDoseBody() {
    PadList() {
      if (this.meds.length === 0) {
        Note({ text: '老人在手机上添加药品后，这里会显示用药进度' })
      }
      ForEach(Store.doseList(this.meds), (d: Dose, idx: number) => {
        Row({ space: fx(12) }) {
          Text(d.time)
            .fontSize(sr(14, 13))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.PRIMARY_DK)
            .padding({ left: fx(10), right: fx(10), top: fx(4), bottom: fx(4) })
            .borderRadius(999)
            .backgroundColor(C.TINT)
            .flexShrink(0)
          Text(`${this.nameOf(d)}${this.doneOf(d) ? '' : (Store.timeDueNow(d.time) ? ' · 还没吃' : ' · 待吃')}`)
            .fontSize(sr(16, 15))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.doneOf(d) ? C.MUTED : C.TEXT)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          if (this.doneOf(d)) {
            Text('已吃')
              .fontSize(sr(14, 13))
              .fontWeight(FontWeight.Bold)
              .fontColor(C.MED_TX)
              .flexShrink(0)
          }
        }
        .width('100%')
        .constraintSize({ minHeight: fx(40) })
        .alignItems(VerticalAlign.Center)
        .border({ width: { bottom: idx === Store.doseList(this.meds).length - 1 ? 0 : 0.8 }, color: { bottom: C.LINE } })
      }, (d: Dose) => `${d.medId}:${d.idx}-${this.doneOf(d) ? '1' : '0'}`)
    }
  }

  @Builder
  wideRight() {
    Column({ space: fx(14) }) {
      ActionCard({
        icon: 'chart', title: '本周报告', sub: this.reportSub(), onTap: () => {
          this.familyTab = TabIx.F_REPORT;
        }
      })
      ActionCard({
        icon: 'spark', title: '问助手', sub: '老人今天的情况、药怎么吃，都可以问', onTap: () => {
          router.pushUrl({ url: 'pages/AiAssistant' });
        }
      })
      DashPanel({
        title: '本周血压', sub: '最近 7 次,偏高的是琥珀色', pad: 18,
        content: (): void => {
          this.wideWeekBody();
        }
      })
    }
    .width('100%')
  }

  @Builder
  wideWeekBody() {
    if (this.week().length === 0) {
      Note({ text: '还没有血压记录' })
    } else {
      Row({ space: fx(8) }) {
        ForEach(this.week(), (d: DayLog) => {
          Column() {
            Column()
              .layoutWeight(1)
            Column()
              .width('100%')
              .height(this.barH(d.sys))
              .borderRadius({ topLeft: fx(3), topRight: fx(3) })
              .backgroundColor(Store.abnormal(d.sys, d.dia) ? C.WARN_BAR : C.BAR_BG)
            Text(`${d.sys}`)
              .fontSize(fx(10))
              .fontColor(C.MUTED)
              .maxLines(1)
              .margin({ top: fx(4) })
          }
          .layoutWeight(1)
          .height(fx(92))
          .alignItems(HorizontalAlign.Center)
        }, (d: DayLog) => `w-${d.day}-${d.sys}-${d.dia}`)
      }
      .width('100%')
      .alignItems(VerticalAlign.Bottom)
    }
  }
}
