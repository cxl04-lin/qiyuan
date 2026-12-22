// 桌面卡片 · 亲情呼叫(支持 2×4 / 2×2):首位紧急联系人 + 一颗「拨打电话」
//   宽卡(2×4):表头“亲情呼叫 / 紧急联系人”;下面姓氏头像、称呼和号码,右边品牌蓝的胶囊按钮
//   方卡(2×2):“亲情呼叫”;头像 + 称呼和号码;底部一颗通栏的胶囊按钮
// 点一下进 App 直接拨号(联系人没填号码时进设置页去填)
import { CardAvatar, CardPill, CardShell, CardTile, K, openApp, tx, vp } from '../CardKit';

const storageLocal = new LocalStorage();

@Entry(storageLocal)
@Component
struct WidgetCall {
  @LocalStorageProp('contactName') contactName: string = '';
  @LocalStorageProp('contactInitial') contactInitial: string = '';
  @LocalStorageProp('contactPhone') contactPhone: string = '';
  @LocalStorageProp('contactReady') contactReady: boolean = false;
  @State narrow: boolean = false;

  private nameText(): string {
    const n: string = tx(this.contactName);
    return n.length > 0 ? n : '还没有联系人';
  }

  // 号码显示:没填可拨打的号码时提示一句
  private phoneText(): string {
    if (!this.contactReady) {
      return '未填写号码';
    }
    const p: string = tx(this.contactPhone);
    return p.length > 0 ? p : '';
  }

  private initialText(): string {
    const ini: string = tx(this.contactInitial);
    return ini.length > 0 ? ini : this.nameText().substring(0, 1);
  }

  private go(): void {
    openApp(this, this.contactReady ? 'home' : 'settings', this.contactReady ? 'callPrimary' : '');
  }

  // 称呼和号码(nameSize / phoneSize:宽卡大字、窄卡小字);号码还没填时用提醒色,和页面里联系人行一样
  @Builder
  whoLines(nameSize: number, phoneSize: number) {
    Column() {
      Text(this.nameText())
        .fontSize(vp(nameSize))
        .minFontSize(nameSize * 0.72)
        .maxFontSize(nameSize)
        .fontWeight(FontWeight.Bold)
        .fontColor(K.TEXT)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Text(this.phoneText())
        .fontSize(vp(phoneSize))
        .fontWeight(FontWeight.Medium)
        .fontColor(this.contactReady ? K.MUTED : K.WARN_TX)
        .maxLines(1)
    }
    .alignItems(HorizontalAlign.Start)
  }

  // 表头的图标块 + 标题(宽卡还带一行说明);d = 图标块边长
  @Builder
  head(d: number, withSub: boolean) {
    Row({ space: 8 }) {
      CardTile({ icon: 'users', bg: K.TINT, fg: K.PRIMARY, d: d })
      if (withSub) {
        Column({ space: 1 }) {
          Text('亲情呼叫')
            .fontSize(vp(15))
            .fontWeight(FontWeight.Bold)
            .fontColor(K.TEXT)
            .maxLines(1)
          Text('紧急联系人')
            .fontSize(vp(11))
            .fontWeight(FontWeight.Medium)
            .fontColor(K.MUTED)
            .maxLines(1)
        }
        .alignItems(HorizontalAlign.Start)
      } else {
        Text('亲情呼叫')
          .fontSize(vp(14))
          .fontWeight(FontWeight.Bold)
          .fontColor(K.TEXT)
          .maxLines(1)
      }
    }
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  narrowBody() {
    Column() {
      this.head(26, false)

      Row({ space: 9 }) {
        CardAvatar({ initial: this.initialText(), d: 42 })
        Column() {
          this.whoLines(15, 10)
        }
        .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      CardPill({
        label: this.contactReady ? '拨打电话' : '去设置',
        icon: this.contactReady ? 'phone' : 'plus',
        kind: 'brand', h: 34, fs: 13, padX: 10, onTap: (): void => {
          this.go();
        }
      })
        .width('100%')
    }
    .width('100%')
    .height('100%')
    .padding({ left: 14, right: 14, top: 13, bottom: 13 })
    .justifyContent(FlexAlign.SpaceBetween)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  wideBody() {
    Column() {
      this.head(30, true)

      Row({ space: 12 }) {
        CardAvatar({ initial: this.initialText(), d: 50 })
        Column() {
          this.whoLines(20, 12)
        }
        .layoutWeight(1)
        CardPill({
          label: this.contactReady ? '拨打电话' : '去设置',
          icon: this.contactReady ? 'phone' : 'plus',
          kind: 'brand', h: 42, fs: 14, padX: 16, onTap: (): void => {
            this.go();
          }
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height('100%')
    .padding({ left: 16, right: 16, top: 14, bottom: 14 })
    .justifyContent(FlexAlign.SpaceBetween)
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    GridRow({
      columns: 12,
      breakpoints: { value: ['200vp'], reference: BreakpointsReference.ComponentSize }
    }) {
      GridCol({ span: 12 }) {
        CardShell({
          kind: 'call', onTap: (): void => {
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
