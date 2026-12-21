// 老人首页的"今日一杯"卡(2026-12-20 用户要求:"首页可以有养生的东西,但 ui 设计好一点"):
// 手机上(2026-12-20 晚改的)整张卡就是茶的照片,小标 / 茶名 / "看做法"压在照片上(见 photoCard);
// 宽屏首页左栏是白底大卡:左边这款茶的实拍照片(方图,不裁),右边是"今日一杯"小标 + 茶名 + 适合谁 + 功效和材料,右下角"看做法"(见 textCard)。
// 这张白底大卡要这一栏有 620vp 宽才用(big):电脑窗口没最大化、这一栏只有四百多宽时,改成照片在上、字在下的摞版(见 stackCard;2026-12-20 晚在模拟器悬浮窗里看到的)。
// 点一下整张卡进做法页。不铺底色、不放通栏大按钮,让照片说话。
// (2026-12-18 以前首页顶上是这条的绿色渐变横幅,用户嫌难看拿掉了;养生页轮播下面原来还有一张白底小卡 views/CareHero,2026-12-20 晚按用户要求去掉了:今日一杯只在首页有)
// 选哪一杯见 CareCheck.today:当季、适合老人、和"在吃的药"没有"先问医生"级别的冲突,按日期轮换 —— 和养生页、桌面卡片是同一杯。
// 药库是从本机数据库异步读出来的:读完(dbReady 变化)重算一遍,所以订阅了它
// kind:'phone' = 手机首页竖屏用的小卡(照片 124);'wide' = 宽屏首页左栏用的大卡(照片 336)。(别叫 size:和组件自带的属性方法重名,编译不过)
import { router } from '@kit.ArkUI';
import { C, fx, shCard, sr } from '../common/Theme';
import { Medication, TeaParams } from '../common/Model';
import { CareDB, Tea } from '../common/CareDB';
import { CareCheck, MedKnown } from '../common/CareCheck';
import { CarePics } from '../common/CarePics';
import { TabIx } from '../common/TabIx';
import { Ic } from '../common/Ui';

@Component
export struct CareToday {
  @Prop kind: string = 'phone';
  @StorageLink('meds') meds: Medication[] = [];
  @StorageLink('elderTab') elderTab: number = 0;   // 今天没有合适的茶时,卡上的入口去养生页(下标见 common/TabIx)
  @StorageLink('drugDbReady') @Watch('onDb') dbReady: boolean = false;
  @State gen: number = 0;

  private onDb(): void {
    this.gen = this.gen + 1;
  }

  private wide(): boolean {
    return this.kind === 'wide';
  }

  // 宽屏左栏够不够宽,放得下"照片 336 + 一栏字"的白底大卡。电脑上的窗口不是最大化(悬浮窗拖窄了)时这一栏只有 400 多 vp,
  // 照片还是 336 的话字就被挤成一条竖线(2026-12-20 晚在模拟器的悬浮窗里看到的):不够宽就换成上下摞的卡(见 stackCard)。
  // 卡的实际宽度由 build 里外面包的那一层量(cardW);还没量到(-1)先按放得下算,量完再换
  @State cardW: number = -1;

  private big(): boolean {
    return this.wide() && (this.cardW < 0 || this.cardW >= fx(620));
  }

  // 宽屏但这一栏不宽(电脑窗口没最大化、这一栏约 420 ~ 620):照片在上(整张卡那么宽)、字在下,上下摞着(见 stackCard)。
  // 手机那种 170 高的照片卡放到这一栏里,下面会空出一大块白(右栏"今天的药"比它高),所以不用它
  private stacked(): boolean {
    return this.wide() && !this.big();
  }

  // 这张卡里这块照片的边长(vp):白底大卡上随卡的宽度伸缩(200 ~ 336;电脑上窗口最大化时这张卡约 690 宽,照片正好还是 336)
  private photo(): number {
    if (!this.wide()) {
      return fx(124);
    }
    const room: number = (this.cardW > 0 ? this.cardW : fx(690)) - fx(44);
    return Math.round(Math.max(fx(200), Math.min(fx(336), room * 0.52)));
  }

  // 上下摞的那张卡里照片的高度(vp)
  private photoH(): number {
    const w: number = (this.cardW > 0 ? this.cardW : fx(430)) - fx(36);
    return Math.round(Math.max(fx(120), Math.min(fx(210), w * 0.42)));
  }

  private season(): string {
    return CareDB.seasonNow(new Date().getMonth() + 1);
  }

  private medList(): MedKnown[] {
    return CareCheck.medsOf(this.meds);
  }

  private tea(): Tea | null {
    // 读一下 gen(它在 build 里被读到才会被订阅):药库读完(dbReady 变化)时这张卡重算一遍,前一会儿算出的"先问医生"才作数
    const ready: boolean = this.gen >= 0;
    return CareCheck.today(this.season(), 'elder', CareCheck.dayIndex(new Date()), ready ? this.medList() : []);
  }

  private t(): Tea {
    return this.tea() as Tea;
  }

  private openDetail(): void {
    if (this.tea() === null) {
      return;
    }
    const p: TeaParams = { id: this.t().id };
    router.pushUrl({ url: 'pages/TeaDetail', params: p });
  }

  private onCard(): void {
    if (this.tea() === null) {
      this.elderTab = TabIx.E_CARE;
    } else {
      this.openDetail();
    }
  }

  // 最上面一行:"今日一杯"小标 + 日期和季节;国家卫健委食养指南里的原方再给一个描边小标(自己搭配的不标)
  @Builder
  tags() {
    Row({ space: fx(this.wide() ? 8 : 6) }) {
      Text('今日一杯')
        .fontSize(fx(this.wide() ? 13 : 12))
        .fontWeight(FontWeight.Bold)
        .fontColor(C.CARE_TX)
        .backgroundColor(C.CARE_T)
        .borderRadius(999)
        .padding({ left: fx(9), right: fx(9), top: fx(3), bottom: fx(3) })
      Text(CareCheck.dateLine(new Date()))
        .fontSize(fx(this.wide() ? 13 : 12))
        .fontColor(C.MUTED)
        .maxLines(1)
      if (this.tea() !== null && this.t().off) {
        Text('食养指南原方')
          .fontSize(fx(this.wide() ? 13 : 12))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.CARE_TX)
          .border({ width: 1, color: C.CARE })
          .borderRadius(999)
          .padding({ left: fx(8), right: fx(8), top: fx(2), bottom: fx(2) })
      }
    }
    .alignItems(VerticalAlign.Center)
  }

  // 右下角入口的内边距:大卡是描边小胶囊,小卡只是一行字
  private morePad(): Padding {
    if (this.wide()) {
      const p: Padding = { left: fx(14), right: fx(12), top: fx(8), bottom: fx(8) };
      return p;
    }
    const q: Padding = { left: 0, right: 0, top: fx(2), bottom: fx(2) };
    return q;
  }

  private moreBorder(): BorderOptions {
    if (this.wide()) {
      const b: BorderOptions = { width: 1.5, color: C.CARE };
      return b;
    }
    const z: BorderOptions = { width: 0, color: C.CARE };
    return z;
  }

  // 右下角的入口:小卡上是一行字,大卡是一个描边的小胶囊
  @Builder
  more(label: string) {
    Row({ space: fx(4) }) {
      Text(label)
        .fontSize(fx(this.wide() ? 15 : 14))
        .fontWeight(FontWeight.Bold)
        .fontColor(C.CARE_TX)
      Ic({ name: 'right', sz: fx(this.wide() ? 16 : 14), color: C.CARE_TX, sw: 2.8 })
    }
    .alignItems(VerticalAlign.Center)
    .padding(this.morePad())
    .border(this.moreBorder())
    .borderRadius(999)
  }

  // 手机首页:整张卡就是这款茶的照片(和养生页顶上的轮播一个路数),字压在照片上,点一下进做法页。
  // 2026-12-20 晚用户说原来那张"白底 + 一张小图"的卡"超出屏幕、设计不太好看、一点亮点没有":那一行"今日一杯 · 日期 · 食养指南原方"
  // 在手机上排不下,最后一个小标被挤出了屏幕。现在照片占满,顶上最多两个小标、日期靠右(放不下就省略),底下是茶名和"看做法"
  @Builder
  photoCard() {
    Stack() {
      Image(CarePics.tea(this.t().id))
        .width('100%')
        .height('100%')
        .objectFit(ImageFit.Cover)
        .draggable(false)
      // 上下各压一层渐变(下面深、上面浅一点):照片是亮色的,白字靠它才看得清
      Column()
        .width('100%')
        .height('100%')
        .linearGradient({
          angle: 180,
          colors: [['rgba(17,24,39,0.36)', 0], ['rgba(17,24,39,0)', 0.24], ['rgba(17,24,39,0)', 0.32], ['rgba(17,24,39,0.84)', 1]]
        })
      Column() {
        // 顶上一行:"今日一杯" + 原方小标(国家卫健委食养指南里的原方才标,自己搭配的不标),日期和季节靠右
        Row({ space: fx(6) }) {
          Text('今日一杯')
            .fontSize(fx(12))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.CARE_TX)
            .backgroundColor(C.WHITE)
            .borderRadius(999)
            .padding({ left: fx(9), right: fx(9), top: fx(3), bottom: fx(3) })
            .flexShrink(0)
          if (this.t().off) {
            Text('食养指南原方')
              .fontSize(fx(12))
              .fontWeight(FontWeight.Bold)
              .fontColor(C.TEXT)
              .backgroundColor('rgba(255,255,255,0.92)')
              .borderRadius(999)
              .padding({ left: fx(8), right: fx(8), top: fx(3), bottom: fx(3) })
              .flexShrink(0)
          }
          // 日期占剩下的宽度、靠右写;两个小标把地方占满时它自己省略,不会再挤出卡外
          Text(CareCheck.dateLine(new Date()))
            .fontSize(fx(12))
            .fontWeight(FontWeight.Medium)
            .fontColor(C.WHITE)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .textAlign(TextAlign.End)
            .layoutWeight(1)
            .textShadow({ radius: 4, color: 'rgba(17,24,39,0.55)', offsetY: 1 })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Blank()

        // 底下一行:茶名 + 适合谁(一行),右下角"看做法"
        Row({ space: fx(10) }) {
          Column({ space: fx(3) }) {
            Text(this.t().name)
              .fontSize(fx(26))
              .fontWeight(FontWeight.Bold)
              .fontColor(C.WHITE)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .textShadow({ radius: 6, color: 'rgba(17,24,39,0.45)', offsetY: 1 })
            Text(this.t().forText)
              .fontSize(fx(13))
              .fontColor('rgba(255,255,255,0.93)')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .textShadow({ radius: 4, color: 'rgba(17,24,39,0.5)', offsetY: 1 })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          Row({ space: fx(4) }) {
            Text('看做法')
              .fontSize(fx(14))
              .fontWeight(FontWeight.Bold)
              .fontColor(C.CARE_TX)
            Ic({ name: 'right', sz: fx(14), color: C.CARE_TX, sw: 2.8 })
          }
          .alignItems(VerticalAlign.Center)
          .padding({ left: fx(14), right: fx(12), top: fx(8), bottom: fx(8) })
          .backgroundColor(C.WHITE)
          .borderRadius(999)
          .flexShrink(0)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .height('100%')
      .padding(fx(14))
    }
    .width('100%')
    // 170 高:比原来那张白底卡只高 18vp,张奶奶那台手机(Mate 60 Pro)上首页还是不用滚动就看得全(家人卡在底栏上面)
    .height(fx(170))
    .borderRadius(fx(24))
    .clip(true)
    .shadow(shCard())
    .onClick(() => {
      this.onCard();
    })
  }

  // 宽屏、但这一栏不够宽(420 ~ 620)时的卡:照片横着放在最上面(整张卡那么宽),下面是"今日一杯"小标 + 茶名 + 适合谁 + "看做法"
  @Builder
  stackCard() {
    Column({ space: fx(8) }) {
      Image(CarePics.tea(this.t().id))
        .width('100%')
        .height(this.photoH())
        .borderRadius(fx(20))
        .objectFit(ImageFit.Cover)
        .draggable(false)
      this.tags()
      Text(this.t().name)
        .fontSize(sr(26, 24))
        .fontWeight(FontWeight.Bold)
        .fontColor(C.TEXT)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Text(this.t().forText)
        .fontSize(fx(14))
        .fontColor(C.MUTED)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .lineHeight(fx(21))
      Row() {
        Blank()
        this.more('看做法')
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding(fx(18))
    .borderRadius(fx(28))
    .border({ width: 1, color: C.GLASS_LINE })
    .backgroundColor(C.CARD)
    .shadow(shCard())
    .onClick(() => {
      this.onCard();
    })
  }

  // 白底的卡:宽屏首页左栏的大卡(照片 336 + 茶名 / 功效 / 适合谁 / 材料);手机上今天没有合适的茶时也用它(只有字,不硬推)
  @Builder
  textCard() {
    Row({ space: fx(this.wide() ? 22 : 14) }) {
      if (this.tea() !== null) {
        Image(CarePics.tea(this.t().id))
          .width(this.photo())
          .height(this.photo())
          .borderRadius(fx(this.wide() ? 26 : 20))
          .objectFit(ImageFit.Cover)
          .draggable(false)
      }
      Column({ space: fx(this.wide() ? 10 : 5) }) {
        this.tags()
        if (this.tea() !== null) {
          Text(this.t().name)
            .fontSize(this.wide() ? sr(32, 28) : fx(21))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.TEXT)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.wide()) {
            Text(this.t().effect)
              .fontSize(sr(17, 16))
              .fontWeight(FontWeight.Medium)
              .fontColor(C.TEXT)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          Text(this.t().forText)
            .fontSize(fx(this.wide() ? 14 : 13))
            .fontColor(C.MUTED)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .lineHeight(fx(this.wide() ? 21 : 19))
          if (this.wide()) {
            // 大卡上材料单独一行("材料:橘皮、荷叶、山楂、麦芽"),排在最下面、"看做法"的上面
            Blank()
            Text(`材料:${CareDB.partsText(this.t(), false)}`)
              .fontSize(sr(14, 13))
              .fontColor(C.MUTED)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .lineHeight(fx(20))
          }
          this.more('看做法')
        } else {
          // 今天没有合适的茶(当季适合的茶和"在吃的药"都有"先问医生"级别的冲突):不硬推,指去养生页
          Text('今天先不推荐茶')
            .fontSize(this.wide() ? sr(32, 28) : fx(21))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.TEXT)
            .maxLines(1)
          Text('当季适合的茶和你在吃的药都有冲突,想喝的话先问医生')
            .fontSize(fx(this.wide() ? 14 : 13))
            .fontColor(C.MUTED)
            .maxLines(this.wide() ? 3 : 2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .lineHeight(fx(this.wide() ? 21 : 19))
          if (this.wide()) {
            Blank()
          }
          this.more('去养生页看看')
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      .height(this.photo())
    }
    .width('100%')
    .padding(fx(this.wide() ? 22 : 14))
    .borderRadius(fx(this.wide() ? 30 : 24))
    .border({ width: 1, color: C.GLASS_LINE })
    .backgroundColor(C.CARD)
    .shadow(shCard())
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      this.onCard();
    })
  }

  build() {
    // 外面这一层只用来量卡的宽度(里面那两种卡自己的宽度都是跟着内容走的,量不出这一栏有多宽)
    Column() {
      if (this.tea() === null || this.big()) {
        // 没有合适的茶(只有字),或者这一栏够宽:白底的卡
        this.textCard()
      } else if (this.wide()) {
        this.stackCard()
      } else {
        this.photoCard()
      }
    }
    .width('100%')
    .onAreaChange((_old: Area, now: Area): void => {
      const w: number = Number(now.width);
      if (w > 0 && Math.round(w) !== this.cardW) {
        this.cardW = Math.round(w);
      }
    })
  }
}
