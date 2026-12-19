// 页2 · 用药(亮色版)= 今日打卡:今天的药按时间从早到晚,一行一顿。
// 吃过的行首是绿色对勾(右边"撤销");现在该吃的那行浅绿底,下面带这一屏唯一的实心"已吃药";还没到点的也能提前打卡(描边小按钮)。
// "我的药品"(展开后可删除,点一种看它的忌口)和"吃药提醒""忌口查一查"放在页面底部当次要入口;添加药品还是跳全屏的 pages/AddMedicine
// 每一行药名下面带一行最要紧的忌口("忌:西柚、酒"),数据来自本机药品库(见 common/DrugRepo / DrugDB)
// 2026-12-18 晚用户说"忌口可以放进用药那边":养生页原来的"你在吃的药,喝茶要留意"挪到了这一页(每种药一行,见下面的 teaCareBody)
import { router } from '@kit.ArkUI';
import { C, fx, gMed, shCard } from '../common/Theme';
import { Store } from '../common/Store';
import { Dose, DietParams, Medication } from '../common/Model';
import { DrugDB, DrugInfo } from '../common/DrugDB';
import { CareDB } from '../common/CareDB';
import { CareCheck, MedKnown } from '../common/CareCheck';
import { TabIx } from '../common/TabIx';
import { Ic } from '../common/Ui';
import { Notice } from '../common/Notice';
import { BoxPhoto, MedPhoto } from '../common/MedPhoto';
import { MedPics } from '../common/MedPics';
import { Glow, Pill, RowItem, Sec, TextLink, WhiteCard } from '../common/Kit';
import { Fit } from '../common/Fit';
import { ActionCard, DashCols, DashPage, DashPanel, Note, PadList, StatRow, sv, StatVal } from '../common/Dash';

@Component
export struct MedView {
  @StorageLink('meds') meds: Medication[] = [];
  @State showAll: boolean = false;      // “我的药品”展开后每一行可以删除
  @StorageLink('fitAreaW') areaW: number = 0;    // 页面可用宽度(vp):够宽时走看板版式(FitFrame 量到尺寸后写进来)
  @StorageLink('elderTab') elderTab: number = 0; // "去养生页"那一行用(下标见 common/TabIx)
  // 药库是从本机数据库异步读出来的:读完让"喝茶要留意"那几行重算一遍
  @StorageLink('drugDbReady') @Watch('onDb') dbReady: boolean = false;
  @State gen: number = 0;

  aboutToAppear(): void {
    Store.init();
  }

  private onDb(): void {
    this.gen = this.gen + 1;
  }

  // ---------------- 你在吃的药,喝茶要留意 ----------------
  private medList(): MedKnown[] {
    return CareCheck.medsOf(this.meds);
  }

  // 这种药和养生页的茶(适合老人喝的那些)的关系:0 没发现 / 1 留意 / 2 先问医生
  private teaLevel(k: MedKnown): number {
    let lv: number = 0;
    for (const t of CareDB.teas()) {
      if (CareDB.forAudience(t, 'elder')) {
        lv = Math.max(lv, CareCheck.worst(CareCheck.cautions(t, [k])));
      }
    }
    return lv;
  }

  // 和这种药是 level 这个关系的茶,各叫什么
  private teaNames(k: MedKnown, level: number): string[] {
    const out: string[] = [];
    for (const t of CareDB.teas()) {
      if (CareDB.forAudience(t, 'elder') && CareCheck.worst(CareCheck.cautions(t, [k])) === level) {
        out.push(t.name);
      }
    }
    return out;
  }

  // 一行摘要:"先问医生 3 款:… · 留意 5 款:…"(每样最多列 3 款)
  private teaBrief(k: MedKnown): string {
    if (k.info === null) {
      return '药库里没有收录,喝茶前请对照药盒上的说明书';
    }
    const ask: string[] = this.teaNames(k, 2);
    const watch: string[] = this.teaNames(k, 1);
    const parts: string[] = [];
    if (ask.length > 0) {
      parts.push(`先问医生 ${ask.length} 款:${ask.slice(0, 3).join('、')}${ask.length > 3 ? ' 等' : ''}`);
    }
    if (watch.length > 0) {
      parts.push(`留意 ${watch.length} 款:${watch.slice(0, 3).join('、')}${watch.length > 3 ? ' 等' : ''}`);
    }
    return parts.length > 0 ? parts.join(' · ') : '和养生页的茶没有发现冲突(按药库目前的记录)';
  }

  // 今天所有的顿,按时间从早到晚:一行一顿(一种药一天三次就是三行)
  private rows(): Dose[] {
    return Store.doseList(this.meds);
  }

  // "我的药品"里的顺序:按第一个服药时间从早到晚
  private sorted(): Medication[] {
    return Store.medsByTime(this.meds);
  }

  private medOf(d: Dose): Medication | null {
    return Store.medOf(d, this.meds);
  }

  private done(d: Dose): boolean {
    const m: Medication | null = this.medOf(d);
    return m !== null && Store.isDoseTakenToday(m, d.idx);
  }

  private keyOf(d: Dose): string {
    return `${d.medId}:${d.idx}`;
  }

  // 最近一次打卡的日期:进了 ForEach 的 key,过了半夜这一行会重新渲染回"没吃"
  private dayOf(d: Dose): string {
    const m: Medication | null = this.medOf(d);
    return m !== null && m.takenDay !== undefined ? m.takenDay : '';
  }

  // 现在该吃的那一行 = 按时间排第一顿还没吃、而且已经到了服药时间(那一行高亮,带实心的"已吃药");没有就是 ''
  private dueKey(): string {
    for (const d of this.rows()) {
      if (!this.done(d)) {
        return Store.timeDueNow(d.time) ? this.keyOf(d) : '';
      }
    }
    return '';
  }

  private isDue(d: Dose): boolean {
    return this.keyOf(d) === this.dueKey();
  }

  private allDone(): boolean {
    return this.meds.length > 0 && Store.pendingDoses(this.meds).length === 0;
  }

  // 传 this.meds(页面订阅的):打卡 / 撤销 / 另一台设备同步过来后这里才会重新渲染
  private headSub(): string {
    return `已服 ${Store.takenCountOf(this.meds)} 次 · 共 ${Store.totalCountOf(this.meds)} 次`;
  }

  private nameOf(d: Dose): string {
    const m: Medication | null = this.medOf(d);
    return m !== null ? m.name : '';
  }

  // 这种药的药盒照片在本机上的路径。没有照片、或者名单是从另一台手机同步过来的(照片文件没跟过来)就是 ''
  private photoOf(d: Dose): string {
    const m: Medication | null = this.medOf(d);
    if (m === null || !BoxPhoto.usable(m.photoUri ?? '')) {
      return '';
    }
    return m.photoUri ?? '';
  }

  // 没有药盒照片时用的默认图排第几张:这一页的药里同剂型的尽量各用一张(2026-12-18 用户说"每个药品的图片怎么都一样";见 MedPics.pickOf)
  private pickOf(name: string): number {
    return MedPics.pickOf(MedPics.unique(this.meds.map((m: Medication): string => m.name)), name);
  }

  // 药名下面的一行:剂量 · 这一顿的时间(一天几次的药靠时间分清是哪一顿)
  private subOf(d: Dose): string {
    const m: Medication | null = this.medOf(d);
    if (m === null) {
      return '';
    }
    const note: string = (m.note !== undefined && m.note.length > 0 && !this.isDue(d)) ? ` · ${m.note}` : '';
    return `${m.dose} · ${d.time}${note}`;
  }

  // 这种药最要紧的忌口一行("忌:西柚、酒";有"严禁"的写"严禁:…")。药库没收录、或者没有忌口记录返回 ''
  private avoidOf(d: Dose): string {
    const m: Medication | null = this.medOf(d);
    const info: DrugInfo | null = m !== null ? DrugDB.find(m.name) : null;
    if (info === null || info.avoidLevel === 0) {
      return '';
    }
    return `${info.avoidLevel >= 3 ? '严禁' : '忌'}:${DrugDB.avoidBrief(info, 3)}`;
  }

  // 看某种药的全部忌口(忌口页)
  private openDiet(name: string): void {
    const p: DietParams = { name: name, food: '' };
    router.pushUrl({ url: 'pages/DietPage', params: p });
  }

  private mark(d: Dose): void {
    Store.markDoseTaken(d.medId, d.idx);
    const who: string = this.nameOf(d);
    // 最后一顿:文字也跟着夸一句(语音播报在 Store.markDoses 里)
    Notice.toast(this.getUIContext(), Store.dueDose() === null ? `${who} ${d.time} 已打卡 · 今天的药都吃完了，真棒` : `${who} ${d.time} 已打卡`);
  }

  private undo(d: Dose): void {
    Store.undoDoseTaken(d.medId, d.idx);
    Notice.toast(this.getUIContext(), '已撤销这一顿的打卡');
  }

  // 提醒 = 语音播报现在该吃的药 + 系统服药通知(状态栏 / 锁屏可见)
  private remind(): void {
    const tip: string = Store.remindMedNow((): void => {
      Notice.toast(this.getUIContext(), '语音服务未连上,已改为文字提醒', 2200);
    });
    Notice.toast(this.getUIContext(), tip, 2200);
  }

  private confirmDelete(m: Medication): void {
    AlertDialog.show({
      title: '删除药品',
      message: `确定删除「${m.name}」?删除后不再提醒。`,
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: {
        value: '删除',
        fontColor: Color.White,
        backgroundColor: C.SOS,
        action: () => {
          Store.removeMedication(m.id);
        }
      }
    });
  }

  // 行首的圆圈:已服 = 绿底对勾(点一下撤销);现在该吃 = 绿色空心外加一圈浅绿;还没到点 = 灰色空心。
  // 圆圈里是这种药的药盒照片(这台手机上有才显示),没有照片的显示药丸图标
  @Builder
  checkCircle(d: Dose, due: boolean) {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width(fx(50))
        .height(fx(50))
        .borderRadius(999)
        .backgroundColor(due ? C.MED_T : Color.Transparent)
      MedPhoto({ path: this.photoOf(d), name: this.nameOf(d), pick: this.pickOf(this.nameOf(d)), d: fx(40), round: true })
      if (this.done(d)) {
        // 吃过了:有照片的蒙一层绿、压一个白勾;没有照片的和原来一样(一整块实心绿 + 白勾)
        Column()
          .width(fx(40))
          .height(fx(40))
          .borderRadius(999)
          .backgroundColor(this.photoOf(d).length > 0 ? 'rgba(16,185,129,0.78)' : C.MED)
        Ic({ name: 'check', sz: fx(22), color: C.WHITE, sw: 3 })
      }
      // 外圈:吃过了 / 现在该吃 = 绿色,还没到点 = 灰色
      Column()
        .width(fx(40))
        .height(fx(40))
        .borderRadius(999)
        .border({ width: 2.5, color: this.done(d) ? C.MED : (due ? C.MED : C.DOT_OFF) })
    }
    .width(fx(50))
    .height(fx(50))
    .flexShrink(0)
    .onClick(() => {
      if (this.done(d)) {
        this.undo(d);
      }
    })
  }

  @Builder
  medText(d: Dose) {
    Column({ space: fx(1) }) {
      Text(this.nameOf(d))
        .fontSize(fx(17))
        .fontWeight(this.isDue(d) ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.done(d) ? C.MUTED : C.TEXT)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Text(this.subOf(d))
        .fontSize(fx(13))
        .fontColor(C.MUTED)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      // 最要紧的忌口:有"严禁"的用红字,其余橙色;没有忌口记录的不占行
      if (this.avoidOf(d).length > 0) {
        Text(this.avoidOf(d))
          .fontSize(fx(13))
          .fontWeight(FontWeight.Bold)
          .fontColor(this.avoidOf(d).indexOf('严禁') === 0 ? C.SOS_TX : C.ORANGE_TX)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .margin({ top: fx(1) })
      }
    }
    .alignItems(HorizontalAlign.Start)
    .layoutWeight(1)
  }

  // 今天的一顿。吃过:对勾 + "撤销";现在该吃:浅绿底,药名下面一整条实心的"已吃药";还没到点:右边一个描边的小"已吃药"。
  // wide = 宽屏的"今日打卡"面板里用(2026-12-18 用户说电脑上"歪歪扭扭"):该吃的那一行不放通栏的大按钮,
  // 和其他行排成一样的"一行一顿",右边的"已吃药"按内容宽
  @Builder
  doseRow(d: Dose, wide: boolean = false) {
    if (this.isDue(d) && wide) {
      Row({ space: fx(12) }) {
        this.checkCircle(d, true)
        this.medText(d)
        Pill({
          label: '已吃药', icon: 'check', kind: 'med', onTap: () => {
            this.mark(d);
          }
        })
      }
      .width('100%')
      .constraintSize({ minHeight: fx(72) })
      .padding({ left: fx(16), right: fx(16), top: fx(12), bottom: fx(12) })
      .backgroundColor(C.MED_T)
    } else if (this.isDue(d)) {
      Column({ space: fx(12) }) {
        Row({ space: fx(12) }) {
          this.checkCircle(d, true)
          this.medText(d)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Row({ space: fx(8) }) {
          Ic({ name: 'check', sz: fx(19), color: C.WHITE, sw: 2.8 })
          Text('已吃药')
            .fontSize(fx(17))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.WHITE)
        }
        .width('100%')
        .height(fx(46))
        .justifyContent(FlexAlign.Center)
        .borderRadius(999)
        .linearGradient(gMed())
        .shadow({ radius: fx(12), color: 'rgba(16,185,129,0.24)', offsetY: fx(4) })
        .onClick(() => {
          this.mark(d);
        })
      }
      .width('100%')
      .padding(fx(16))
      .backgroundColor(C.MED_T)
    } else {
      Row({ space: fx(12) }) {
        this.checkCircle(d, false)
        this.medText(d)
        if (this.done(d)) {
          TextLink({
            text: '撤销', muted: true, onTap: () => {
              this.undo(d);
            }
          })
        } else {
          Pill({
            label: '已吃药', icon: 'check', kind: 'line', small: true, onTap: () => {
              this.mark(d);
            }
          })
        }
      }
      .width('100%')
      .constraintSize({ minHeight: fx(72) })
      .padding({ left: fx(16), right: fx(16), top: fx(16), bottom: fx(16) })
    }
  }

  // “我的药品”展开后的一行(可删除)。左侧留出和上面列表对齐的位置
  @Builder
  ownRow(m: Medication, last: boolean) {
    Row({ space: fx(10) }) {
      MedPhoto({ path: m.photoUri ?? '', name: m.name, pick: this.pickOf(m.name), d: fx(40) })
      Column({ space: fx(2) }) {
        Text(m.name)
          .fontSize(fx(17))
          .fontWeight(FontWeight.Medium)
          .fontColor(C.TEXT)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        // 一天几次的药把每个时间点都列出来:"每天 2 次 · 早 8:00、晚 18:30"
        Text(`每天 ${m.times.length} 次 · ${m.times.join('、')}`)
          .fontSize(fx(13))
          .fontColor(C.MUTED)
          .maxLines(1)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      // 看这种药的全部忌口(名字那一块点一下也是)
      TextLink({
        text: '忌口', onTap: () => {
          this.openDiet(m.name);
        }
      })
      TextLink({
        text: '删除', icon: 'trash', muted: true, onTap: () => {
          this.confirmDelete(m);
        }
      })
    }
    .width('100%')
    .constraintSize({ minHeight: fx(60) })
    .padding({ left: fx(48), top: fx(8), bottom: fx(8) })
    .border({ width: { bottom: last ? 0 : 0.8 }, color: { bottom: C.LINE } })
    .onClick(() => {
      this.openDiet(m.name);
    })
  }

  // "喝茶要留意"里的一种药:名字 + 一句摘要(有要先问医生的茶用红字,只要留意的橙色),点开看这种药的全部忌口
  @Builder
  teaRow(k: MedKnown, last: boolean) {
    Row({ space: fx(10) }) {
      Column({ space: fx(2) }) {
        Text(k.name)
          .fontSize(fx(17))
          .fontWeight(FontWeight.Medium)
          .fontColor(C.TEXT)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.teaBrief(k))
          .fontSize(fx(13))
          .lineHeight(fx(19))
          .fontColor(this.teaLevel(k) >= 2 ? C.SOS_TX : (this.teaLevel(k) === 1 ? C.ORANGE_TX : C.MUTED))
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Ic({ name: 'right', sz: fx(18), color: C.CHEV, sw: 2.2 })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .constraintSize({ minHeight: fx(60) })
    .padding({ left: fx(16), right: fx(16), top: fx(10), bottom: fx(10) })
    .border({ width: { bottom: last ? 0 : 0.8 }, color: { bottom: C.LINE } })
    .onClick(() => {
      this.openDiet(k.name);
    })
  }

  // "你在吃的药,喝茶要留意"里面的内容(手机上是单独一张白卡,宽屏时放在通栏的那张面板里):每种药一行,最后一行去养生页
  @Builder
  teaCareBody() {
    if (this.medList().length === 0) {
      RowItem({
        icon: 'leaf', title: '还没有添加药品', sub: '添加之后,这里会提醒你哪种茶要留意', chevron: false, onTap: () => {
        }
      })
    } else {
      ForEach(this.medList(), (k: MedKnown, idx: number) => {
        this.teaRow(k, idx === this.medList().length - 1)
      }, (k: MedKnown) => `tea-${k.name}-${this.gen}`)
    }
    RowItem({
      icon: 'leaf', title: '去养生页看看当季的茶', sub: '每款茶里都写了和药的关系', last: true, onTap: () => {
        this.elderTab = TabIx.E_CARE;
      }
    })
  }

  // 今天的药:一行一顿(该吃的那行浅绿底、带实心的"已吃药")。手机上是单独一张白卡,宽屏时放在"今日打卡"面板里
  @Builder
  doseList(wide: boolean = false) {
    if (this.allDone()) {
      Row({ space: fx(8) }) {
        Ic({ name: 'checkc', sz: fx(22), color: C.MED, sw: 2.4 })
        Text('今天的药都吃完了，真棒')
          .fontSize(fx(17))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.MED_TX)
      }
      .width('100%')
      .padding({ left: fx(16), right: fx(16), top: fx(14), bottom: fx(4) })
    }
    ForEach(this.rows(), (d: Dose, idx: number) => {
      this.doseRow(d, wide)
      if (idx < this.rows().length - 1 && !this.isDue(d)) {
        // 行与行之间的分隔线(该吃的那行自己是浅绿底,不再画线)
        Row()
          .height(0.8)
          .backgroundColor(C.LINE)
          .margin({ left: fx(16), right: fx(16) })
      }
    }, (d: Dose) => `${this.keyOf(d)}-${this.done(d) ? '1' : '0'}-${this.dayOf(d)}-${this.isDue(d) ? '1' : '0'}`)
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

  // 手机竖屏:页头 + 今日打卡 + 底部的"我的药品 / 吃药提醒"
  @Builder
  phoneBody() {
    Stack() {
      Glow()
      Scroll() {
        Column() {
          Column({ space: fx(14) }) {
            // 页头:标题 + 进度,右边一个安静的“添加药品”
            Row() {
              Column({ space: fx(3) }) {
                Text('用药')
                  .fontSize(fx(26))
                  .fontWeight(FontWeight.Bold)
                  .fontColor(C.TEXT)
                Text(this.headSub())
                  .fontSize(fx(14))
                  .fontColor(C.MUTED)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              Pill({
                label: '添加药品', icon: 'plus', kind: 'ghost', small: true, onTap: () => {
                  router.pushUrl({ url: 'pages/AddMedicine' });
                }
              })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            if (this.meds.length === 0) {
              WhiteCard() {
                Column({ space: fx(6) }) {
                  Text('还没有用药计划')
                    .fontSize(fx(18))
                    .fontWeight(FontWeight.Bold)
                    .fontColor(C.TEXT)
                  Text('点右上角「添加药品」，拍一张药盒就能认出药名和剂量')
                    .fontSize(fx(14))
                    .fontColor(C.MUTED)
                    .textAlign(TextAlign.Center)
                }
                .width('100%')
                .padding({ top: fx(14), bottom: fx(14) })
                .alignItems(HorizontalAlign.Center)
              }
            } else {
              Sec({ text: '今日打卡' })
              // 今天的药:一张卡,一行一顿
              Column() {
                this.doseList()
              }
              .width('100%')
              .borderRadius(fx(24))
              .backgroundColor(C.CARD)
              .shadow(shCard())
              .clip(true)
            }

            // 内容不满一屏时,把下面两张卡压到页面底部当次要入口
            Blank()

            WhiteCard({ list: true }) {
              RowItem({
                icon: 'pill', title: '我的药品', sub: `共 ${this.meds.length} 种`, chevron: false, onTap: () => {
                  this.showAll = !this.showAll;
                }
              }) {
                Ic({ name: this.showAll ? 'down' : 'right', sz: fx(18), color: C.CHEV, sw: 2.2 })
              }
              if (this.showAll) {
                ForEach(this.sorted(), (m: Medication, idx: number) => {
                  this.ownRow(m, idx === this.sorted().length - 1)
                }, (m: Medication) => `all-${m.id}`)
              }
            }
            Sec({ text: '你在吃的药,喝茶要留意' })
            WhiteCard({ list: true }) {
              this.teaCareBody()
            }
            WhiteCard({ list: true }) {
              RowItem({
                icon: 'search', title: '忌口查一查', sub: '输入药名或食物,看谁要忌什么', onTap: () => {
                  this.openDiet('');
                }
              })
              RowItem({
                icon: 'bell', title: '吃药提醒', sub: '语音播报现在该吃的药', last: true, onTap: () => {
                  this.remind();
                }
              })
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
  }

  // ---------------- 宽屏(平板 / 电脑):看板版式 ----------------
  // 页头(添加药品)、一排数据卡、左"今日打卡"右"我的药品 + 两个入口"。打卡、撤销和手机上是同一套
  private wide(): boolean {
    return this.areaW >= Fit.BREAK_MD;
  }

  // 下一顿的时间;今天的都吃完了写"都吃完了"
  private nextTime(): string {
    const d: Dose | null = Store.dueDoseOf(this.meds);
    return d !== null ? d.time : '都吃完了';
  }

  private nextDue(): boolean {
    const d: Dose | null = Store.dueDoseOf(this.meds);
    return d !== null && Store.timeDueNow(d.time);
  }

  private nextNote(): string {
    if (this.meds.length === 0) {
      return '还没有用药计划';
    }
    if (Store.dueDoseOf(this.meds) === null) {
      return '今天的药都吃完了，真棒';
    }
    return this.nextDue() ? '现在该吃' : '还没到点';
  }

  private stats(): StatVal[] {
    const t: number = Store.takenCountOf(this.meds);
    const n: number = Store.totalCountOf(this.meds);
    const finished: boolean = this.meds.length > 0 && t >= n;
    return [
      sv('今日已服', `${t}`, '次', this.meds.length === 0 ? '还没有用药计划' : (finished ? '都吃完了' : `还差 ${n - t} 次`),
        finished ? 'ok' : 'med', 'checkc'),
      sv('今日共几次', `${n}`, '次', `${this.meds.length} 种药`, '', 'pill'),
      sv('我的药品', `${this.meds.length}`, '种', this.meds.length === 0 ? '拍一张药盒就能添加' : '在右边,可以删除', 'brand',
        'file'),
      sv('下一次', this.nextTime(), '', this.nextNote(), this.nextDue() ? 'warn' : 'brand', 'clock')
    ];
  }

  @Builder
  wideHead() {
    Pill({
      label: '添加药品', icon: 'plus', kind: 'ghost', small: true, onTap: () => {
        router.pushUrl({ url: 'pages/AddMedicine' });
      }
    })
  }

  @Builder
  wideBody() {
    DashPage({ title: '用药', sub: this.headSub(), right: (): void => { this.wideHead(); }, content: (): void => { this.wideMain(); } })
  }

  @Builder
  wideMain() {
    StatRow({
      vals: this.stats(), onTap: (idx: number): void => {
        // 数据卡:点"我的药品"去添加药品,其余的不响应(下面面板里就是)
        if (idx === 2) {
          router.pushUrl({ url: 'pages/AddMedicine' });
        }
      }
    })
    // 第一行:今日打卡(左,2/3)| 我的药品(右,1/3)。两边的行数差不多,矮的一栏由 DashCols(equal: true)把底边补齐。
    // (2026-12-18 用户说电脑上"歪歪扭扭":原来右栏摞三块面板、整页超过一屏,左栏下面大半截是空白)
    DashCols({ ratio: 2, equal: true, left: (): void => { this.wideLeft(); }, right: (): void => { this.wideOwn(); } })
    // 第二行(通栏):喝茶要留意。每种药那一行的摘要在窄栏里要折两行,铺宽了正好一行
    DashPanel({
      title: '你在吃的药,喝茶要留意', sub: '每种药一行,点开看这种药要忌的茶', pad: 0,
      content: (): void => { this.wideTeaBody(); }
    })
    // 第三行:三个入口。电脑 / 平板横屏横排成三张等宽的卡;md(折叠屏展开、平板竖屏)宽度不够,还是一张竖排的面板
    if (Fit.isLg(this.areaW)) {
      Row({ space: fx(14) }) {
        ActionCard({
          icon: 'bell', title: '吃药提醒', sub: '语音播报现在该吃的药', onTap: () => {
            this.remind();
          }
        })
          .layoutWeight(1)
        ActionCard({
          icon: 'search', title: '忌口查一查', sub: '输入药名或食物,看谁要忌什么', onTap: () => {
            this.openDiet('');
          }
        })
          .layoutWeight(1)
        ActionCard({
          icon: 'cam', title: '拍药盒,添加药品', sub: '认出药名和剂量,存进我的药品', onTap: () => {
            router.pushUrl({ url: 'pages/AddMedicine' });
          }
        })
          .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
    } else {
      DashPanel({
        title: '快捷入口', pad: 0,
        content: (): void => { this.wideEntries(); }
      })
    }
  }

  // 左栏:今日打卡(一行一顿)。整栏就这一张面板:它比右栏矮时 DashCols(equal: true) 把它的底边补到和右栏对齐
  @Builder
  wideLeft() {
    DashPanel({
      title: '今日打卡', sub: '点"已吃药"打卡,点行首的圆圈撤销', pad: 0,
      content: (): void => { this.wideLeftBody(); }
    })
  }

  @Builder
  wideLeftBody() {
    if (this.meds.length === 0) {
      PadList() {
        Note({ text: '还没有用药计划。点右上角「添加药品」,拍一张药盒就能认出药名和剂量' })
      }
    } else {
      this.doseList(true)
    }
  }

  // 右栏:我的药品(每一行都能删)。整栏就这一张面板,和左栏的"今日打卡"底边对齐
  @Builder
  wideOwn() {
    DashPanel({
      title: '我的药品', sub: `共 ${this.meds.length} 种`, pad: 0,
      content: (): void => { this.wideOwnBody(); }
    })
  }

  @Builder
  wideTeaBody() {
    PadList() {
      this.teaCareBody()
    }
  }

  // 快捷入口的三行(md 的竖排面板用):吃药提醒 / 忌口查一查 / 拍药盒添加药品
  @Builder
  wideEntries() {
    PadList() {
      RowItem({
        icon: 'bell', title: '吃药提醒', sub: '语音播报现在该吃的药', onTap: () => {
          this.remind();
        }
      })
      RowItem({
        icon: 'search', title: '忌口查一查', sub: '输入药名或食物,看谁要忌什么', onTap: () => {
          this.openDiet('');
        }
      })
      RowItem({
        icon: 'cam', title: '拍药盒,添加药品', sub: '认出药名和剂量,存进我的药品', last: true, onTap: () => {
          router.pushUrl({ url: 'pages/AddMedicine' });
        }
      })
    }
  }

  @Builder
  wideOwnBody() {
    PadList() {
      if (this.meds.length === 0) {
        Note({ text: '还没有药品,点下面的「拍药盒」添加' })
      }
      ForEach(this.sorted(), (m: Medication, idx: number) => {
        this.ownRow(m, idx === this.sorted().length - 1)
      }, (m: Medication) => `wide-${m.id}-${this.meds.length}`)
    }
  }
}
