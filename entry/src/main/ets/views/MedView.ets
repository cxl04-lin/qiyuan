// 页2 · 用药(亮色版)= 今日打卡:今天的药按时间从早到晚,一行一顿。
// 吃过的行首是绿色对勾(右边"撤销");现在该吃的那行浅绿底,下面带这一屏唯一的实心"已吃药";还没到点的也能提前打卡(描边小按钮)。
// "我的药品"(展开后可删除,点一种看它的忌口)和"吃药提醒""忌口查一查"放在页面底部当次要入口;添加药品还是跳全屏的 pages/AddMedicine
// 每一行药名下面带一行最要紧的忌口("忌:西柚、酒"),数据来自本机药品库(见 common/DrugRepo / DrugDB)
// 2026-12-18 晚用户说"忌口可以放进用药那边":养生页原来的"你在吃的药,喝茶要留意"挪到了这一页。
// 2026-12-20 又说"'喝茶留意'那个可以不要,直接放在打卡那里,说留意不喝啥茶":那张卡去掉了,改成每顿药的名字下面直接写哪些茶要留意(见 teaNoteOf)
// 2026-12-20 晚又说"药品的图片还是不好 特别是第一和第二个,后面加的确实可以用拍的图片":吃过的行不再整片蒙绿(见 checkCircle)。
// 同一晚晚些又说"不要每个都有拍照按钮 很奇怪 只需要在添加药品那就好了":"我的药品"每行小图上的相机小标和补拍 / 换照片的半模态拿掉了
import { router } from '@kit.ArkUI';
import { C, fx, gMed, shCard, shSm } from '../common/Theme';
import { Store } from '../common/Store';
import { ActivityEvent, Dose, DietParams, Medication } from '../common/Model';
import { DrugDB, DrugInfo } from '../common/DrugDB';
import { CareDB } from '../common/CareDB';
import { CareCheck, MedKnown } from '../common/CareCheck';
import { Ic } from '../common/Ui';
import { Notice } from '../common/Notice';
import { BoxPhoto, MedPhoto } from '../common/MedPhoto';
import { MedPics } from '../common/MedPics';
import { Glow, Pill, RowItem, TextLink, WhiteCard } from '../common/Kit';
import { Fit } from '../common/Fit';
import { ActionCard, DashCols, DashPage, DashPanel, Note, PadList, StatRow, sv, StatVal } from '../common/Dash';

// 一种药要留意的茶(写在打卡行里那一行):等级 + 一句话
class TeaNote {
  level: number = 0;   // 2 = 有要先问医生的茶 / 1 = 只要留意 / 0 = 没发现(或者药库还没读出来)
  text: string = '';   // 打卡行里的那一句;没有要留意的茶是 ''
}

// 一条"服药打卡"记录里有几种药(和 Store.medWeek 同一个口径:新记录带个数,旧记录按顿号数)
function dosesIn(a: ActivityEvent): number {
  if (a.count !== undefined) {
    return a.count;
  }
  const tag: string = '服药打卡 · ';
  const names: string = a.what.substring(tag.length).trim();
  return names.length === 0 ? 1 : names.split('、').length;
}

// 最近 7 天(含今天)每天"该吃的有没有吃完":true = 那天打满卡。只从真实的打卡记录算,没有记录的天是灰的
function weekDots(acts: ActivityEvent[], perDay: number): boolean[] {
  const out: boolean[] = [];
  const day: number = 24 * 60 * 60 * 1000;
  const now: Date = new Date();
  const today: number = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
  for (let i: number = 6; i >= 0; i--) {
    const from: number = today - i * day;
    const to: number = from + day;
    let n: number = 0;
    for (const a of acts) {
      if (a.ts === undefined || a.ts < from || a.ts >= to) {
        continue;
      }
      if (a.what.indexOf('撤销打卡') === 0) {
        n = n - 1;
      } else if (a.what.indexOf('服药打卡 · ') === 0) {
        n = n + dosesIn(a);
      }
    }
    out.push(perDay > 0 && n >= perDay);
  }
  return out;
}

@Component
export struct MedView {
  @StorageLink('meds') meds: Medication[] = [];
  @State showAll: boolean = false;      // “我的药品”展开后每一行可以删除
  @StorageLink('fitAreaW') areaW: number = 0;    // 页面可用宽度(vp):够宽时走看板版式(FitFrame 量到尺寸后写进来)
  // 药库是从本机数据库异步读出来的:读完让"喝茶留意"那几行重算一遍
  @StorageLink('drugDbReady') @Watch('onDb') dbReady: boolean = false;
  // 最近的动态(打卡记录也在里面):"本周按时吃药"那条周条按真实记录算,打完卡会跟着重画
  @StorageLink('activities') activities: ActivityEvent[] = [];
  @State gen: number = 0;
  // 每种药要留意的茶算过一次就存着(列表每画一行都会来问;药库读完 gen 变了,老的就不再命中)
  private teaCache: Map<string, TeaNote> = new Map<string, TeaNote>();

  aboutToAppear(): void {
    Store.init();
  }

  private onDb(): void {
    this.gen = this.gen + 1;
  }

  // ---------------- 喝茶留意(写在每一行打卡里) ----------------

  // 和这种药是 level 这个关系的茶,各叫什么(2 = 先问医生 / 1 = 留意)
  private teaNames(k: MedKnown, level: number): string[] {
    const out: string[] = [];
    for (const t of CareDB.teas()) {
      if (CareDB.forAudience(t, 'elder') && CareCheck.worst(CareCheck.cautions(t, [k])) === level) {
        out.push(t.name);
      }
    }
    return out;
  }

  // 打卡行里"留意不喝啥茶"的那一句:有要先问医生的茶写"先问医生再喝:…"(最多列 3 款,多了写"等 N 款"),
  // 只要留意的写"喝茶留意:…";和养生页的茶没发现冲突的不占行。药库还没读出来时先返回空的,读完重算
  private teaNoteOf(name: string): TeaNote {
    const key: string = `${name}|${this.gen}`;
    const hit: TeaNote | undefined = this.teaCache.get(key);
    if (hit !== undefined) {
      return hit;
    }
    const n: TeaNote = new TeaNote();
    if (this.dbReady) {
      const k: MedKnown = { name: name, info: DrugDB.find(name) };
      const ask: string[] = this.teaNames(k, 2);
      const watch: string[] = this.teaNames(k, 1);
      if (k.info === null) {
        n.level = 1;
        n.text = '药库里没有收录,喝茶前请对照药盒上的说明书';
      } else if (ask.length > 0) {
        n.level = 2;
        n.text = `先问医生再喝:${ask.slice(0, 3).join('、')}${ask.length > 3 ? ` 等 ${ask.length} 款` : ''}`;
      } else if (watch.length > 0) {
        n.level = 1;
        n.text = `喝茶留意:${watch.slice(0, 3).join('、')}${watch.length > 3 ? ` 等 ${watch.length} 款` : ''}`;
      }
    }
    this.teaCache.set(key, n);
    return n;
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
  // 标题下面那行:今天的日期(次数放到卡头的大数字里了,这里不再重复)
  private headSub(): string {
    const d: Date = new Date();
    const w: string[] = ['周日', '周一', '周二', '周三', '周四', '周五', '周六'];
    return `${d.getMonth() + 1} 月 ${d.getDate()} 日 · ${w[d.getDay()]}`;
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
    const note: string = (m.note !== undefined && m.note.length > 0) ? ` · ${m.note}` : '';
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

  // 行首的圆圈:已服 = 药盒照片 + 右下角一个小绿勾(点一下撤销);现在该吃 = 绿色空心外加一圈浅绿;还没到点 = 灰色空心。
  // 圆圈里是这种药的药盒照片:这台手机上拍过的用自己的照片,没拍过的显示实拍的药盒(MedPhoto 里判断)
  @Builder
  checkCircle(d: Dose, due: boolean) {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width(fx(50))
        .height(fx(50))
        .borderRadius(999)
        .backgroundColor(due ? C.MED_T : Color.Transparent)
      MedPhoto({ path: this.photoOf(d), name: this.nameOf(d), pick: this.pickOf(this.nameOf(d)), d: fx(40), round: true })
      // 外圈:吃过了 / 现在该吃 = 绿色,还没到点 = 灰色
      Column()
        .width(fx(40))
        .height(fx(40))
        .borderRadius(999)
        .border({ width: 2.5, color: this.done(d) ? C.MED : (due ? C.MED : C.DOT_OFF) })
      if (this.done(d)) {
        // 吃过了:照片照常显示,右下角压一个带白边的小绿勾(点圆圈还是撤销)。画在最后,压在外圈上面
        // 2026-12-20 晚以前是整片蒙一层 78% 的绿再压一个大白勾:药盒看不清、只剩一团绿,用户说"前两个真的不好看";
        // 后面加的药(还没吃、没蒙绿)是清楚的,对比之下更难看
        Row() {
          Ic({ name: 'check', sz: fx(11), color: C.WHITE, sw: 3.4 })
        }
        .width(fx(18))
        .height(fx(18))
        .justifyContent(FlexAlign.Center)
        .borderRadius(999)
        .backgroundColor(C.MED)
        .border({ width: fx(2), color: C.WHITE })
        // Stack 里居中,往右下挪到药盒照片的角上(照片 40,在外框 50 的正中)
        .offset({ x: fx(16), y: fx(16) })
      }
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

  // 一行药名下面那一行:剂量 + 备注(时间放到左边的时刻栏里了,不再重复)。
  // 该吃的那顿整块是薄荷底,这一栏的字全翻白
  private doseLine(d: Dose): string {
    const m: Medication | null = this.medOf(d);
    if (m === null) {
      return '';
    }
    const note: string = (m.note !== undefined && m.note.length > 0) ? ` · ${m.note}` : '';
    return `${m.dose}${note}`;
  }

  // 时刻栏底下那个小字:早 / 中 / 晚 / 睡前(按时钟点算,和老人说话的说法一致)
  private slotName(t: string): string {
    const n: number = Number(t.substring(0, 2));
    if (!(n >= 0)) {
      return '服药';
    }
    if (n < 11) {
      return '早饭';
    }
    if (n < 14) {
      return '午饭';
    }
    if (n < 19) {
      return '晚饭';
    }
    return '睡前';
  }

  // 药名这一栏:左边一道 1px 竖线(时间轴的"轴"),右边是药名 / 剂量 / 忌口 / 喝茶留意
  @Builder
  medText(d: Dose) {
    Column({ space: fx(2) }) {
      Text(this.nameOf(d))
        .fontSize(fx(17))
        .fontWeight(this.isDue(d) ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.isDue(d) ? C.WHITE : (this.done(d) ? C.MUTED : C.TEXT))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Text(this.doseLine(d))
        .fontSize(fx(13))
        .fontColor(this.isDue(d) ? 'rgba(255,255,255,0.88)' : C.MUTED)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      // 最要紧的忌口:有"严禁"的用红字,其余橙色;没有忌口记录的不占行
      if (this.avoidOf(d).length > 0) {
        Text(this.avoidOf(d))
          .fontSize(fx(13))
          .fontWeight(FontWeight.Bold)
          .fontColor(this.isDue(d) ? 'rgba(255,255,255,0.92)' : (this.avoidOf(d).indexOf('严禁') === 0 ? C.SOS_TX : C.ORANGE_TX))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .margin({ top: fx(1) })
      }
      // 留意不喝啥茶(2026-12-20 用户要求直接写在打卡里):有要先问医生的茶用红字,只要留意的橙色;点一下看这种药的全部忌口。
      // 最多两行:茶名常常有两三款,一行写不完会被省略号吃掉(真机上 19:52 看到"…金银…"),老人就不知道还有哪款不能喝
      if (this.teaNoteOf(this.nameOf(d)).text.length > 0) {
        Text(this.teaNoteOf(this.nameOf(d)).text)
          .fontSize(fx(13))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.isDue(d) ? 'rgba(255,255,255,0.86)' : (this.teaNoteOf(this.nameOf(d)).level >= 2 ? C.SOS_TX : C.ORANGE_TX))
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .margin({ top: fx(1) })
          .onClick(() => {
            this.openDiet(this.nameOf(d));
          })
      }
    }
    .alignItems(HorizontalAlign.Start)
    .layoutWeight(1)
    .padding({ left: fx(12), right: fx(8), top: fx(13), bottom: fx(13) })
    .border({
      width: { left: 1 },
      color: { left: this.isDue(d) ? 'rgba(255,255,255,0.50)' : C.LINE }
    })
  }

  // 这一行的底:该吃的那顿是薄荷渐变(白字),其余行是透明(露卡片的磨砂白)
  private rowBg(d: Dose): LinearGradientOptions {
    if (this.isDue(d)) {
      return gMed();
    }
    return { angle: 180, colors: [['rgba(255,255,255,0)', 0], ['rgba(255,255,255,0)', 1]] };
  }

  // 右边那个动作:吃过 = 圆圈勾 + "已吃";该吃 = 白色"打卡"胶囊;还没到点 = 描边"提前吃"
  @Builder
  rowAction(d: Dose) {
    if (this.done(d)) {
      Row({ space: fx(4) }) {
        Ic({ name: 'checkc', sz: fx(17), color: C.PRIMARY, sw: 2.4 })
        Text('已吃')
          .fontSize(fx(13))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.PRIMARY_DK)
          .maxLines(1)
      }
      .alignItems(VerticalAlign.Center)
      .flexShrink(0)
      .margin({ right: fx(14) })
      .onClick(() => {
        // 点"已吃"就是撤销这一顿(点错了的老人能自己改回来;撤销后有提示)
        this.undo(d);
      })
    } else if (this.isDue(d)) {
      Row({ space: fx(4) }) {
        Ic({ name: 'check', sz: fx(13), color: C.PRIMARY, sw: 3.0 })
        Text('打卡')
          .fontSize(fx(13))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.PRIMARY)
          .maxLines(1)
      }
      .height(fx(34))
      .padding({ left: fx(12), right: fx(12) })
      .justifyContent(FlexAlign.Center)
      .borderRadius(999)
      .backgroundColor(C.WHITE)
      .flexShrink(0)
      .margin({ right: fx(14) })
      .onClick(() => {
        this.mark(d);
      })
    } else {
      Text('提前吃')
        .fontSize(fx(12))
        .fontWeight(FontWeight.Bold)
        .fontColor(C.PRIMARY_DK)
        .maxLines(1)
        .padding({ left: fx(10), right: fx(10), top: fx(6), bottom: fx(6) })
        .border({ width: 1, color: C.TINT_LINE })
        .borderRadius(999)
        .flexShrink(0)
        .margin({ right: fx(14) })
        .onClick(() => {
          this.mark(d);
        })
    }
  }

  // 今天的一顿 = 时间轴的一行:左边时刻 + 早/晚小字,中间一道 1px 竖线接着药名,右边是动作。
  // 该吃的那顿整行是薄荷渐变、白字,右边一颗白色的"打卡"(一屏里最亮的一块)
  @Builder
  doseRow(d: Dose) {
    Row() {
      Column({ space: fx(2) }) {
        Text(d.time)
          .fontSize(fx(16))
          .fontWeight(FontWeight.Bold)
          .fontColor(this.isDue(d) ? C.WHITE : (this.done(d) ? C.MUTED : C.TEXT))
          .maxLines(1)
        Text(this.slotName(d.time))
          .fontSize(fx(11))
          .fontColor(this.isDue(d) ? 'rgba(255,255,255,0.82)' : C.MUTED)
          .maxLines(1)
      }
      .width(fx(58))
      .alignItems(HorizontalAlign.Start)
      .padding({ left: fx(14), top: fx(13), bottom: fx(13) })
      .flexShrink(0)

      this.medText(d)
      this.rowAction(d)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .linearGradient(this.rowBg(d))
    .borderRadius(this.isDue(d) ? fx(18) : 0)
    .clip(true)
  }

  // “我的药品”展开后的一行(可删除)。左侧留出和上面列表对齐的位置。药的小图就是看图,没有相机小标:
  // 2026-12-20 晚用户说"不要每个都有拍照按钮 很奇怪 只需要在添加药品那就好了"—— 那天早些时候加的"点小图补拍 / 换照片"整块拿掉了,
  // 药盒照片只在添加药品的时候拍 / 选(pages/AddMedicine)。Store.setMedPhoto 留着没删(以后要给老药补照片可以从别处进)
  // 2026-12-20 晚改成两行:药名单独占第一行(整行那么宽,"硝苯地平缓释片"这种长名字也放得下),第二行是"每天几次 · 时间",
  // 右边才是"忌口 / 删除"—— 以前三样挤在一行,药名只剩四个字加省略号
  @Builder
  ownRow(m: Medication, last: boolean) {
    Row({ space: fx(10) }) {
      MedPhoto({ path: m.photoUri ?? '', name: m.name, pick: this.pickOf(m.name), d: fx(40) })
        .flexShrink(0)
      Column({ space: fx(4) }) {
        Text(m.name)
          .fontSize(fx(17))
          .fontWeight(FontWeight.Medium)
          .fontColor(C.TEXT)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Row({ space: fx(10) }) {
          // 一天几次的药把每个时间点都列出来:"2 次/天 · 早 8:00、晚 18:30"(写短一点,这一行右边还要放"忌口 / 删除")
          Text(`${m.times.length} 次/天 · ${m.times.join('、')}`)
            .fontSize(fx(13))
            .fontColor(C.MUTED)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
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
        .alignItems(VerticalAlign.Center)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
    .constraintSize({ minHeight: fx(60) })
    .padding({ left: fx(48), top: fx(8), bottom: fx(8) })
    .border({ width: { bottom: last ? 0 : 0.8 }, color: { bottom: C.LINE } })
    .onClick(() => {
      this.openDiet(m.name);
    })
  }

  // 今天的药 = 一条时间轴(时间在行内、竖线串起来、右边是"已吃 / 打卡 / 提前吃")。
  // 手机上是卡里的一段,宽屏时放在"今日打卡"面板里
  @Builder
  doseList() {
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
      this.doseRow(d)
    // gen 在编号里:药库读出来以后(忌口、喝茶留意才算得准)每一行重画一次;照片路径也在里面:补拍以后圆圈里的图跟着换
    }, (d: Dose) => `${this.keyOf(d)}-${this.done(d) ? '1' : '0'}-${this.dayOf(d)}-${this.isDue(d) ? '1' : '0'}-${this.gen}-${this.photoOf(d)}`)
  }

  // 卡头:2/4 次 + 分段进度条 + "今天还有 2 次"(E5 设计稿顶上那一块)
  private segs(): number[] {
    const out: number[] = [];
    const n: number = Store.totalCountOf(this.meds);
    for (let i: number = 0; i < n; i++) {
      out.push(i);
    }
    return out;
  }

  private leftCount(): number {
    return Math.max(0, Store.totalCountOf(this.meds) - Store.takenCountOf(this.meds));
  }

  @Builder
  progHead() {
    Column({ space: fx(10) }) {
      Row() {
        Row({ space: fx(3) }) {
          Text(`${Store.takenCountOf(this.meds)}`)
            .fontSize(fx(31))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.TEXT)
          Text(`/${Store.totalCountOf(this.meds)} 次`)
            .fontSize(fx(14))
            .fontWeight(FontWeight.Medium)
            .fontColor(C.MUTED)
            .margin({ bottom: fx(6) })
        }
        .alignItems(VerticalAlign.Bottom)

        Blank()

        Column({ space: fx(2) }) {
          Text(this.allDone() ? '今天的药都吃完了' : `今天还有 ${this.leftCount()} 次`)
            .fontSize(fx(13))
            .fontWeight(FontWeight.Bold)
            .fontColor(this.allDone() ? C.MED_TX : C.PRIMARY_DK)
            .maxLines(1)
          Text(`共 ${this.meds.length} 种药`)
            .fontSize(fx(11))
            .fontColor(C.MUTED)
            .maxLines(1)
        }
        .alignItems(HorizontalAlign.End)
      }
      .width('100%')
      .alignItems(VerticalAlign.Bottom)

      Row({ space: fx(5) }) {
        ForEach(this.segs(), (i: number) => {
          Column()
            .layoutWeight(1)
            .height(fx(7))
            .borderRadius(fx(4))
            .backgroundColor(i < Store.takenCountOf(this.meds) ? C.PRIMARY : C.TINT_LINE)
        }, (i: number) => `seg-${i}-${Store.takenCountOf(this.meds)}-${Store.totalCountOf(this.meds)}`)
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: fx(16), right: fx(16), top: fx(14), bottom: fx(10) })
  }

  // 本周按时吃药:最近 7 天一天一格,按真实的打卡记录算(那天打满了才是薄荷色)
  @Builder
  weekStrip() {
    Column({ space: fx(9) }) {
      Row() {
        Text('本周按时吃药')
          .fontSize(fx(15))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.TEXT)
        Blank()
        Text(`${this.weekOn()} / 7 天`)
          .fontSize(fx(13))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.PRIMARY_DK)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row({ space: fx(5) }) {
        ForEach(this.dots(), (on: boolean, i: number) => {
          Column()
            .layoutWeight(1)
            .height(fx(8))
            .borderRadius(fx(4))
            .backgroundColor(on ? C.PRIMARY : C.TINT_LINE)
        }, (on: boolean, i: number) => `dot-${i}-${on ? '1' : '0'}`)
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: fx(16), right: fx(16), top: fx(13), bottom: fx(13) })
    .borderRadius(fx(24))
    .backgroundColor(C.CARD)
    .border({ width: 1, color: C.GLASS_LINE })
    .shadow(shSm())
  }

  private dots(): boolean[] {
    return weekDots(this.activities, Store.totalCountOf(this.meds));
  }

  private weekOn(): number {
    let n: number = 0;
    for (const on of this.dots()) {
      if (on) {
        n = n + 1;
      }
    }
    return n;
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
              // 今日用药:一张磨砂卡,上面是"2 / 4 次 + 进度条",下面是时间轴
              Column() {
                this.progHead()
                this.doseList()
              }
              .width('100%')
              .borderRadius(fx(26))
              .linearGradient({ angle: 180, colors: [[C.CARD, 0], [C.CARD, 1]] })
              .border({ width: 1, color: C.GLASS_LINE })
              .shadow(shCard())
              .clip(true)

              // 本周按时吃药(按真实打卡记录算的一周七格)
              this.weekStrip()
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
                // 照片路径也放进编号:补拍 / 换照片以后这一行重画(不然小图还停在老照片上)
                }, (m: Medication) => `all-${m.id}-${m.photoUri ?? ''}`)
              }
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
    // 一行:今日打卡(左,2/3)| 我的药品(右,1/3)。两边的行数差不多,矮的一栏由 DashCols(equal: true)把底边补齐。
    // (2026-12-18 用户说电脑上"歪歪扭扭":原来右栏摞三块面板、整页超过一屏,左栏下面大半截是空白)
    // (2026-12-20 原来下面那张通栏的"你在吃的药,喝茶要留意"去掉了:留意不喝啥茶直接写在打卡每一行里)
    DashCols({ ratio: 2, equal: true, left: (): void => { this.wideLeft(); }, right: (): void => { this.wideOwn(); } })
    // 第二行:三个入口。电脑 / 平板横屏横排成三张等宽的卡;md(折叠屏展开、平板竖屏)宽度不够,还是一张竖排的面板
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
      this.doseList()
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
      }, (m: Medication) => `wide-${m.id}-${this.meds.length}-${m.photoUri ?? ''}`)
    }
  }
}
