// 养生页、茶类页用的两张卡:茶类卡(一张图 + 名字 + 一句话 + 款数)和茶饮卡(一张图 + 名字 + 功效 + 和药的关系)。
// 卡的宽度由外面量好了传进来(w),同一个网格里的卡片一样宽;w = 0 表示撑满外面给的那一格(茶类页里按权重分宽度的茶卡)。
// 图见 CarePics。茶类的款数小标用这个茶类自己的颜色(CareDB.toneOf,2026-12-20 晚起)
import { C, shCard, sr, fx } from '../common/Theme';
import { Ic } from '../common/Ui';
import { St } from '../common/Kit';
import { CareDB } from '../common/CareDB';
import { CarePics } from '../common/CarePics';

// 茶类卡:id 是茶类的编号('' = 全部茶饮),name / sub 是名字和一句话,count 是这一类有几款
@Component
export struct NeedCard {
  @Prop code: string = '';
  @Prop name: string = '';
  @Prop sub: string = '';
  @Prop count: number = 0;
  @Prop w: number = 160;
  onTap: () => void = (): void => {
  };

  build() {
    Column() {
      Stack({ alignContent: Alignment.BottomEnd }) {
        Image(CarePics.need(this.code))
          .width('100%')
          .aspectRatio(1.25)
          .objectFit(ImageFit.Cover)
          .draggable(false)
        Text(`${this.count} 款`)
          .fontSize(sr(12, 11))
          .fontWeight(FontWeight.Bold)
          .fontColor(CareDB.toneOf(this.code))
          .backgroundColor('rgba(255,255,255,0.94)')
          .borderRadius(999)
          .padding({ left: sr(9, 8), right: sr(9, 8), top: sr(3, 3), bottom: sr(3, 3) })
          .margin(sr(8, 8))
      }
      .width('100%')

      Column({ space: sr(3, 2) }) {
        Row({ space: sr(6, 5) }) {
          Text(this.name)
            .fontSize(sr(18, 16))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.TEXT)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Ic({ name: 'right', sz: sr(16, 15), color: C.CHEV, sw: 2.4 })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        // 一句话固定两行高,同一排的卡片底边才齐
        Text(this.sub)
          .fontSize(sr(12, 11))
          .fontColor(C.MUTED)
          .lineHeight(sr(17, 15))
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .height(sr(36, 32))
          .width('100%')
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
      .padding({ left: sr(12, 10), right: sr(10, 8), top: sr(10, 8), bottom: sr(12, 10) })
    }
    .width(this.w)
    .alignItems(HorizontalAlign.Start)
    .backgroundColor(C.CARD)
    .borderRadius(fx(20))
    .border({ width: 1, color: C.GLASS_LINE })
    .clip(true)
    .shadow(shCard())
    .onClick(() => {
      this.onTap();
    })
  }
}

// 茶饮卡:id 是茶饮的编号;state / warn 是"和药的关系"(先问医生 / 和药要留意 / 偏温·平和·偏凉),由外面算好传进来;
// off = 国家卫健委食养指南里的原方(给个小标)
@Component
export struct TeaCard {
  @Prop code: string = '';
  @Prop name: string = '';
  @Prop effect: string = '';
  @Prop state: string = '';
  @Prop warn: number = 0;
  @Prop off: boolean = false;
  @Prop w: number = 160;
  onTap: () => void = (): void => {
  };

  build() {
    Column() {
      Stack({ alignContent: Alignment.TopStart }) {
        Image(CarePics.tea(this.code))
          .width('100%')
          .aspectRatio(1)
          .objectFit(ImageFit.Cover)
        if (this.off) {
          Text('原方')
            .fontSize(sr(11, 10))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.CARE_TX)
            .backgroundColor('rgba(255,255,255,0.94)')
            .borderRadius(999)
            .padding({ left: sr(8, 7), right: sr(8, 7), top: sr(2, 2), bottom: sr(2, 2) })
            .margin(sr(8, 8))
        }
      }
      .width('100%')

      Column({ space: sr(4, 3) }) {
        // 茶名一行:八个字的名字("山楂菊花决明子茶")在窄一点的卡里(电脑上"全部"排 7 列时一张只有 158 宽)放不下,先略微缩小、实在不行才省略
        // (2026-12-20 深夜);行高写死,字号缩放的时候这一行不跳
        Text(this.name)
          .fontSize(sr(17, 16))
          .maxFontSize(sr(17, 16))
          .minFontSize(sr(14, 13))
          .heightAdaptivePolicy(TextHeightAdaptivePolicy.MAX_LINES_FIRST)
          .lineHeight(sr(24, 22))
          .fontWeight(FontWeight.Medium)
          .fontColor(C.TEXT)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        // 功效固定两行高,同一排的卡片底边才齐
        Text(this.effect)
          .fontSize(sr(13, 12))
          .fontColor(C.MUTED)
          .lineHeight(sr(18, 16))
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .height(sr(38, 34))
          .width('100%')
        St({ text: this.state, kind: this.warn > 0 ? 'warn' : 'muted' })
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
      .padding({ left: sr(12, 10), right: sr(10, 8), top: sr(10, 8), bottom: sr(12, 10) })
    }
    .width(this.w > 0 ? this.w : '100%')
    .alignItems(HorizontalAlign.Start)
    .backgroundColor(C.CARD)
    .borderRadius(fx(20))
    .border({ width: 1, color: C.GLASS_LINE })
    .clip(true)
    .shadow(shCard())
    .onClick(() => {
      this.onTap();
    })
  }
}
