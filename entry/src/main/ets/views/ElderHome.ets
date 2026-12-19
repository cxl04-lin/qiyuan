// 页1 · 老人首页(亮色版):伙伴问候 + "今日一杯"养生卡(主线,点进去是养生页)+ 用药小卡(该吃药了 / 已吃药)
//       + 三行入口(测血压 / 吃药提醒 / 问助手)+ 家人电话。
// 2026-12-18 起 App 以养生为主:原来通栏的用药大卡收成一张白卡,放在养生卡下面,只留一个"已吃药"小按钮。
// 血压、心率是附加功能,收在"测血压"这一行和"健康"页里(体温这一项已去掉);紧急呼救在桌面的「紧急呼救」卡片上(底栏红钮 2026-12-18 去掉了)。
// "问小艺"入口(小艺的半屏对话)暂时没放:它引的 @kit.AgentFrameworkKit 在电脑(2in1)上没有,页面一加载就崩。
// "颐安助手"智能体在小艺开放平台发布、填了 ID 之后,再把 views/ElderHome 和 pages/AiAssistant 对 XiaoyiEntry 的引用加回来
import { router } from '@kit.ArkUI';
import { C, fx, gMed, shCard, sr } from '../common/Theme';
import { Store } from '../common/Store';
import { Contact, Dose, HealthRecord, Medication } from '../common/Model';
import { Phone } from '../common/Phone';
import { Ic, Orb } from '../common/Ui';
import { BoxPhoto, MedPhoto } from '../common/MedPhoto';
import { MedPics } from '../common/MedPics';
import { Notice } from '../common/Notice';
import { Avatar, CircleBtn, Glow, RowItem, Sec, Tile, WhiteCard } from '../common/Kit';
import { Fit } from '../common/Fit';
import { DrugDB, DrugInfo } from '../common/DrugDB';
import { CareDB, Tea } from '../common/CareDB';
import { CareCheck } from '../common/CareCheck';
import { TabIx } from '../common/TabIx';
import { DashCols, DashPage, DashPanel, Note, PadList, QPill, StatRow, sv, StatVal } from '../common/Dash';

@Component
export struct ElderHome {
  @StorageLink('meds') meds: Medication[] = [];
  @StorageLink('elderTab') elderTab: number = 0;
  @StorageLink('contacts') contacts: Contact[] = [];
  @StorageLink('records') records: HealthRecord[] = [];
  @StorageLink('elderName') elderName: string = '张奶奶';
  @StorageLink('fitAreaW') areaW: number = 0;    // 页面可用宽度(vp):够宽时走看板版式(FitFrame 量到尺寸后写进来)

  aboutToAppear(): void {
    Store.init();
  }

  // 今天还没吃的顿,按时间从早到晚。第一条就是现在这一顿(到没到点用 Store.timeDueNow 判断)
  private pending(): Dose[] {
    return Store.pendingDoses(this.meds);
  }

  // 和现在这一顿同一时间、还没吃的几种药(几种药一起吃时,主卡上一起列出来、一键一起打卡)
  private slot(): Medication[] {
    const out: Medication[] = [];
    for (const d of Store.dueDosesOf(this.meds)) {
      const m: Medication | null = Store.medOf(d, this.meds);
      if (m !== null) {
        out.push(m);
      }
    }
    return out;
  }

  // 问候下面的一句:今日一杯是哪款茶 + 今天的用药进度
  private subLine(): string {
    let med: string = '还没有用药计划';
    if (this.meds.length > 0) {
      const total: number = Store.totalCountOf(this.meds);
      const taken: number = Store.takenCountOf(this.meds);
      med = taken >= total ? '今天的药都吃完了' : `今天的药还有 ${total - taken} 次`;
    }
    const t: Tea | null = CareCheck.today(CareDB.seasonNow(new Date().getMonth() + 1), 'elder',
      CareCheck.dayIndex(new Date()), CareCheck.medsOf(this.meds));
    return t !== null ? `今日一杯:${t.name} · ${med}` : med;
  }

  private heroTitle(): string {
    if (this.meds.length === 0) {
      return '还没有用药计划';
    }
    const p: Dose[] = this.pending();
    if (p.length === 0) {
      return '今天的药都吃完了';
    }
    return Store.timeDueNow(p[0].time) ? '该吃药了' : '下一次用药';
  }

  private heroName(): string {
    if (this.meds.length === 0) {
      return '添加药品';
    }
    const s: Medication[] = this.slot();
    if (s.length === 0) {
      return '真棒，明天继续';
    }
    return s.length > 1 ? `${s[0].name} 等 ${s.length} 种` : s[0].name;
  }

  // 主卡上药名前面的药盒照片:现在这一顿排第一的那种药的(这台手机上有照片才放)
  private heroPhoto(): string {
    const s: Medication[] = this.slot();
    if (s.length === 0 || !BoxPhoto.usable(s[0].photoUri ?? '')) {
      return '';
    }
    return s[0].photoUri ?? '';
  }

  // 主卡上药名前面那一块图代表哪种药:现在这一顿排第一的那种;今天的都吃完了就看第一种药。没有用药计划返回 null
  private heroMed(): Medication | null {
    const s: Medication[] = this.slot();
    if (s.length > 0) {
      return s[0];
    }
    return this.meds.length > 0 ? this.meds[0] : null;
  }

  // 主卡第二行:这一顿的时间 + 剂量(几种药一起吃时把每种都列出来)。一天几次的药每顿显示自己的时间
  private heroDose(): string {
    if (this.meds.length === 0) {
      return '拍一张药盒，自动认出药名';
    }
    const s: Medication[] = this.slot();
    const p: Dose[] = this.pending();
    if (s.length === 0 || p.length === 0) {
      return `今天一共 ${Store.totalCountOf(this.meds)} 次，都按时吃了`;
    }
    const note: string = (s[0].note !== undefined && s[0].note.length > 0) ? ` · ${s[0].note}` : '';
    if (s.length > 1) {
      return `${p[0].time} 一共 ${s.length} 种：${s.map((m: Medication): string => m.dose).join('、')}${note}`;
    }
    return `${s[0].dose} · ${p[0].time}${note}`;
  }

  private btnLabel(): string {
    if (this.meds.length === 0) {
      return '添加药品';
    }
    const p: Dose[] = this.pending();
    // 还没到服药时间:按钮换成不显眼的"提前吃药",免得顺手一点就记成了"吃过"
    return p.length > 0 && !Store.timeDueNow(p[0].time) ? '提前吃药' : '已吃药';
  }

  private btnIcon(): string {
    return this.meds.length === 0 ? 'plus' : 'check';
  }

  // 按钮的底:该吃了 / 还没有用药计划 = 白底实心;还没到点 = 透明描边
  private btnSolid(): boolean {
    if (this.meds.length === 0) {
      return true;
    }
    const p: Dose[] = this.pending();
    return p.length === 0 || Store.timeDueNow(p[0].time);
  }

  // 小按钮的底:该吃了 / 还没有用药计划 = 用药绿实心;还没到点("提前吃药")= 用药绿浅底,免得顺手一点就记成了"吃过"
  private btnBg(): LinearGradientOptions {
    return this.btnSolid() ? gMed() : { angle: 180, colors: [[C.MED_T, 0], [C.MED_T, 1]] };
  }

  // 用药小卡第三行:这一顿的时间 + 剂量 + 这种药最要紧的忌口(有"严禁"的就写"严禁")
  private heroSub(): string {
    const base: string = this.heroDose();
    const s: Medication[] = this.slot();
    const m: Medication | null = s.length > 0 ? s[0] : (this.meds.length > 0 ? this.meds[0] : null);
    const info: DrugInfo | null = m !== null ? DrugDB.find(m.name) : null;
    if (info === null || info.avoidLevel === 0) {
      return base;
    }
    return `${base} · ${info.avoidLevel >= 3 ? '严禁' : '忌'}:${DrugDB.avoidBrief(info, 2)}`;
  }

  // 主卡上的按钮:有该吃的药 = 给现在这一顿打卡;还没有用药计划 = 去用药页添加
  private onHero(): void {
    if (this.meds.length === 0) {
      this.elderTab = TabIx.E_MED;
      return;
    }
    const first: string = this.heroName();
    const why: string = Store.takeDueNow();
    if (why.length > 0) {
      Notice.toast(this.getUIContext(), why);
      return;
    }
    // 最后一种药:文字也跟着夸一句(语音播报在 Store.markTaken 里)
    Notice.toast(this.getUIContext(),
      Store.dueMedication() === null ? `${first} 已打卡 · 今天的药都吃完了，真棒` : `${first} 已打卡`);
  }

  // 拉起系统通话,拨打这位紧急联系人的真实电话
  private callContact(p: Contact): void {
    Store.dialContact(this.getUIContext(), p);
  }

  // 吃药提醒 = 语音念出现在该吃的药 + 系统服药通知
  private remind(): void {
    const tip: string = Store.remindMedNow((): void => {
      Notice.toast(this.getUIContext(), '语音服务未连上,已改为文字提醒', 2200);
    });
    Notice.toast(this.getUIContext(), tip, 2200);
  }

  // 用药小卡(次要功能,收成一张白卡):图标 / 药盒照片 + 该吃药了 / 药名 / 剂量时间忌口,右边一个"已吃药"小按钮。
  // 按钮以外的地方点一下进用药页
  @Builder
  medHero() {
    Row({ space: fx(12) }) {
      // 药名前面放这种药的药盒照片(这台手机上才有);没有照片的按剂型放一张实拍的示意图(MedPhoto 里判断);
      // 还没有用药计划时放用药图标块
      if (this.heroMed() !== null) {
        MedPhoto({
          path: this.heroPhoto(), name: (this.heroMed() as Medication).name,
          pick: MedPics.pickOf(MedPics.unique(this.meds.map((m: Medication): string => m.name)), (this.heroMed() as Medication).name),
          d: fx(48)
        })
      } else {
        Tile({ icon: 'pill' })
      }
      Column({ space: fx(2) }) {
        Text(this.heroTitle())
          .fontSize(fx(14))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.MED_TX)
          .maxLines(1)
        Text(this.heroName())
          .fontSize(fx(19))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.TEXT)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.heroSub())
          .fontSize(fx(13))
          .fontColor(C.MUTED)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      // 都吃完了就不放按钮;还没有用药计划时是"添加药品"
      if (this.meds.length === 0 || this.pending().length > 0) {
        Row({ space: fx(5) }) {
          Ic({ name: this.btnIcon(), sz: fx(16), color: this.btnSolid() ? C.WHITE : C.MED_TX, sw: 2.8 })
          Text(this.btnLabel())
            .fontSize(fx(15))
            .fontWeight(FontWeight.Bold)
            .fontColor(this.btnSolid() ? C.WHITE : C.MED_TX)
        }
        .height(fx(40))
        .padding({ left: fx(16), right: fx(16) })
        .justifyContent(FlexAlign.Center)
        .borderRadius(999)
        .linearGradient(this.btnBg())
        .flexShrink(0)
        .onClick(() => {
          this.onHero();
        })
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding(fx(14))
    .borderRadius(fx(24))
    .backgroundColor(C.CARD)
    .shadow(shCard())
    .onClick(() => {
      this.elderTab = TabIx.E_MED;
    })
  }

  // 一位家人:有号码的显示呼叫键;没填号码的只是展示(名字变灰、没有呼叫键),排在有号码的后面
  @Builder
  personRow(p: Contact, last: boolean) {
    Row({ space: fx(12) }) {
      Avatar({ text: p.name.length > 0 ? p.name.substring(0, 1) : '家' })
      Column({ space: fx(2) }) {
        Text(`${p.relation} ${p.name}`)
          .fontSize(fx(17))
          .fontWeight(FontWeight.Medium)
          .fontColor(Phone.canDial(p.phone) ? C.TEXT : C.MUTED)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(Store.displayPhone(p.phone))
          .fontSize(fx(13))
          .fontColor(Phone.canDial(p.phone) ? C.MUTED : C.ORANGE_TX)
          .maxLines(1)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      if (Phone.canDial(p.phone)) {
        CircleBtn({
          icon: 'phone', onTap: () => {
            this.callContact(p);
          }
        })
      }
    }
    .width('100%')
    .constraintSize({ minHeight: fx(62) })
    .padding({ top: fx(10), bottom: fx(10) })
    .border({ width: { bottom: last ? 0 : 0.8 }, color: { bottom: C.LINE } })
    .onClick(() => {
      // 有号码:拉起系统通话;没填号码的只是展示,点一下说明原因
      this.callContact(p);
    })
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
    .backgroundColor(C.BG)
  }

  // 手机竖屏:伙伴问候 + 用药小卡 + 三个入口 + 家人电话。(2026-12-18 晚"今日一杯"的绿色大卡从首页拿掉了,用户嫌难看,挪到养生页)
  @Builder
  phoneBody() {
    Stack() {
      Glow()
      Scroll() {
        Column({ space: fx(14) }) {
          // 伙伴 + 问候:点一下进颐安助手
          Row({ space: fx(12) }) {
            Orb({ sz: fx(48) })
            Column({ space: fx(2) }) {
              Text(Store.greeting(this.elderName))
                .fontSize(fx(25))
                .fontWeight(FontWeight.Bold)
                .fontColor(C.TEXT)
                .maxLines(1)
              Text(this.subLine())
                .fontSize(fx(14))
                .fontColor(C.MUTED)
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
          .onClick(() => {
            router.pushUrl({ url: 'pages/AiAssistant' });
          })

          this.medHero()

          // 三个安静的入口:测血压 / 吃药提醒 / 问助手
          WhiteCard({ list: true }) {
            RowItem({
              icon: 'bp', title: '测血压', sub: '量完后把血压计上的数字记进来', onTap: () => {
                router.pushUrl({ url: 'pages/MeasureVitals' });
              }
            })
            RowItem({
              icon: 'bell', title: '吃药提醒', sub: '念出现在该吃的药', onTap: () => {
                this.remind();
              }
            })
            RowItem({
              icon: 'spark', title: '问助手', sub: '哪里不舒服、药怎么吃，都可以问', last: true, onTap: () => {
                router.pushUrl({ url: 'pages/AiAssistant' });
              }
            })
          }

          Sec({ text: '家人' })
          WhiteCard({ list: true }) {
            ForEach(Store.sortedContacts(this.contacts), (p: Contact, idx: number) => {
              this.personRow(p, idx === Store.sortedContacts(this.contacts).length - 1)
            }, (p: Contact, idx: number) => `${idx}-${p.relation}-${p.name}-${p.phone}`)
          }
        }
        .width('100%')
        .padding({ left: fx(16), right: fx(16), top: fx(10), bottom: fx(6) })
      }
      .width('100%')
      .height('100%')
      .scrollBar(BarState.Off)
      .align(Alignment.Top)
    }
    .width('100%')
    .height('100%')
  }

  // ---------------- 宽屏(平板 / 电脑):看板版式 ----------------
  // 页头(问候 + 快捷入口)、一排数据卡、左"今天的药"右三个入口、最下面"家人"。数字都从订阅着的 meds / records / contacts 现算
  private wide(): boolean {
    return this.areaW >= Fit.BREAK_MD;
  }

  private taken(): number {
    return Store.takenCountOf(this.meds);
  }

  private total(): number {
    return Store.totalCountOf(this.meds);
  }

  private dialable(): number {
    let n: number = 0;
    for (const p of this.contacts) {
      if (Phone.canDial(p.phone)) {
        n++;
      }
    }
    return n;
  }

  private stats(): StatVal[] {
    const t: number = this.taken();
    const n: number = this.total();
    const hr: number = Store.lastHrOf(this.records);
    const high: boolean = Store.lastAbnormalOf(this.records);
    const people: number = Store.sortedContacts(this.contacts).length;
    const ok: number = this.dialable();
    const finished: boolean = this.meds.length > 0 && t >= n;
    return [
      sv('今日用药', `${t}/${n}`, '次', this.meds.length === 0 ? '还没有用药计划' : (finished ? '今天的药都吃完了' : `还差 ${n - t} 次`),
        finished ? 'ok' : 'med', 'pill'),
      sv('最近血压', Store.lastBpOf(this.records), 'mmHg',
        this.records.length === 0 ? '还没量过' : (high ? '偏高,多留意' : this.records[0].label), high ? 'warn' : 'bp', 'bp'),
      sv('脉率', hr > 0 ? `${hr}` : '--', '次/分', hr > 0 ? '最近一次量血压时记的' : '量血压时一起记', 'heart', 'activity'),
      sv('家人', `${people}`, '人', people === 0 ? '还没添加联系人' : (ok === people ? '点一下就能打' : `${ok} 位填了号码`),
        people === 0 ? '' : 'brand', 'users')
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

  // 宽屏"今天的药"里标"该吃了"的那一顿 = 没吃、按时间排第一、而且已经到了服药时间(和用药页高亮的是同一顿)
  private dueKey(): string {
    for (const d of Store.doseList(this.meds)) {
      if (!this.doneOf(d)) {
        return Store.timeDueNow(d.time) ? `${d.medId}:${d.idx}` : '';
      }
    }
    return '';
  }

  private isDue(d: Dose): boolean {
    return `${d.medId}:${d.idx}` === this.dueKey();
  }

  // "家人"一排放几张卡:宽的一栏(电脑 / 平板横屏)4 张,窄一点的(平板竖屏 / 折叠屏展开)2 张
  private perRow(): number {
    return Fit.isLg(this.areaW) ? 4 : 2;
  }

  // "家人"分成几排,每排的第一个是第几个人
  private rowStarts(): number[] {
    const out: number[] = [];
    const n: number = Store.sortedContacts(this.contacts).length;
    for (let i: number = 0; i < n; i += this.perRow()) {
      out.push(i);
    }
    return out;
  }

  // 数据卡点一下去哪:今日用药 → 用药页,最近血压 → 测血压,脉率 → 健康页,家人 → 我的
  private onStat(idx: number): void {
    if (idx === 0) {
      this.elderTab = TabIx.E_MED;
    } else if (idx === 1) {
      router.pushUrl({ url: 'pages/MeasureVitals' });
    } else if (idx === 2) {
      this.elderTab = TabIx.E_HEALTH;
    } else {
      this.elderTab = TabIx.E_ME;
    }
  }

  @Builder
  wideHead() {
    Row({ space: fx(8) }) {
      QPill({
        label: '测血压', icon: 'bp', onTap: () => {
          router.pushUrl({ url: 'pages/MeasureVitals' });
        }
      })
      QPill({
        label: '吃药提醒', icon: 'bell', onTap: () => {
          this.remind();
        }
      })
      QPill({
        label: '问助手', icon: 'spark', onTap: () => {
          router.pushUrl({ url: 'pages/AiAssistant' });
        }
      })
    }
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  wideBody() {
    DashPage({
      title: Store.greeting(this.elderName),
      sub: this.subLine(),
      avatar: this.elderName.substring(0, 1),
      right: (): void => { this.wideHead(); },
      content: (): void => { this.wideMain(); }
    })
  }

  @Builder
  wideMain() {
    StatRow({
      vals: this.stats(), onTap: (idx: number): void => {
        this.onStat(idx);
      }
    })
    DashCols({ ratio: 2, equal: true, left: (): void => { this.wideLeft(); }, right: (): void => { this.wideRight(); } })
  }

  // 左栏:用药小卡 + 今天每一顿(时间 · 药 · 吃了没)
  @Builder
  wideLeft() {
    DashPanel({
      title: '今天的药', more: '去用药页', onMore: (): void => {
        this.elderTab = TabIx.E_MED;
      },
      content: (): void => { this.wideLeftBody(); }
    })
  }

  @Builder
  wideLeftBody() {
    Column({ space: fx(12) }) {
      this.medHero()
      if (this.meds.length > 0) {
        ForEach(Store.doseList(this.meds), (d: Dose, idx: number) => {
          this.wideDose(d, idx === Store.doseList(this.meds).length - 1)
        }, (d: Dose) => `${d.medId}:${d.idx}-${this.doneOf(d) ? '1' : '0'}-${this.isDue(d) ? '1' : '0'}`)
      }
    }
    .width('100%')
  }

  // 今天的一顿:时间 · 药名和剂量 · 吃了没。点一行去用药页打卡(打卡按钮在那一页)
  @Builder
  wideDose(d: Dose, last: boolean) {
    Row({ space: fx(12) }) {
      Text(d.time)
        .fontSize(sr(14, 13))
        .fontWeight(FontWeight.Bold)
        .fontColor(this.isDue(d) ? C.WHITE : C.PRIMARY_DK)
        .padding({ left: fx(10), right: fx(10), top: fx(4), bottom: fx(4) })
        .borderRadius(999)
        .backgroundColor(this.isDue(d) ? C.MED : C.TINT)
        .flexShrink(0)
      Text(`${this.nameOf(d)}${this.doneOf(d) ? '' : (this.isDue(d) ? ' · 该吃了' : ' · 待吃')}`)
        .fontSize(sr(16, 15))
        .fontWeight(this.isDue(d) ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.doneOf(d) ? C.MUTED : C.TEXT)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      if (this.doneOf(d)) {
        Row({ space: fx(4) }) {
          Ic({ name: 'checkc', sz: sr(17, 16), color: C.MED, sw: 2.4 })
          Text('已吃')
            .fontSize(sr(14, 13))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.MED_TX)
        }
        .alignItems(VerticalAlign.Center)
        .flexShrink(0)
      }
    }
    .width('100%')
    .constraintSize({ minHeight: fx(38) })
    .alignItems(VerticalAlign.Center)
    .border({ width: { bottom: last ? 0 : 0.8 }, color: { bottom: C.LINE } })
    .onClick(() => {
      this.elderTab = TabIx.E_MED;
    })
  }

  // 右栏:家人 + 快捷入口两块面板上下摞。左栏"今天的药"比较高,两块摞起来高度和它差不多;还矮的话由 DashCols(equal: true)
  // 把最后那张面板的底边补到和左栏对齐(2026-12-18 用户说电脑上不整齐)。
  // 2026-12-18 晚之前这一栏上面还有一条"今日一杯"的绿色横幅,用户嫌难看,挪到养生页去了(views/CareHero)
  @Builder
  wideRight() {
    Column({ space: fx(14) }) {
      this.wideFamily()
      DashPanel({
        title: '快捷入口', pad: 0,
        content: (): void => { this.wideEntries(); }
      })
    }
    .width('100%')
  }

  @Builder
  wideEntries() {
    PadList() {
      RowItem({
        icon: 'bp', title: '测血压', sub: '量完后把血压计上的数字记进来', onTap: () => {
          router.pushUrl({ url: 'pages/MeasureVitals' });
        }
      })
      RowItem({
        icon: 'bell', title: '吃药提醒', sub: '念出现在该吃的药', onTap: () => {
          this.remind();
        }
      })
      RowItem({
        icon: 'spark', title: '问助手', sub: '哪里不舒服、药怎么吃，都可以问', last: true, onTap: () => {
          router.pushUrl({ url: 'pages/AiAssistant' });
        }
      })
    }
  }

  // 整行:家人,一人一张卡(有号码的带呼叫键)
  @Builder
  wideFamily() {
    DashPanel({
      title: '家人', more: '去管理', onMore: (): void => {
        this.elderTab = TabIx.E_ME;
      },
      content: (): void => { this.wideFamilyBody(); }
    })
  }

  @Builder
  wideFamilyBody() {
    if (Store.sortedContacts(this.contacts).length === 0) {
      Note({ text: '还没有添加家人联系方式,在"我的"里添加' })
    }
    ForEach(this.rowStarts(), (from: number) => {
      Row({ space: fx(14) }) {
        ForEach(Store.sortedContacts(this.contacts).slice(from, from + this.perRow()), (p: Contact, i: number) => {
          this.personCard(p)
        }, (p: Contact, i: number) => `${from + i}-${p.relation}-${p.name}-${p.phone}`)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
    }, (from: number) => `${from}-${this.perRow()}`)
  }

  @Builder
  personCard(p: Contact) {
    Row({ space: fx(12) }) {
      Avatar({ text: p.name.length > 0 ? p.name.substring(0, 1) : '家' })
      Column({ space: fx(2) }) {
        Text(`${p.relation} ${p.name}`)
          .fontSize(sr(16, 15))
          .fontWeight(FontWeight.Medium)
          .fontColor(Phone.canDial(p.phone) ? C.TEXT : C.MUTED)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(Phone.canDial(p.phone) ? Store.displayPhone(p.phone) : '还没填号码')
          .fontSize(sr(13, 12))
          .fontColor(Phone.canDial(p.phone) ? C.MUTED : C.ORANGE_TX)
          .maxLines(1)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      if (Phone.canDial(p.phone)) {
        CircleBtn({
          icon: 'phone', onTap: () => {
            this.callContact(p);
          }
        })
      }
    }
    .layoutWeight(1)
    .padding({ left: fx(14), right: fx(12), top: fx(12), bottom: fx(12) })
    .borderRadius(fx(18))
    .backgroundColor(C.BG)
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      this.callContact(p);
    })
  }
}
