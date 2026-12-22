// 养生页顶上的四季轮播:春 / 夏 / 秋 / 冬 各推荐一款当季最常喝的茶(选哪四款见 CareShow),底图按这四款画。
// 自动轮换,也能手指划;右上角的小圆点点一下跳到那一季;点一张就进那款茶的做法页。
// 季节、茶名、功效这些字是这里叠在图上的(底下压了一层青绿渐变,白字才看得清),所以换底图不用重做字。
// 和"在吃的药"有交叉的茶,图上也标"先问医生 / 和药要留意"(算法和茶饮列表一样,见 CareCheck)。
// tall = true:宽屏养生页左栏里那一张,比手机上高得多(下面 SeasonList 那张清单要和它底边对齐,见 CareView)
import { router } from '@kit.ArkUI';
import { C, fx, shCard, sr } from '../common/Theme';
import { Medication, TeaParams } from '../common/Model';
import { CareDB, Tea } from '../common/CareDB';
import { CareCheck, MedKnown } from '../common/CareCheck';
import { CareShow } from '../common/CareShow';
import { CarePics } from '../common/CarePics';
import { Ic } from '../common/Ui';

@Component
export struct CareSeason {
  @Prop tall: boolean = false;
  @StorageLink('meds') meds: Medication[] = [];
  // 药库是从本机数据库异步读出来的:读完让它重算一遍茶饮和药的交叉
  @StorageLink('drugDbReady') @Watch('onDb') dbReady: boolean = false;
  @State ix: number = 0;          // 现在停在第几张
  @State w: number = 0;           // 轮播的宽度(vp)
  @State h: number = 0;           // 轮播的高度(vp)
  @State gen: number = 0;
  @StorageLink('fitAreaH') @Watch('onAreaH') areaH: number = 0;   // 页面可用的高度(vp),见 FitScale;tall 那一张按它定高度
  private ctrl: SwiperController = new SwiperController();

  aboutToAppear(): void {
    // 一进来先停在当前季节那张
    this.ix = CareShow.seasonIndex(CareDB.seasonNow(new Date().getMonth() + 1));
  }

  private onDb(): void {
    this.gen = this.gen + 1;
  }

  private medList(): MedKnown[] {
    return CareCheck.medsOf(this.meds);
  }

  private teaAt(i: number): Tea | null {
    return CareShow.pickAt(i);
  }

  // 第 i 张的茶和"在吃的药"的关系:0 没发现 / 1 留意 / 2 先问医生
  private warnAt(i: number): number {
    const t: Tea | null = this.teaAt(i);
    return t !== null ? CareCheck.worst(CareCheck.cautions(t, this.medList())) : 0;
  }

  private open(i: number): void {
    const t: Tea | null = this.teaAt(i);
    if (t === null) {
      return;
    }
    const p: TeaParams = { id: t.id };
    router.pushUrl({ url: 'pages/TeaDetail', params: p });
  }

  // 按宽度定高度:手机上约一半宽,很宽的屏(平板 / 电脑)最高到 300,免得图被拉得太扁。
  // tall(宽屏养生页左栏):至少 400 高,不再压成一条扁的横幅(2026-12-20 晚用户嫌宽屏养生页难看);
  // 窗口越高它越高(电脑上窗口最大化时页面下面空着四分之一,同晚在模拟器上看到的),最高到宽度的 0.6 倍,
  // 并且不超过"页面高度 − 535"(页头 + 下面的"茶类"一排大约占这么多,再高整页就要滚动)
  private heightOf(w: number): number {
    if (this.tall) {
      return Math.round(Math.max(fx(400), Math.min(w * 0.6, fx(this.areaH - 535))));
    }
    return Math.round(Math.max(sr(190, 170), Math.min(fx(300), w * 0.5)));
  }

  // 窗口只是上下变了高度时这一块自己的尺寸不变、onAreaChange 不来,所以另看页面高度
  private onAreaH(): void {
    if (this.tall && this.w > 0) {
      this.applyH();
    }
  }

  private applyH(): void {
    this.h = this.heightOf(this.w);
    if (this.tall) {
      // 告诉右栏的"四季最火"清单(SeasonList):它照这个高度排,两栏底边对齐、卡片里不留空白
      AppStorage.setOrCreate('careHeroH', this.h);
    }
  }

  // 宽屏那一张很大(电脑上窗口最大化时约 930 × 560),压在角上的字也跟着大一号,不然小小一团缩在角上。手机上和原来一样
  private f1(): number {
    return this.tall ? fx(13) : sr(12, 11);
  }

  private f2(): number {
    return this.tall ? fx(34) : sr(25, 22);
  }

  private f3(): number {
    return this.tall ? fx(18) : sr(14, 13);
  }

  private f4(): number {
    return this.tall ? fx(14) : sr(12, 11);
  }

  private pad(): Padding {
    if (this.tall) {
      const t: Padding = { left: fx(26), right: '30%', bottom: fx(24) };
      return t;
    }
    const p: Padding = { left: sr(16, 14), right: '30%', bottom: sr(14, 12) };
    return p;
  }

  // 一张:底图 + 渐变 + 季节小标 + 茶名 + 功效 + 材料
  @Builder
  slide(i: number) {
    Stack({ alignContent: Alignment.BottomStart }) {
      Image(CareShow.seasonPic(CareShow.seasonOf(i)))
        .width('100%')
        .height('100%')
        .objectFit(ImageFit.Cover)
      Column()
        .width('100%')
        .height('68%')
        .linearGradient({ angle: 180, colors: [['rgba(6,64,60,0)', 0], ['rgba(6,64,60,0.84)', 1]] })
      if (this.teaAt(i) !== null) {
        Column({ space: sr(4, 3) }) {
          Row({ space: sr(6, 5) }) {
            Text(`${CareShow.seasonOf(i)}季最火`)
              .fontSize(this.f1())
              .fontWeight(FontWeight.Bold)
              .fontColor(C.CARE_TX)
              .backgroundColor(C.WHITE)
              .borderRadius(999)
              .padding({ left: sr(10, 9), right: sr(10, 9), top: sr(3, 3), bottom: sr(3, 3) })
            if (this.warnAt(i) >= 2) {
              Text('先问医生')
                .fontSize(this.f1())
                .fontWeight(FontWeight.Bold)
                .fontColor(C.SOS_TX)
                .backgroundColor('rgba(255,255,255,0.94)')
                .borderRadius(999)
                .padding({ left: sr(8, 7), right: sr(8, 7), top: sr(3, 3), bottom: sr(3, 3) })
            } else if (this.warnAt(i) === 1) {
              Text('和药要留意')
                .fontSize(this.f1())
                .fontWeight(FontWeight.Bold)
                .fontColor(C.ORANGE_TX)
                .backgroundColor('rgba(255,255,255,0.94)')
                .borderRadius(999)
                .padding({ left: sr(8, 7), right: sr(8, 7), top: sr(3, 3), bottom: sr(3, 3) })
            }
          }
          .alignItems(VerticalAlign.Center)
          Text((this.teaAt(i) as Tea).name)
            .fontSize(this.f2())
            .fontWeight(FontWeight.Bold)
            .fontColor(C.WHITE)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Text((this.teaAt(i) as Tea).effect)
            .fontSize(this.f3())
            .fontWeight(FontWeight.Medium)
            .fontColor('rgba(255,255,255,0.95)')
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Text(CareDB.partsText((this.teaAt(i) as Tea), true))
            .fontSize(this.f4())
            .fontColor('rgba(255,255,255,0.82)')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')
        // 右边留出三成给杯子
        .padding(this.pad())
      }
    }
    .width('100%')
    .height('100%')
    .onClick(() => {
      this.open(i);
    })
  }

  build() {
    Row() {
      Stack({ alignContent: Alignment.TopEnd }) {
        Swiper(this.ctrl) {
          ForEach(CareShow.SEASONS, (s: string, i: number) => {
            this.slide(i)
          }, (s: string) => `${s}-${this.gen}`)
        }
        .width('100%')
        .height(this.h > 0 ? this.h : sr(200, 180))
        .index(this.ix)
        .autoPlay(true)
        .interval(4500)
        .duration(600)
        .loop(true)
        .cachedCount(2)
        .indicator(false)
        .borderRadius(fx(26))
        .clip(true)
        .onChange((i: number) => {
          this.ix = i;
        })

        // 小圆点:当前那季的变长,点一下跳过去
        Row({ space: fx(5) }) {
          ForEach(CareShow.SEASONS, (s: string, i: number) => {
            Column()
              .width(this.ix === i ? fx(20) : fx(7))
              .height(fx(7))
              .borderRadius(999)
              .backgroundColor(this.ix === i ? C.WHITE : 'rgba(255,255,255,0.6)')
              .animation({ duration: 220, curve: Curve.EaseOut })
              .onClick(() => {
                this.ix = i;
              })
          }, (s: string) => `d-${s}`)
        }
        .padding({ left: fx(9), right: fx(7), top: fx(5), bottom: fx(5) })
        .margin(fx(10))
        .backgroundColor('rgba(16,48,44,0.22)')
        .borderRadius(999)
      }
      .width(this.w > 0 ? this.w : '100%')
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
    .onAreaChange((_old: Area, now: Area): void => {
      const w: number = Number(now.width);
      if (!(w > 0)) {
        return;
      }
      // 很宽的屏上轮播最宽 1100(和下面的茶类卡同一宽度,左右对齐;2026-12-18 换成实拍照片后图不会被压得太扁),居中
      this.w = Math.round(Math.min(w, fx(1100)));
      this.applyH();
    })
  }
}

// 宽屏养生页右栏:"四季最火"清单。春 / 夏 / 秋 / 冬 各一行(季节小标、功效、茶名、这杯茶的照片),点一行进做法页。
// (2026-12-20 晚宽屏养生页重排时加的:轮播一次只看得见一季,这里四季都在,右栏也不空着。当前季节的小标是实心的)
// 高度直接照左栏轮播的来(AppStorage 'careHeroH',CareSeason tall 写的):四行按权重平分卡片里剩下的高度,小图跟着长一点(64 ~ 108)。
// (2026-12-21 凌晨改。原来那一版是"清单量自己的自然高度、比轮播矮多少就撑多少",再由 DashCols 的 equal 给矮的一栏补卡底 ——
//  三处互相等着量尺寸,偶尔卡在中间状态:轮播底下多出一大块空白、下面的茶类被顶出窗口。现在轮播定高度、清单照着排,
//  这一行不用 equal;轮播最矮 400,这张清单自然高度不到 400,所以两栏总是齐的)
@Component
export struct SeasonList {
  @StorageLink('careHeroH') heroH: number = 0;    // 左栏轮播的高度(vp),CareSeason tall 写进 AppStorage
  @State rowsH: number = 0;                       // 四行那一块量到的高度(vp)

  private nowIx(): number {
    return CareShow.seasonIndex(CareDB.seasonNow(new Date().getMonth() + 1));
  }

  // 一行里那张小图的边长:四行平分,每行比四分之一略小
  private thumb(): number {
    return Math.round(Math.max(fx(64), Math.min(fx(108), this.rowsH / 4 - fx(10))));
  }

  // 小图够大的时候字也大一号
  private big(): boolean {
    return this.thumb() > fx(86);
  }

  private open(i: number): void {
    const t: Tea | null = CareShow.pickAt(i);
    if (t === null) {
      return;
    }
    const p: TeaParams = { id: t.id };
    router.pushUrl({ url: 'pages/TeaDetail', params: p });
  }

  @Builder
  rows() {
    Column({ space: fx(12) }) {
      ForEach(CareShow.SEASONS, (s: string, i: number) => {
        this.row(i)
      }, (s: string) => s)
    }
    .width('100%')
    .layoutWeight(1)
    .onAreaChange((_old: Area, now: Area): void => {
      const h: number = Math.round(Number(now.height));
      if (h > 0 && h !== this.rowsH) {
        this.rowsH = h;
      }
    })
  }

  @Builder
  row(i: number) {
    Row({ space: fx(12) }) {
      Image(CarePics.tea((CareShow.pickAt(i) as Tea).id))
        .width(this.thumb())
        .height(this.thumb())
        .borderRadius(this.thumb() / 4)
        .objectFit(ImageFit.Cover)
        .draggable(false)
      Column({ space: fx(3) }) {
        Row({ space: fx(8) }) {
          Text(`${CareShow.seasonOf(i)}季`)
            .fontSize(this.big() ? fx(13) : fx(12))
            .fontWeight(FontWeight.Bold)
            .fontColor(this.nowIx() === i ? C.WHITE : C.CARE_TX)
            .backgroundColor(this.nowIx() === i ? C.CARE : C.CARE_T)
            .borderRadius(999)
            .padding({ left: fx(9), right: fx(9), top: fx(3), bottom: fx(3) })
            .flexShrink(0)
          Text((CareShow.pickAt(i) as Tea).effect)
            .fontSize(this.big() ? fx(14) : fx(13))
            .fontColor(C.MUTED)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        Text((CareShow.pickAt(i) as Tea).name)
          .fontSize(this.big() ? fx(22) : fx(19))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.TEXT)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Ic({ name: 'right', sz: fx(16), color: C.CHEV, sw: 2.4 })
    }
    .width('100%')
    .layoutWeight(1)
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      this.open(i);
    })
  }

  // 白卡自己画(不用 DashPanel:它的卡片高度跟着内容走,撑不到外面给的高度)
  build() {
    Column() {
      Column({ space: fx(2) }) {
        Text('四季最火')
          .fontSize(fx(19))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.TEXT)
          .maxLines(1)
        Text('每个季节最常喝的一杯')
          .fontSize(fx(13))
          .fontColor(C.MUTED)
          .maxLines(1)
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')

      this.rows()
    }
    .width('100%')
    // 轮播还没量出来的时候先按自然高度排
    .height(this.heroH > 0 ? this.heroH : 'auto')
    .padding({ left: fx(18), right: fx(18), top: fx(18), bottom: fx(14) })
    .alignItems(HorizontalAlign.Start)
    .borderRadius(fx(22))
    .backgroundColor(C.CARD)
    .shadow(shCard())
    .clip(true)
  }
}
