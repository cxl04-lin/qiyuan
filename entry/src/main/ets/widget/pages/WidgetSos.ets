// 桌面卡片 · 紧急呼救(支持 2×4 / 2×2):整张卡片就是一颗大按钮,点一下直接发起紧急呼救
//   宽卡(2×4):左边白色圆钮(红电话,外面一圈细细的白环),右边“紧急呼救”大字和两句说明
//   方卡(2×2):白圆钮 +“紧急呼救”+ 一句说明,居中竖排
// 整张卡是正红渐变,桌面上一眼能看到;会通知到谁写在最后一行。
// 点一下:打开 App → 记一条紧急告警 + 通知家人 + 拨给首位紧急联系人(见 EntryAbility.applyCardTarget 的 sos、Store.runPendingSos)。
// 2026-12-18 App 底栏中间的红钮去掉了,以前是"打开 App 停在首页、再按红钮",现在点卡片就是按红钮,不加二次确认
import { CardShell, CardIcon, K, openApp, tx } from '../CardKit';

const storageLocal = new LocalStorage();

@Entry(storageLocal)
@Component
struct WidgetSos {
  @LocalStorageProp('contactName') contactName: string = '';
  @State narrow: boolean = false;

  // 会通知到谁:没填联系人时说"家人和紧急联系人"
  private notifyText(): string {
    const who: string = tx(this.contactName);
    return who.length > 0 ? `将通知 ${who}` : '将通知家人和紧急联系人';
  }

  private go(): void {
    openApp(this, 'home', 'sos');
  }

  // 白色圆钮 + 外面一圈白环(d = 圆钮直径,环比圆钮大 14)
  @Builder
  sosButton(d: number) {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width(d + 14)
        .height(d + 14)
        .borderRadius(999)
        .border({ width: 2, color: 'rgba(255,255,255,0.40)' })
      Row() {
        CardIcon({ name: 'phone', sz: d * 0.48, color: '#F4302F', sw: 2.4 })
      }
      .width(d)
      .height(d)
      .justifyContent(FlexAlign.Center)
      .borderRadius(999)
      .backgroundColor(K.WHITE)
      .shadow({ radius: 16, color: 'rgba(120,10,10,0.28)', offsetY: 6 })
    }
    .width(d + 14)
    .height(d + 14)
    .flexShrink(0)
  }

  @Builder
  narrowBody() {
    Column() {
      this.sosButton(50)
      Text('紧急呼救')
        .fontSize('19vp')
        .fontWeight(FontWeight.Bold)
        .fontColor(K.WHITE)
        .margin({ top: 8 })
      Text('点一下通知家人')
        .fontSize('11vp')
        .fontWeight(FontWeight.Medium)
        .fontColor('rgba(255,255,255,0.92)')
        .maxLines(1)
    }
    .width('100%')
    .height('100%')
    .padding({ left: 14, right: 14 })
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  wideBody() {
    Row({ space: 16 }) {
      this.sosButton(58)
      Column({ space: 3 }) {
        Text('紧急呼救')
          .fontSize('26vp')
          .fontWeight(FontWeight.Bold)
          .fontColor(K.WHITE)
          .maxLines(1)
        Text('身体不舒服，点一下通知家人并拨号')
          .fontSize('13vp')
          .fontWeight(FontWeight.Medium)
          .fontColor('rgba(255,255,255,0.94)')
          .maxLines(1)
        Text(this.notifyText())
          .fontSize('11vp')
          .fontWeight(FontWeight.Medium)
          .fontColor('rgba(255,255,255,0.78)')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .padding({ left: 18, right: 18 })
    .alignItems(VerticalAlign.Center)
  }

  build() {
    GridRow({
      columns: 12,
      breakpoints: { value: ['200vp'], reference: BreakpointsReference.ComponentSize }
    }) {
      GridCol({ span: 12 }) {
        CardShell({
          kind: 'sos', onTap: (): void => {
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
