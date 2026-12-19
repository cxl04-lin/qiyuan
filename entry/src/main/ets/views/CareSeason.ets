// 养生页顶上的四季轮播:春 / 夏 / 秋 / 冬 各推荐一款当季最常喝的茶(选哪四款见 CareShow),底图按这四款画。
// 自动轮换,也能手指划;右上角的小圆点点一下跳到那一季;点一张就进那款茶的做法页。
// 季节、茶名、功效这些字是这里叠在图上的(底下压了一层青绿渐变,白字才看得清),所以换底图不用重做字。
// 和"在吃的药"有交叉的茶,图上也标"先问医生 / 和药要留意"(算法和茶饮列表一样,见 CareCheck)。
import { router } from '@kit.ArkUI';
import { C, fx, sr } from '../common/Theme';
import { Medication, TeaParams } from '../common/Model';
import { CareDB, Tea } from '../common/CareDB';
import { CareCheck, MedKnown } from '../common/CareCheck';
import { CareShow } from '../common/CareShow';

@Component
export struct CareSeason {
  @StorageLink('meds') meds: Medication[] = [];
  // 药库是从本机数据库异步读出来的:读完让它重算一遍茶饮和药的交叉
  @StorageLink('drugDbReady') @Watch('onDb') dbReady: boolean = false;
  @State ix: number = 0;          // 现在停在第几张
  @State w: number = 0;           // 轮播的宽度(vp)
  @State h: number = 0;           // 轮播的高度(vp)
  @State gen: number = 0;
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

  // 按宽度定高度:手机上约一半宽,很宽的屏(平板 / 电脑)最高到 300,免得图被拉得太扁
  private heightOf(w: number): number {
    return Math.round(Math.max(sr(190, 170), Math.min(fx(300), w * 0.5)));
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
              .fontSize(sr(12, 11))
              .fontWeight(FontWeight.Bold)
              .fontColor(C.CARE_TX)
              .backgroundColor(C.WHITE)
              .borderRadius(999)
              .padding({ left: sr(10, 9), right: sr(10, 9), top: sr(3, 3), bottom: sr(3, 3) })
            if (this.warnAt(i) >= 2) {
              Text('先问医生')
                .fontSize(sr(12, 11))
                .fontWeight(FontWeight.Bold)
                .fontColor(C.SOS_TX)
                .backgroundColor('rgba(255,255,255,0.94)')
                .borderRadius(999)
                .padding({ left: sr(8, 7), right: sr(8, 7), top: sr(3, 3), bottom: sr(3, 3) })
            } else if (this.warnAt(i) === 1) {
              Text('和药要留意')
                .fontSize(sr(12, 11))
                .fontWeight(FontWeight.Bold)
                .fontColor(C.ORANGE_TX)
                .backgroundColor('rgba(255,255,255,0.94)')
                .borderRadius(999)
                .padding({ left: sr(8, 7), right: sr(8, 7), top: sr(3, 3), bottom: sr(3, 3) })
            }
          }
          .alignItems(VerticalAlign.Center)
          Text((this.teaAt(i) as Tea).name)
            .fontSize(sr(25, 22))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.WHITE)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Text((this.teaAt(i) as Tea).effect)
            .fontSize(sr(14, 13))
            .fontWeight(FontWeight.Medium)
            .fontColor('rgba(255,255,255,0.95)')
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Text(CareDB.partsText((this.teaAt(i) as Tea), true))
            .fontSize(sr(12, 11))
            .fontColor('rgba(255,255,255,0.82)')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')
        // 右边留出三成给杯子
        .padding({ left: sr(16, 14), right: '30%', bottom: sr(14, 12) })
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
      this.h = this.heightOf(this.w);
    })
  }
}
