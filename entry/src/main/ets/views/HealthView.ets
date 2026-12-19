// 页3 · 健康(亮色版):最上面一个主按钮"测血压"(这一屏唯一的实心按钮),下面是最近血压 + 最近 30 次的趋势,
// 再下面两行:全部记录(展开看每一条)、心率(展开看 7 天心率曲线)。
// 体温这一项已经去掉了(2026-12-16 用户要求):不再录入,记录里也不再显示。
// 测血压是独立的全屏页面 pages/MeasureVitals(把血压计上的数字填进来,不再用照片识别);也可以在助手页说一句话记血压。
// 派生文案(最近血压 / 均值 / 达标)在 logs / records 变化时统一重算并落到 @State:
// Store.xxx() 是直接读 AppStorage 的,框架感知不到变化,在 build 里现调不会重新渲染
import { router } from '@kit.ArkUI';
import { C, fx, gBrand, shBtn, sr } from '../common/Theme';
import { Store } from '../common/Store';
import { DayLog, HealthRecord } from '../common/Model';
import { Ic } from '../common/Ui';
import { Glow, Pill, RowItem, Spark, St, WhiteCard } from '../common/Kit';
import { Fit } from '../common/Fit';
import { DashCols, DashPage, DashPanel, Note, PadList, StatRow, sv, StatVal } from '../common/Dash';

@Component
export struct HealthView {
  @StorageLink('logs') @Watch('refreshDerived') logs: DayLog[] = [];
  @StorageLink('records') @Watch('refreshDerived') records: HealthRecord[] = [];
  @StorageLink('thStd') @Watch('refreshDerived') thStd: boolean = true;   // 血压判定标准:真 = ≥140/90,假 = ≥135/85
  @StorageLink('fitAreaW') areaW: number = 0;    // 页面可用宽度(vp):够宽时走看板版式(FitFrame 量到尺寸后写进来)
  @State bars: DayLog[] = [];                 // 最近 30 次血压(柱状图)
  @State hr7: number[] = [];                  // 最近 7 天心率(曲线)
  @State sysText: string = '--';
  @State diaText: string = '--';
  @State lastAbn: boolean = false;
  @State subLine: string = '';
  @State avgText: string = '--/--';
  @State okText: string = '0/0';
  @State maxText: string = '--';
  @State hrText: string = '--';
  @State avg7Text: string = '--/--';          // 最近 7 次的平均血压(宽屏的数据卡用)
  @State okCount: number = 0;                 // 最近 30 次里正常的次数(宽屏的数据卡用)
  @State hi7: number = 0;                     // 最近 7 次里偏高的次数(宽屏的"健康解读"用)
  @State showRec: boolean = false;            // “全部记录”展开
  @State showVitals: boolean = false;         // “心率”展开

  aboutToAppear(): void {
    Store.init();
    this.refreshDerived();
  }

  // logs / records / 判定标准任一变化时重算卡片文案
  refreshDerived(): void {
    const bars: DayLog[] = Store.recentLogs(30);
    const last7: DayLog[] = Store.recentLogs(7);
    this.bars = bars;
    const hr: number[] = [];
    for (const d of last7) {
      hr.push(d.hr);
    }
    this.hr7 = hr;
    const bp: string[] = Store.lastBp().split('/');
    this.sysText = bp.length === 2 ? bp[0] : '--';
    this.diaText = bp.length === 2 ? bp[1] : '--';
    this.lastAbn = Store.lastAbnormal();
    let hi: number = 0;
    let ok: number = 0;
    let max: number = 0;
    for (const d of bars) {
      if (Store.abnormal(d.sys, d.dia)) {
        hi++;
      } else {
        ok++;
      }
      if (d.sys > max) {
        max = d.sys;
      }
    }
    let hi7: number = 0;
    for (const d of last7) {
      if (Store.abnormal(d.sys, d.dia)) {
        hi7++;
      }
    }
    this.subLine = last7.length === 0 ? '测血压、看血压记录'
      : (hi7 === 0 ? '最近 7 次血压都正常' : `最近 7 次血压有 ${hi7} 次偏高`);
    this.avgText = `${Store.avgOf(bars)}/${Store.avgDiaOf(bars)}`;
    this.okText = `${ok}/${bars.length}`;
    this.maxText = bars.length > 0 ? `${max}` : '--';
    this.avg7Text = last7.length > 0 ? `${Store.avgOf(last7)}/${Store.avgDiaOf(last7)}` : '--/--';
    this.okCount = ok;
    this.hi7 = hi7;
    // 心率:新记录上带着就用它,没有的话看健康日志里最新的那条(没填心率的不算)
    let hrNow: number = 0;
    for (const r of this.records) {
      if (r.hr > 0) {
        hrNow = r.hr;
        break;
      }
    }
    this.hrText = hrNow > 0 ? `${hrNow}` : '--';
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

  private lastLabel(): string {
    // 记录是新的排在前面(同 Store.lastBpOf),所以最新的一条是第 0 个
    return this.records.length > 0 ? this.records[0].label : '还没有记录';
  }

  private vitalsSub(): string {
    if (this.hrText === '--') {
      return '还没有脉率的记录';
    }
    return `最近 ${this.hrText} 次/分`;
  }

  // 30 次收缩压的柱状图:偏高的柱子是琥珀色,最右一根(最近一次)是血压蓝,虚线是偏高线。
  // 记录还很少的时候柱子用固定宽度,免得一两根柱子被拉成整行宽
  @Builder
  bpBars() {
    Stack({ alignContent: Alignment.Bottom }) {
      Row({ space: fx(3) }) {
        ForEach(this.bars, (d: DayLog, idx: number) => {
          if (this.bars.length >= 10) {
            Column()
              .layoutWeight(1)
              .height(this.barH(d.sys))
              .borderRadius({ topLeft: fx(3), topRight: fx(3) })
              .backgroundColor(idx === this.bars.length - 1 ? C.BP : (Store.abnormal(d.sys, d.dia) ? C.WARN_BAR : C.BAR_BG))
          } else {
            Column()
              .width(fx(22))
              .height(this.barH(d.sys))
              .borderRadius({ topLeft: fx(3), topRight: fx(3) })
              .backgroundColor(idx === this.bars.length - 1 ? C.BP : (Store.abnormal(d.sys, d.dia) ? C.WARN_BAR : C.BAR_BG))
          }
        }, (d: DayLog) => `bar-${d.day}-${this.thStd ? '1' : '0'}`)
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

  // 卡片头:标题 + 说明,右边一个状态(一个点加一个词)
  @Builder
  cardHead(title: string, sub: string, ok: boolean, empty: boolean) {
    Row() {
      Column({ space: fx(1) }) {
        Text(title)
          .fontSize(fx(19))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.TEXT)
        Text(sub)
          .fontSize(fx(13))
          .fontColor(C.MUTED)
          .maxLines(1)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      if (!empty) {
        St({ text: ok ? '正常' : '偏高', kind: ok ? 'ok' : 'warn' })
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .margin({ bottom: fx(6) })
  }

  // 三项统计:平均 / 达标 / 最高
  @Builder
  statRow() {
    Row() {
      Text(`平均 ${this.avgText}`)
        .fontSize(fx(13))
        .fontColor(C.MUTED)
        .layoutWeight(1)
      Text(`达标 ${this.okText}`)
        .fontSize(fx(13))
        .fontColor(C.MUTED)
        .layoutWeight(1)
        .textAlign(TextAlign.Center)
      Text(`最高 ${this.maxText}`)
        .fontSize(fx(13))
        .fontColor(C.MUTED)
        .layoutWeight(1)
        .textAlign(TextAlign.End)
    }
    .width('100%')
    .margin({ top: fx(8) })
  }

  // 全部记录里的一条:时间 / 血压 / 心率(没填的不显示)
  @Builder
  recRow(r: HealthRecord, last: boolean) {
    Row({ space: fx(10) }) {
      Text(r.label)
        .fontSize(fx(15))
        .fontWeight(FontWeight.Bold)
        .fontColor(C.TEXT)
        .layoutWeight(1)
        .maxLines(1)
      Text(`${r.sys}/${r.dia}`)
        .fontSize(fx(17))
        .fontWeight(FontWeight.Bold)
        .fontColor(r.abnormal ? C.ORANGE_TX : C.BP_TX)
      Text(r.hr > 0 ? `${r.hr}` : '--')
        .fontSize(fx(15))
        .fontWeight(FontWeight.Bold)
        .fontColor(C.TEXT)
        .width(fx(56))
        .textAlign(TextAlign.End)
    }
    .width('100%')
    .constraintSize({ minHeight: fx(50) })
    .border({ width: { bottom: last ? 0 : 0.8 }, color: { bottom: C.LINE } })
  }

  // 最近血压的大数字 + 30 次柱状图 + 平均 / 达标 / 最高(手机上在白卡里,宽屏时在"最近血压"面板里;标题各行自己写)
  @Builder
  bpChart() {
    Column({ space: fx(8) }) {
      Row({ space: fx(6) }) {
        Text(this.sysText)
          .fontSize(fx(52))
          .fontWeight(FontWeight.Bold)
          .fontColor(this.lastAbn ? C.ORANGE_TX : C.BP_TX)
        Text('/')
          .fontSize(fx(52))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.CHEV)
        Text(this.diaText)
          .fontSize(fx(52))
          .fontWeight(FontWeight.Bold)
          .fontColor(this.lastAbn ? C.ORANGE_TX : C.BP_TX)
        Text('mmHg')
          .fontSize(fx(15))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.MUTED)
          .margin({ bottom: fx(9) })
      }
      .alignItems(VerticalAlign.Bottom)
      if (this.bars.length === 0) {
        Text('还没有血压记录，量完填一次就有了')
          .fontSize(fx(14))
          .fontColor(C.MUTED)
          .width('100%')
          .textAlign(TextAlign.Center)
          .padding({ top: fx(28), bottom: fx(28) })
      } else {
        this.bpBars()
        this.statRow()
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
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

  // 手机竖屏:测血压主按钮 + 最近血压 + 全部记录 / 脉率
  @Builder
  phoneBody() {
    Stack() {
      Glow()
      Scroll() {
        Column({ space: fx(14) }) {
          Column({ space: fx(3) }) {
            Text('健康')
              .fontSize(fx(26))
              .fontWeight(FontWeight.Bold)
              .fontColor(C.TEXT)
            Text(this.subLine)
              .fontSize(fx(14))
              .fontColor(C.MUTED)
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')

          // 测血压:这一屏唯一的主按钮
          Row({ space: fx(8) }) {
            Ic({ name: 'bp', sz: fx(20), color: C.WHITE, sw: 2.6 })
            Text('测血压')
              .fontSize(fx(17))
              .fontWeight(FontWeight.Bold)
              .fontColor(C.WHITE)
          }
          .width('100%')
          .height(fx(46))
          .justifyContent(FlexAlign.Center)
          .borderRadius(999)
          .linearGradient(gBrand())
          .shadow(shBtn())
          .onClick(() => {
            // 进全屏的测血压页:把血压计上的数字填进来,保存后回到这里自动刷新
            router.pushUrl({ url: 'pages/MeasureVitals' });
          })

          // 血压:最近一次 + 30 次趋势
          WhiteCard() {
            this.cardHead('最近血压', this.lastLabel(), !this.lastAbn, this.records.length === 0)
            this.bpChart()
          }

          WhiteCard({ list: true }) {
            RowItem({
              icon: 'history', title: '全部记录', sub: `共 ${this.records.length} 条血压记录`, chevron: false, onTap: () => {
                this.showRec = !this.showRec;
              }
            }) {
              Ic({ name: this.showRec ? 'down' : 'right', sz: fx(18), color: C.CHEV, sw: 2.2 })
            }
            if (this.showRec) {
              if (this.records.length === 0) {
                Text('还没有记录')
                  .fontSize(fx(14))
                  .fontColor(C.MUTED)
                  .width('100%')
                  .padding({ top: fx(6), bottom: fx(10) })
              }
              ForEach(this.records, (r: HealthRecord, idx: number) => {
                this.recRow(r, idx === this.records.length - 1)
              }, (r: HealthRecord) => `rec-${r.id}`)
            }
            RowItem({
              icon: 'activity', title: '脉率', sub: this.vitalsSub(), chevron: false, last: !this.showVitals, onTap: () => {
                this.showVitals = !this.showVitals;
              }
            }) {
              Ic({ name: this.showVitals ? 'down' : 'right', sz: fx(18), color: C.CHEV, sw: 2.2 })
            }
            if (this.showVitals) {
              // 心率:最近 7 天的曲线
              Column({ space: fx(6) }) {
                Text('最近 7 天脉率（次/分）')
                  .fontSize(fx(13))
                  .fontWeight(FontWeight.Bold)
                  .fontColor(C.MUTED)
                if (this.hr7.length === 0) {
                  Text('还没有脉率记录')
                    .fontSize(fx(14))
                    .fontColor(C.MUTED)
                    .width('100%')
                    .padding({ top: fx(6), bottom: fx(10) })
                } else {
                  Spark({
                    vals: this.hr7, hgt: 84, color: C.HEART, fill: 'rgba(255,93,126,0.14)', lo: 50, hi: 100, stroke: 2.6, dot: true
                  })
                }
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
              .padding({ left: fx(4), right: fx(4), top: fx(4), bottom: fx(14) })
            }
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
  // 页头(测血压)、一排数据卡、左"最近血压 + 全部记录"右"脉率 + 健康解读"。数字都是 refreshDerived 算好的 @State
  private wide(): boolean {
    return this.areaW >= Fit.BREAK_MD;
  }

  private okRate(): string {
    return this.bars.length > 0 ? `${Math.round(this.okCount * 100 / this.bars.length)}` : '--';
  }

  private stats(): StatVal[] {
    return [
      sv('最近血压', `${this.sysText}/${this.diaText}`, 'mmHg', this.lastLabel(), this.lastAbn ? 'warn' : 'bp', 'bp'),
      sv('近 7 次平均', this.avg7Text, 'mmHg', '收缩压 / 舒张压', 'brand', 'chart'),
      sv('脉率', this.hrText, '次/分', this.hrText === '--' ? '还没有脉率的记录' : '最近一次量到的', 'heart', 'activity'),
      sv('达标', this.okRate(), '%', this.bars.length === 0 ? '还没有血压记录' : `${this.bars.length} 次里 ${this.okCount} 次正常`,
        this.bars.length === 0 ? '' : (this.okCount === this.bars.length ? 'ok' : 'warn'), 'checkc')
    ];
  }

  @Builder
  wideHead() {
    // 测血压:这一屏唯一的实心按钮,放在页头右边
    Pill({
      label: '测血压', icon: 'bp', kind: 'brand', small: true, onTap: () => {
        router.pushUrl({ url: 'pages/MeasureVitals' });
      }
    })
  }

  @Builder
  wideBody() {
    DashPage({ title: '健康', sub: this.subLine, right: (): void => { this.wideHead(); }, content: (): void => { this.wideMain(); } })
  }

  @Builder
  wideMain() {
    StatRow({
      vals: this.stats(), onTap: (idx: number): void => {
        // 数据卡:点"最近血压"去测血压,其余的不响应(下面面板里就是)
        if (idx === 0) {
          router.pushUrl({ url: 'pages/MeasureVitals' });
        }
      }
    })
    DashCols({ ratio: 2, equal: true, left: (): void => { this.wideLeft(); }, right: (): void => { this.wideRight(); } })
  }

  @Builder
  wideLeft() {
    // 两栏的最后都是面板:DashCols(equal: true)会把矮的一栏最后一张面板的底边补到和另一栏对齐
    Column({ space: fx(14) }) {
      DashPanel({
        title: '最近血压', sub: this.lastLabel(),
        content: (): void => { this.bpChart(); }, moreView: (): void => { this.wideBpState(); }
      })
      DashPanel({
        title: '全部记录', sub: `共 ${this.records.length} 条血压记录`, pad: 0,
        content: (): void => { this.wideRecBody(); }
      })
    }
    .width('100%')
  }

  // 面板右上的状态:一个点加一个词(还没有记录时不放)
  @Builder
  wideBpState() {
    if (this.records.length > 0) {
      St({ text: this.lastAbn ? '偏高' : '正常', kind: this.lastAbn ? 'warn' : 'ok' })
    }
  }

  // 宽屏上全部记录直接摊开,不用点"展开"
  @Builder
  wideRecBody() {
    PadList() {
      if (this.records.length === 0) {
        Note({ text: '还没有记录,量完血压填一次就有了' })
      }
      ForEach(this.records, (r: HealthRecord, idx: number) => {
        this.recRow(r, idx === this.records.length - 1)
      }, (r: HealthRecord) => `wide-rec-${r.id}`)
    }
  }

  @Builder
  wideRight() {
    Column({ space: fx(14) }) {
      DashPanel({ title: '脉率', sub: this.vitalsSub(), content: (): void => { this.wideHrBody(); } })
      DashPanel({
        title: '健康解读', sub: '最近 7 次血压、脉率', content: (): void => { this.wideReadBody(); }
      })
    }
    .width('100%')
  }

  @Builder
  wideHrBody() {
    Row({ space: fx(4) }) {
      Text(this.hrText)
        .fontSize(sr(40, 36))
        .fontWeight(FontWeight.Bold)
        .fontColor(this.hrText === '--' ? C.MUTED : C.HEART_TX)
        .maxLines(1)
      Text('次/分')
        .fontSize(sr(14, 13))
        .fontWeight(FontWeight.Bold)
        .fontColor(C.MUTED)
        .margin({ bottom: fx(8) })
    }
    .alignItems(VerticalAlign.Bottom)
    if (this.hr7.length === 0) {
      Note({ text: '还没有脉率记录' })
    } else {
      Text('最近 7 天')
        .fontSize(sr(12, 11))
        .fontWeight(FontWeight.Bold)
        .fontColor(C.MUTED)
        .margin({ top: fx(12) })
      Spark({
        vals: this.hr7, hgt: 96, color: C.HEART, fill: 'rgba(255,93,126,0.14)', lo: 50, hi: 100, stroke: 2.6, dot: true,
        fit: true
      })
        .margin({ top: fx(6) })
    }
  }

  // 解读里的一行:小圆点(正常绿 / 偏高琥珀)+ 一句话
  @Builder
  readRow(text: string, warn: boolean) {
    Row({ space: fx(8) }) {
      Column()
        .width(fx(6))
        .height(fx(6))
        .borderRadius(999)
        .backgroundColor(warn ? C.WARN_BAR : C.OK)
        .flexShrink(0)
      Text(text)
        .fontSize(sr(14, 13))
        .fontColor(C.TEXT)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }

  @Builder
  wideReadBody() {
    Column({ space: fx(10) }) {
      if (this.bars.length > 0) {
        this.readRow(this.subLine, this.hi7 > 0)
        this.readRow(`近 ${this.bars.length} 次平均 ${this.avgText} mmHg,收缩压最高 ${this.maxText}`, this.okCount < this.bars.length)
      } else {
        Note({ text: '还没有血压记录,量完填一次就有了' })
      }
      this.readRow(`收缩压到 ${this.thVal()} mmHg 就算偏高(家人端的"告警阈值"里可以改)`, false)
      this.readRow(`脉率:${this.vitalsSub()}`, false)
    }
    .width('100%')
  }
}
