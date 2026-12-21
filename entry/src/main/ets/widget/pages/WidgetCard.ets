// 桌面卡片 · 用药打卡(支持 2×4 / 2×2)
//   宽卡(2×4):表头是伙伴形象 +“用药打卡 / 张奶奶”;中间“现在该吃 · 午 12:00”+ 大字药名 + 剂量小标签,右边一圈进度环;
//   底部一排胶囊:只有「已吃药」是实心用药绿(还没到点时换成浅底的「提前吃药」),「提醒吃药」浅灰,「紧急联系」浅红(进 App 的"我的"打紧急联系人)
//   方卡(2×2):“用药打卡” + 右上角两个圆钮(提醒 / 紧急联系);药名;底部「已吃药」和已服次数
//   三种状态:现在该吃(进度环 + 实心「已吃药」)/ 都吃完了(进度环变绿色对勾徽章,「今日已完成」浅绿)/ 还没有计划(加号 + 实心「添加药品」)
// 点「已吃药」会进 App 真实打卡(和用药页点「已吃药」同一份数据,家人端同步一致)
import { CardBuddy, CardCircle, CardPill, CardRing, CardShell, K, openApp, tx, vp } from '../CardKit';

const storageLocal = new LocalStorage();

@Entry(storageLocal)
@Component
struct WidgetCard {
  @LocalStorageProp('elderName') elderName: string = '张奶奶';
  @LocalStorageProp('dueMedName') dueMedName: string = '缬沙坦 80mg';
  @LocalStorageProp('dueMedTime') dueMedTime: string = '当前该吃 · 午 12:00';
  @LocalStorageProp('takenCount') takenCount: number = 1;
  @LocalStorageProp('totalCount') totalCount: number = 3;
  @LocalStorageProp('allTaken') allTaken: boolean = false;
  @LocalStorageProp('dueNow') dueNow: boolean = true;   // 现在这一顿到点了没有(旧版本存下的快照没有这个字段,按到点算)
  @State narrow: boolean = false;   // 窄卡片(2×2 版式);由 GridRow 断点在首次布局时确定

  // ---------- 文案 ----------
  private hasPlan(): boolean {
    return tx(this.dueMedName) !== '暂未添加用药计划';
  }

  // "缬沙坦胶囊 80mg" → ["缬沙坦胶囊", "80mg"]:药名和剂量写在一个字符串里,最后一段像剂量就拆开
  private medParts(): string[] {
    const raw: string = tx(this.dueMedName);
    const idx: number = raw.lastIndexOf(' ');
    if (idx < 0) {
      return [raw, ''];
    }
    const head: string = raw.substring(0, idx);
    const tail: string = raw.substring(idx + 1);
    if (tail === '-') {
      return [head, ''];
    }
    const isDose: boolean = /^[0-9][0-9.,]*(mg|g|ml|μg|ug|片|粒|袋|支|丸|滴|单位|iu)?$/i.test(tail);
    return isDose ? [head, tail] : [raw, ''];
  }

  private medTitle(): string {
    if (this.allTaken) {
      return '药都吃完啦，真棒';
    }
    return this.hasPlan() ? this.medParts()[0] : '还没有用药计划';
  }

  private doseText(): string {
    return (this.allTaken || !this.hasPlan()) ? '' : this.medParts()[1];
  }

  // “现在该吃 · 午 12:00”
  private whenText(): string {
    return tx(this.dueMedTime).replace('当前该吃', '现在该吃');
  }

  private subText(): string {
    if (this.allTaken) {
      return '今天的药都吃完了';
    }
    return this.hasPlan() ? this.whenText() : '拍一下药盒，自动添加';
  }

  // 方卡上的小字
  private sqSubText(): string {
    if (this.allTaken) {
      return '真棒，明天继续';
    }
    return this.hasPlan() ? this.whenText() : '拍一下药盒就能添加';
  }

  private sqTitle(): string {
    if (this.allTaken) {
      return '药都吃完啦';
    }
    return this.medTitle();
  }

  // 方卡右下角的已服次数。都吃完了就不显示:标题已经写了“药都吃完啦”,而且那时按钮换成更宽的「今日已完成」,再摆它会顶出右边框
  private countText(): string {
    return (this.hasPlan() && !this.allTaken) ? `已服 ${this.takenCount}/${this.totalCount}` : '';
  }

  private pct(): number {
    if (!(this.totalCount > 0)) {
      return 0;
    }
    return Math.min(1, this.takenCount / this.totalCount);
  }

  private ringMode(): string {
    if (this.allTaken) {
      return 'check';
    }
    return this.hasPlan() ? 'text' : 'plus';
  }

  // ---------- 动作 ----------
  private openMed(): void {
    openApp(this, 'med', '');
  }

  private takeMed(): void {
    if (this.allTaken) {
      this.openMed();
      return;
    }
    openApp(this, 'med', this.hasPlan() ? 'takeMed' : '');
  }

  private remind(): void {
    openApp(this, 'med', 'medRemind');
  }

  // 卡上这颗小钮不直接发起呼救(小按钮容易误点,一误点家人就收到紧急告警):打开 App 的"我的",那里有紧急联系人可以打。
  // 真正一键呼救在另一张「紧急呼救」卡上。App 底栏的红钮 2026-12-18 去掉了,原来这里是"打开 App 停在首页、再按红钮"
  private sos(): void {
    openApp(this, 'settings', '');
  }

  // ---------- 区块 ----------
  // 剂量小标签(品牌浅底)
  @Builder
  doseChip(text: string) {
    Text(text)
      .fontSize(vp(11))
      .fontWeight(FontWeight.Bold)
      .fontColor(K.PRIMARY_DK)
      .backgroundColor(K.TINT)
      .borderRadius(8)
      .padding({ left: 7, right: 7, top: 3, bottom: 3 })
      .maxLines(1)
      .flexShrink(0)
  }

  // 宽卡底部那排胶囊里的第一个(随状态变:已吃药 / 今日已完成 / 添加药品)
  @Builder
  leadPill() {
    if (this.allTaken) {
      CardPill({
        label: '今日已完成', icon: 'check', kind: 'medsoft', onTap: (): void => {
          this.openMed();
        }
      })
    } else if (this.hasPlan() && !this.dueNow) {
      // 还没到服药时间:和 App 首页一样换成浅底的"提前吃药",免得顺手一点就记成了"吃过"
      CardPill({
        label: '提前吃药', icon: 'check', kind: 'medsoft', onTap: (): void => {
          this.takeMed();
        }
      })
    } else if (this.hasPlan()) {
      CardPill({
        label: '已吃药', icon: 'check', kind: 'med', onTap: (): void => {
          this.takeMed();
        }
      })
    } else {
      CardPill({
        label: '添加药品', icon: 'plus', kind: 'brand', onTap: (): void => {
          this.openMed();
        }
      })
    }
  }

  // 宽卡(2×4)。
  // 三行各给固定高度,行与行之间用 Blank 弹性留白:卡片矮一点只是留白变小,不会再把底部那排按钮压到边框上。
  // (原来靠 SpaceBetween 撑开;但鸿蒙的文字行高比网页设计稿的大,三行的自然高度加起来已经超过卡片的可用高度)
  @Builder
  wideBody() {
    Column() {
      // 表头:伙伴形象 + 标题 + 老人称呼
      Row({ space: 8 }) {
        CardBuddy({ d: 32 })
        Column({ space: 1 }) {
          Text('用药打卡')
            .fontSize(vp(15))
            .fontWeight(FontWeight.Bold)
            .fontColor(K.TEXT)
            .maxLines(1)
          Text(tx(this.elderName))
            .fontSize(vp(11))
            .fontWeight(FontWeight.Medium)
            .fontColor(K.MUTED)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .height(34)
      .alignItems(VerticalAlign.Center)

      Blank()

      // 中间:什么时候吃 + 药名 + 剂量;右边进度环
      Row() {
        Column({ space: 2 }) {
          Text(this.subText())
            .fontSize(vp(11))
            .fontWeight(FontWeight.Medium)
            .fontColor(K.MUTED)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Row() {
            Text(this.medTitle())
              .fontSize(vp(24))
              .minFontSize(16)
              .maxFontSize(24)
              .fontWeight(FontWeight.Bold)
              .fontColor(K.TEXT)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .flexShrink(1)
            if (this.doseText().length > 0) {
              Blank()
                .width(8)
              this.doseChip(this.doseText())
            }
          }
          .alignItems(VerticalAlign.Center)
          .width('100%')
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        CardRing({ d: 50, pct: this.pct(), mode: this.ringMode(), label: `${this.takenCount}/${this.totalCount}` })
          .margin({ left: 8 })
      }
      .width('100%')
      .height(50)
      .alignItems(VerticalAlign.Center)

      Blank()

      // 底部一排胶囊
      Row({ space: 8 }) {
        this.leadPill()
        CardPill({
          label: '提醒吃药', icon: 'bell', kind: 'gray', onTap: (): void => {
            this.remind();
          }
        })
        CardPill({
          label: '紧急联系', icon: 'phone', kind: 'red', onTap: (): void => {
            this.sos();
          }
        })
      }
      .width('100%')
      .height(32)
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height('100%')
    .padding({ left: 16, right: 16, top: 12, bottom: 12 })
  }

  // 方卡(2×2)。同样是固定高度的行 + 弹性留白;宽度不够时先缩按钮里的字、再缩已服次数,不会顶出边框
  @Builder
  narrowBody() {
    Column() {
      // 标题 + 右上角两个圆钮
      Row() {
        Text('用药打卡')
          .fontSize(vp(14))
          .fontWeight(FontWeight.Bold)
          .fontColor(K.TEXT)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Row({ space: 6 }) {
          CardCircle({
            icon: 'bell', kind: 'blue', d: 26, onTap: (): void => {
              this.remind();
            }
          })
          CardCircle({
            icon: 'phone', kind: 'red', d: 26, onTap: (): void => {
              this.sos();
            }
          })
        }
        .flexShrink(0)
      }
      .width('100%')
      .height(26)
      .alignItems(VerticalAlign.Center)

      Blank()

      // 什么时候吃 + 药名
      Column({ space: 2 }) {
        Text(this.sqSubText())
          .fontSize(vp(10))
          .fontWeight(FontWeight.Medium)
          .fontColor(K.MUTED)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Text(this.sqTitle())
          .fontSize(vp(17))
          .minFontSize(13)
          .maxFontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor(K.TEXT)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')

      Blank()

      // 底部:主按钮 + 已服次数
      Row() {
        this.leadPill()
        Blank()
        if (this.countText().length > 0) {
          Text(this.countText())
            .fontSize(vp(11))
            .minFontSize(8)
            .maxFontSize(11)
            .fontWeight(FontWeight.Bold)
            .fontColor(K.MUTED)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .flexShrink(1)
            .margin({ left: 6 })
        }
      }
      .width('100%')
      .height(32)
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height('100%')
    .padding({ left: 14, right: 14, top: 12, bottom: 12 })
  }

  build() {
    GridRow({
      columns: 12,
      breakpoints: { value: ['200vp'], reference: BreakpointsReference.ComponentSize }
    }) {
      GridCol({ span: 12 }) {
        CardShell({
          kind: 'med', onTap: (): void => {
            this.openMed();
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
