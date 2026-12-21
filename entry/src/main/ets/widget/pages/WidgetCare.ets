// 桌面卡片 · 今日养生茶(支持 2×4 / 2×2):当季、适合老人、和"在吃的药"没有"先问医生"冲突的一款茶,按日期轮换,
// 和 App 首页的"今日一杯"是同一杯(算法在 CareDB.pickToday;要避开哪几款由快照的 teaAsk 带过来,见 FormSync)。
//   宽卡(2×4,真机上约 342×157vp):左边这款茶的照片;右边"今日养生茶 · 冬" + 茶名 + 功效 + 材料
//   方卡(2×2,真机上约 158×161vp):上面一条这款茶的照片,左上角压一个小标"今日养生茶 · 冬";下面茶名 + 功效
// 版式照用药卡的办法:尺寸直接按 vp 写(卡片里不带单位的数字就是 vp),字号用 vp() 写死;文字行之间用 Blank 弹性留白,
// 行高比预估的大时只是留白变小,不会顶出卡片边框。点一下进 App 打开这款茶的做法页(EntryAbility.applyCardTarget → 养生页)。
// 卡片进程里只引 CareDB(纯数据)和 CarePics(编号 → 工程里的图),不引 Store / Theme / 药库。
// 2026-12-18 App 主线改成养生后新增的卡
import { CareDB, Tea } from '../../common/CareDB';
import { CarePics } from '../../common/CarePics';
import { CardShell, CardTile, K, arr, openTea, vp } from '../CardKit';

const storageLocal = new LocalStorage();

@Entry(storageLocal)
@Component
struct WidgetCare {
  @LocalStorageProp('teaAsk') teaAsk: string[] = [];
  @State narrow: boolean = false;

  private season(): string {
    return CareDB.seasonNow(new Date().getMonth() + 1);
  }

  // 今天这一杯:和 App 里同一个算法(当季、适合老人、避开要"先问医生"的);全都要避开时是 null
  private tea(): Tea | null {
    return CareDB.pickToday(this.season(), 'elder', CareDB.dayIndexOf(new Date()), arr(this.teaAsk));
  }

  private pic(): Resource {
    const t: Tea | null = this.tea();
    return t !== null ? CarePics.tea(t.id) : CarePics.need('');
  }

  private nameText(): string {
    const t: Tea | null = this.tea();
    return t !== null ? t.name : '今天先喝温开水';
  }

  private effectText(): string {
    const t: Tea | null = this.tea();
    return t !== null ? t.effect : '当季的茶都在养生页里';
  }

  private partsText(): string {
    const t: Tea | null = this.tea();
    return t !== null ? CareDB.partsText(t, true) : '';
  }

  private go(): void {
    const t: Tea | null = this.tea();
    openTea(this, t !== null ? t.id : '');
  }

  // 宽卡(2×4):照片 116×116 在左,文字一列在右(高度撑满,行间用 Blank 留白)
  @Builder
  wideBody() {
    Row({ space: 12 }) {
      Image(this.pic())
        .width(116)
        .height(116)
        .borderRadius(22)
        .objectFit(ImageFit.Cover)
        .flexShrink(0)
      Column() {
        Row({ space: 6 }) {
          CardTile({ icon: 'leaf', bg: K.CARE_T, fg: K.CARE_TX, d: 22 })
          Text(`今日养生茶 · ${this.season()}`)
            .fontSize(vp(13))
            .fontWeight(FontWeight.Bold)
            .fontColor(K.CARE_TX)
            .maxLines(1)
        }
        .alignItems(VerticalAlign.Center)

        Blank()

        Text(this.nameText())
          .fontSize(vp(24))
          .minFontSize(16)
          .maxFontSize(24)
          .fontWeight(FontWeight.Bold)
          .fontColor(K.TEXT)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.effectText())
          .fontSize(vp(13))
          .fontWeight(FontWeight.Bold)
          .fontColor(K.TEXT)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        // 材料:最长的 47 字(山药茯苓茶),两行放不下,给三行(文字列竖向还剩约 24vp)
        Text(this.partsText())
          .fontSize(vp(11))
          .fontColor(K.MUTED)
          .maxLines(3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        Blank()
      }
      .layoutWeight(1)
      .height('100%')
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .padding({ left: 16, right: 16, top: 12, bottom: 12 })
    .alignItems(VerticalAlign.Center)
  }

  // 方卡(2×2):上面一条照片(66 高),左上角压一个小标;下面茶名 + 功效
  @Builder
  narrowBody() {
    Column() {
      Stack({ alignContent: Alignment.TopStart }) {
        Image(this.pic())
          .width('100%')
          .height(66)
          .borderRadius(18)
          .objectFit(ImageFit.Cover)
        Text(`今日养生茶 · ${this.season()}`)
          .fontSize(vp(10))
          .fontWeight(FontWeight.Bold)
          .fontColor(K.CARE_TX)
          .maxLines(1)
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .backgroundColor('rgba(255,255,255,0.9)')
          .borderRadius(9)
          .margin(7)
      }
      .width('100%')
      .height(66)

      Blank()

      Text(this.nameText())
        .fontSize(vp(20))
        .minFontSize(15)
        .maxFontSize(20)
        .fontWeight(FontWeight.Bold)
        .fontColor(K.TEXT)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Text(this.effectText())
        .fontSize(vp(11))
        .fontWeight(FontWeight.Medium)
        .fontColor(K.CARE_TX)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .height('100%')
    .padding({ left: 13, right: 13, top: 12, bottom: 12 })
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    GridRow({
      columns: 12,
      breakpoints: { value: ['200vp'], reference: BreakpointsReference.ComponentSize }
    }) {
      GridCol({ span: 12 }) {
        CardShell({
          kind: 'care', onTap: (): void => {
            this.go();
          }
        }) {
          if (this.narrow) {
            this.narrowBody()
          } else {
            this.wideBody()
          }
        }
      }
      .width('100%')
      .height('100%')
    }
    .width('100%')
    .height('100%')
    .onBreakpointChange((bp: string) => {
      this.narrow = (bp === 'xs');
    })
  }
}
