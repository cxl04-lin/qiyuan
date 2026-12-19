// 桌面卡片 · 健康速览(支持 2×4 / 2×2):最近一次血压(大数字 + 正常 / 偏高 + 最近几次的小趋势线)、心率、今日用药
//   宽卡(2×4):表头“健康速览 / 张奶奶 · 8:30 更新”;左边血压大数字 + 状态 + 趋势线;右边“心率”“今日用药”两小块
//   方卡(2×2):“健康速览”;血压大数字 + 状态 + 趋势线;底部一行心率和用药
// 点一下进 App 的健康页。趋势线来自快照里的 bpTrend(最近几次收缩压,旧数据没有这个字段就不画)
import { CardShell, CardSpark, CardTile, K, openApp, tx, vp } from '../CardKit';

const storageLocal = new LocalStorage();

@Entry(storageLocal)
@Component
struct WidgetHealth {
  @LocalStorageProp('elderName') elderName: string = '张奶奶';
  @LocalStorageProp('lastBp') lastBp: string = '--/--';
  @LocalStorageProp('bpAbnormal') bpAbnormal: boolean = false;
  @LocalStorageProp('bpTrend') bpTrend: number[] = [];
  @LocalStorageProp('lastHr') lastHr: number = 0;
  @LocalStorageProp('takenCount') takenCount: number = 0;
  @LocalStorageProp('totalCount') totalCount: number = 0;
  @LocalStorageProp('allTaken') allTaken: boolean = false;
  @LocalStorageProp('updatedAt') updatedAt: string = '';
  @State narrow: boolean = false;

  private hasBp(): boolean {
    return /^[0-9]+\/[0-9]+$/.test(tx(this.lastBp));
  }

  private sysText(): string {
    return this.hasBp() ? tx(this.lastBp).split('/')[0] : '--';
  }

  private diaText(): string {
    return this.hasBp() ? `/${tx(this.lastBp).split('/')[1]}` : '/--';
  }

  private hrText(): string {
    return this.lastHr > 0 ? `${this.lastHr}` : '--';
  }

  // 血压状态:一个词 + 同色的点
  private bpTag(): string {
    return this.hasBp() ? (this.bpAbnormal ? '偏高' : '正常') : '未测量';
  }

  private bpTagColor(): string {
    if (!this.hasBp()) {
      return K.MUTED;
    }
    return this.bpAbnormal ? K.WARN_TX : K.OK;
  }

  // 大数字的颜色:正常是血压蓝,偏高换成琥珀色
  private bpTextColor(): string {
    return this.bpAbnormal ? K.WARN_TX : K.BP_TX;
  }

  private hasMeds(): boolean {
    return this.totalCount > 0;
  }

  private medNote(): string {
    if (!this.hasMeds()) {
      return '未添加计划';
    }
    return this.allTaken ? '已全部服用' : `还有 ${this.totalCount - this.takenCount} 次`;
  }

  private medText(): string {
    return `${this.takenCount}/${this.totalCount}`;
  }

  // 最近几次收缩压(不足 2 个不画)
  private trend(): number[] {
    return Array.isArray(this.bpTrend) ? this.bpTrend : [];
  }

  private headSub(): string {
    const t: string = tx(this.updatedAt);
    return t.length > 0 ? `${tx(this.elderName)} · ${t} 更新` : tx(this.elderName);
  }

  private go(): void {
    openApp(this, 'health', '');
  }

  // ---------- 区块 ----------
  // 一个点 + 一个词
  @Builder
  statusRow() {
    Row({ space: 5 }) {
      Column()
        .width(6)
        .height(6)
        .borderRadius(999)
        .backgroundColor(this.bpTagColor())
      Text(this.bpTag())
        .fontSize(vp(12))
        .fontWeight(FontWeight.Bold)
        .fontColor(this.bpTagColor())
        .maxLines(1)
    }
    .alignItems(VerticalAlign.Center)
  }

  // 血压大数字:收缩压大、舒张压小一号、单位更小
  @Builder
  bpNumber(big: number, small: number) {
    Row() {
      Text(this.sysText())
        .fontSize(vp(big))
        .fontWeight(FontWeight.Bold)
        .fontColor(this.bpTextColor())
        .maxLines(1)
      Text(this.diaText())
        .fontSize(vp(small))
        .fontWeight(FontWeight.Bold)
        .fontColor(K.MUTED)
        .maxLines(1)
      if (!this.narrow) {
        Text('mmHg')
          .fontSize(vp(10))
          .fontWeight(FontWeight.Medium)
          .fontColor(K.MUTED)
          .margin({ left: 4, bottom: big === 0 ? 0 : 4 })
          .maxLines(1)
      }
    }
    .alignItems(VerticalAlign.Bottom)
  }

  // 宽卡右边的一小块:图标块 + 名称 / 数值和小字
  @Builder
  miniRow(icon: string, bg: string, fg: string, label: string, value: string, note: string) {
    Row({ space: 7 }) {
      CardTile({ icon: icon, bg: bg, fg: fg, d: 28 })
      Column() {
        Text(label)
          .fontSize(vp(10))
          .fontWeight(FontWeight.Medium)
          .fontColor(K.MUTED)
          .maxLines(1)
        Row() {
          Text(value)
            .fontSize(vp(17))
            .fontWeight(FontWeight.Bold)
            .fontColor(K.TEXT)
            .maxLines(1)
          Text(note)
            .fontSize(vp(10))
            .fontWeight(FontWeight.Medium)
            .fontColor(K.MUTED)
            .margin({ left: 2 })
            .maxLines(1)
        }
        .alignItems(VerticalAlign.Bottom)
      }
      .alignItems(HorizontalAlign.Start)
    }
    .alignItems(VerticalAlign.Center)
  }

  // 宽卡(2×4)
  @Builder
  wideBody() {
    Column() {
      Row({ space: 8 }) {
        CardTile({ icon: 'heart', bg: K.BP_T, fg: K.BP, d: 30 })
        Column({ space: 1 }) {
          Text('健康速览')
            .fontSize(vp(15))
            .fontWeight(FontWeight.Bold)
            .fontColor(K.TEXT)
            .maxLines(1)
          Text(this.headSub())
            .fontSize(vp(11))
            .fontWeight(FontWeight.Medium)
            .fontColor(K.MUTED)
            .maxLines(1)
        }
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row() {
        // 左边:血压
        Column({ space: 1 }) {
          Text('最近血压')
            .fontSize(vp(11))
            .fontWeight(FontWeight.Medium)
            .fontColor(K.MUTED)
            .maxLines(1)
          this.bpNumber(30, 17)
          this.statusRow()
          if (this.trend().length >= 2) {
            CardSpark({ vals: this.trend(), w: 118, h: 24 })
              .margin({ top: 3 })
          }
        }
        .alignItems(HorizontalAlign.Start)
        .flexShrink(1)

        Blank()
          .width(10)

        // 右边:心率、今日用药
        Column({ space: 7 }) {
          this.miniRow('activity', K.HEART_T, K.HEART_TX, '脉率', this.hrText(), '次/分')
          this.miniRow('pill', K.MED_T, K.MED_TX, '今日用药', this.medText(), this.medNote())
        }
        .alignItems(HorizontalAlign.Start)
        .flexShrink(0)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .padding({ left: 16, right: 16, top: 14, bottom: 14 })
  }

  // 方卡(2×2)
  @Builder
  narrowBody() {
    Column() {
      Row({ space: 7 }) {
        CardTile({ icon: 'heart', bg: K.BP_T, fg: K.BP, d: 26 })
        Text('健康速览')
          .fontSize(vp(14))
          .fontWeight(FontWeight.Bold)
          .fontColor(K.TEXT)
          .maxLines(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Column({ space: 1 }) {
        Text('最近血压')
          .fontSize(vp(10))
          .fontWeight(FontWeight.Medium)
          .fontColor(K.MUTED)
          .maxLines(1)
        this.bpNumber(28, 15)
        this.statusRow()
        if (this.trend().length >= 2) {
          CardSpark({ vals: this.trend(), w: 130, h: 22 })
            .margin({ top: 2 })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')

      Row() {
        Text('脉率 ')
          .fontSize(vp(11))
          .fontWeight(FontWeight.Medium)
          .fontColor(K.MUTED)
        Text(this.hrText())
          .fontSize(vp(13))
          .fontWeight(FontWeight.Bold)
          .fontColor(K.TEXT)
        Blank()
        Text('用药 ')
          .fontSize(vp(11))
          .fontWeight(FontWeight.Medium)
          .fontColor(K.MUTED)
        Text(this.medText())
          .fontSize(vp(13))
          .fontWeight(FontWeight.Bold)
          .fontColor(K.TEXT)
      }
      .width('100%')
      .alignItems(VerticalAlign.Bottom)
    }
    .width('100%')
    .height('100%')
    .padding({ left: 14, right: 14, top: 13, bottom: 13 })
    .justifyContent(FlexAlign.SpaceBetween)
  }

  build() {
    GridRow({
      columns: 12,
      breakpoints: { value: ['200vp'], reference: BreakpointsReference.ComponentSize }
    }) {
      GridCol({ span: 12 }) {
        CardShell({
          kind: 'health', onTap: (): void => {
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
