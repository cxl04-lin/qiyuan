// 大屏版式的共用组件:平板 / 电脑(窗口 ≥ 600vp)上的左侧边栏、页头、一排数据卡、带标题的面板、左右分栏。
// 手机竖屏(< 600vp)不用这里的东西,还是手机版式(底部胶囊栏 + 单栏卡片)。
// 尺寸一律用 fx / sr 取:电脑上倍数是 1(紧凑),平板上最多放大到 1.2(见 FitScale)。
// 宽窄切换靠组件自己订阅的 fitAreaW(FitFrame 量到页面尺寸后写进 AppStorage):窗口拖宽、拖窄、旋转时自动重排。
//   lg(≥ 840vp,平板横屏 / 电脑):边栏带字,数据卡一行 4 张,左右分栏并排
//   md(600 ~ 839vp,折叠屏展开 / 平板竖屏):边栏只有图标,数据卡 2×2,左右分栏改成上下
// 把页面里的 @Builder 传给这些组件的槽(content / right / left / moreView)时,要包一层箭头函数:content: (): void => { this.某某(); }。
// 直接写 content: this.某某 编译能过,但运行时里面的 this 不是这个页面(2026-12-18 在电脑模拟器上:一点进首页就
// "undefined is not callable" 崩掉),所以这里统一用箭头函数
import { RectShape, router } from '@kit.ArkUI';
import { C, fx, gBrand, shCard, shNone, shSm, sr } from './Theme';
import { Fit } from './FitScale';
import { Ic } from './Ui';
import { Avatar, Tile } from './Kit';

// 侧边导航的一项
export interface NavItem {
  icon: string;     // 图标名(见 common/Ui 的 Icons)
  label: string;
}

// 一张数据卡上的内容(用 sv() 写省事)
export interface StatVal {
  label: string;    // 卡片名
  value: string;    // 大数字
  unit: string;     // 大数字后面的小字(次 / mmHg),没有就传 ''
  note: string;     // 最下面一行小字(前面一个小圆点),没有就传 ''
  tone: string;     // 数值的颜色:'' 中性 / brand / med / bp / heart / warn / ok / sos
  icon: string;     // 卡片名前面的图标('' = 不放)
}

export function sv(label: string, value: string, unit: string = '', note: string = '', tone: string = '',
  icon: string = ''): StatVal {
  return { label: label, value: value, unit: unit, note: note, tone: tone, icon: icon };
}

// 指标色 → 文字色
export function toneColor(tone: string): ResourceColor {
  if (tone === 'brand') {
    return C.PRIMARY_DK;
  }
  if (tone === 'med') {
    return C.MED_TX;
  }
  if (tone === 'bp') {
    return C.BP_TX;
  }
  if (tone === 'heart') {
    return C.HEART_TX;
  }
  if (tone === 'warn') {
    return C.ORANGE_TX;
  }
  if (tone === 'ok') {
    return C.OK;
  }
  if (tone === 'sos') {
    return C.SOS_TX;
  }
  return C.TEXT;
}

// ---------- 左侧边栏 ----------
// 顶部品牌块,中间是导航项(选中的一块是品牌蓝实心、白字),底部是头像。
// (2026-12-18 以前老人端在头像上面还有红色的"紧急呼叫",用户要求去掉紧急呼救钮,底栏和这一栏都只剩页签)
// 导航项由主界面给(items),页签增减只要改主界面的那一处
@Component
export struct SideNav {
  @Prop items: NavItem[] = [];
  @Prop current: number = 0;        // 选中的是第几项
  @Prop role: string = 'elder';     // elder / family
  @Prop name: string = '';          // 底部头像旁边的名字
  onPick: (idx: number) => void = (idx: number): void => {
  };
  // 导航项下面、底部头像上面再放的一块(比如茶类页在这里放一组茶类,2026-12-21 凌晨用户说"旁边一定要留白吗")。
  // 只在宽屏(带文字的那一版侧栏)显示;窄一档的侧栏只有图标,放不下
  @BuilderParam extra: () => void = this.none;
  @StorageLink('fitAreaW') areaW: number = 0;

  @Builder
  none() {
  }

  private lg(): boolean {
    return Fit.isLg(this.areaW);
  }

  private on(idx: number): boolean {
    return this.current === idx;
  }

  private itemBg(idx: number): LinearGradientOptions {
    if (this.on(idx)) {
      return gBrand();
    }
    return { angle: 135, colors: [['rgba(0,0,0,0)', 0], ['rgba(0,0,0,0)', 1]] };
  }

  private itemSh(idx: number): ShadowOptions {
    return this.on(idx) ? { radius: fx(14), color: 'rgba(18,150,128,0.26)', offsetY: fx(5) } : shNone();
  }

  // 品牌标:和桌面图标同一个样子(青绿底 + 白茶杯;2026-12-18 主体转到养生时一起换的,原来是蓝底盾牌)。
  // 应用里别处的蓝色主色不动。换回盾牌:图标用 node icon/export.cjs A,这里改回 shield + gBrand()
  @Builder
  brandMark() {
    Row() {
      Ic({ name: 'cup', sz: fx(22), color: C.WHITE, sw: 2.2 })
    }
    .width(fx(38))
    .height(fx(38))
    .justifyContent(FlexAlign.Center)
    .borderRadius(fx(12))
    .linearGradient({ angle: 135, colors: [['#4FD6A3', 0], ['#12A486', 0.52], ['#0A6A62', 1]] })
    .shadow({ radius: fx(12), color: 'rgba(10,106,98,0.28)', offsetY: fx(4) })
  }

  @Builder
  item(it: NavItem, idx: number) {
    if (this.lg()) {
      Row({ space: fx(10) }) {
        Ic({ name: it.icon, sz: fx(21), color: this.on(idx) ? C.WHITE : C.MUTED, sw: 2.2 })
        Text(it.label)
          .fontSize(sr(16, 15))
          .fontWeight(FontWeight.Bold)
          .fontColor(this.on(idx) ? C.WHITE : C.MUTED)
          .maxLines(1)
      }
      .width('100%')
      .height(fx(44))
      .padding({ left: fx(12) })
      .alignItems(VerticalAlign.Center)
      .borderRadius(fx(14))
      .linearGradient(this.itemBg(idx))
      .shadow(this.itemSh(idx))
      .onClick(() => {
        this.onPick(idx);
      })
    } else {
      Column({ space: fx(3) }) {
        Ic({ name: it.icon, sz: fx(22), color: this.on(idx) ? C.WHITE : C.MUTED, sw: 2.2 })
        Text(it.label)
          .fontSize(sr(12, 11))
          .fontWeight(FontWeight.Bold)
          .fontColor(this.on(idx) ? C.WHITE : C.MUTED)
          .maxLines(1)
      }
      .width('100%')
      .height(fx(54))
      .justifyContent(FlexAlign.Center)
      .borderRadius(fx(14))
      .linearGradient(this.itemBg(idx))
      .shadow(this.itemSh(idx))
      .onClick(() => {
        this.onPick(idx);
      })
    }
  }

  @Builder
  foot() {
    Row({ space: fx(10) }) {
      Avatar({
        text: this.name.length > 0 ? this.name.substring(0, 1) : (this.role === 'elder' ? '长' : '家'),
        d: 36
      })
      if (this.lg()) {
        Column({ space: fx(1) }) {
          Text(this.name.length > 0 ? this.name : (this.role === 'elder' ? '长辈' : '家人'))
            .fontSize(sr(15, 14))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.TEXT)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.role === 'elder' ? '长辈端' : '家人端')
            .fontSize(fx(12))
            .fontColor(C.MUTED)
            .maxLines(1)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
    }
    .width('100%')
    .padding({ left: fx(6) })
    .alignItems(VerticalAlign.Center)
  }

  build() {
    Column() {
      if (this.lg()) {
        Row({ space: fx(10) }) {
          this.brandMark()
          Column({ space: fx(1) }) {
            Text('颐养四季')
              .fontSize(sr(17, 16))
              .fontWeight(FontWeight.Bold)
              .fontColor(C.TEXT)
              .maxLines(1)
            Text(this.role === 'elder' ? '长辈端' : '家人端')
              .fontSize(fx(12))
              .fontColor(C.MUTED)
              .maxLines(1)
          }
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .padding({ left: fx(6), right: fx(6), top: fx(4), bottom: fx(14) })
        .alignItems(VerticalAlign.Center)
      } else {
        Column() {
          this.brandMark()
        }
        .width('100%')
        .padding({ top: fx(4), bottom: fx(14) })
      }

      Column({ space: fx(4) }) {
        ForEach(this.items, (it: NavItem, idx: number) => {
          this.item(it, idx)
        }, (it: NavItem, idx: number) => `${idx}-${it.icon}-${it.label}`)
      }
      .width('100%')

      if (this.lg()) {
        this.extra()
      }

      Blank()

      this.foot()
    }
    .width(this.lg() ? fx(188) : fx(88))
    .height('100%')
    .padding({ left: fx(10), right: fx(10), top: fx(14), bottom: fx(16) })
    .backgroundColor(C.CARD)
    .border({ width: { right: 0.8 }, color: { right: C.LINE } })
  }
}

// ---------- 页头 ----------
// 左边标题 + 副标题(可以带头像),右边是页面自己放的东西:状态、快捷入口。
// 标题可以点(caret = 标题后面带一个小箭头;onTitle = 点了做什么),比如家人端在这里切换查看哪位老人
@Component
export struct DashHead {
  @Prop title: string = '';
  @Prop sub: string = '';
  @Prop avatar: string = '';        // 头像里的一个字('' = 不放头像)
  @Prop caret: boolean = false;     // 标题后面带一个小箭头(能点的意思)
  @BuilderParam right: () => void = this.none;
  onTitle: () => void = (): void => {
  };

  @Builder
  none() {
  }

  build() {
    Row({ space: fx(14) }) {
      if (this.avatar.length > 0) {
        Avatar({ text: this.avatar, kind: 'brand', d: 52 })
      }
      Column({ space: fx(3) }) {
        Row({ space: fx(6) }) {
          Text(this.title)
            .fontSize(sr(28, 26))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.TEXT)
            .maxLines(1)
          if (this.caret) {
            Ic({ name: 'down', sz: sr(18, 17), color: C.MUTED, sw: 2.4 })
              .margin({ top: fx(6) })
          }
        }
        .alignItems(VerticalAlign.Center)
        if (this.sub.length > 0) {
          Text(this.sub)
            .fontSize(sr(15, 14))
            .fontColor(C.MUTED)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      .onClick(() => {
        this.onTitle();
      })
      this.right()
    }
    .width('100%')
    .padding({ left: fx(24), right: fx(24), top: fx(20), bottom: fx(14) })
    .alignItems(VerticalAlign.Center)
  }
}

// ---------- 页面骨架:页头 + 能滚动的内容区 ----------
// 内容区最宽 1480(再宽的窗口两边留白),里面的东西上下间隔 16;每页只管往 content 里放东西
// (content / right 用"this.某某个 builder"的名字传进来,不用尾随闭包:这里有两个槽,尾随闭包说不清给谁)
@Component
export struct DashPage {
  @Prop title: string = '';
  @Prop sub: string = '';
  @Prop avatar: string = '';
  @Prop caret: boolean = false;
  @BuilderParam right: () => void = this.none;
  @BuilderParam content: () => void = this.none;
  onTitle: () => void = (): void => {
  };

  @Builder
  none() {
  }

  build() {
    Row() {
      Column() {
        // 把页头右边那一槽转给 DashHead:要再包一层箭头函数,直接写 this.right 编译器不认(提示只能用 @Builder 初始化)
        DashHead({
          title: this.title, sub: this.sub, avatar: this.avatar, caret: this.caret, right: (): void => {
            this.right();
          },
          onTitle: (): void => {
            this.onTitle();
          }
        })

        Scroll() {
          Column({ space: fx(16) }) {
            this.content()
          }
          .width('100%')
          .padding({ left: fx(22), right: fx(22), top: fx(2), bottom: fx(30) })
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .align(Alignment.Top)
      }
      .width('100%')
      .constraintSize({ maxWidth: fx(1480) })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor(C.BG)
  }
}

// ---------- 页头右边的快捷入口:白底描边的小胶囊 ----------
@Component
export struct QPill {
  @Prop label: string = '';
  @Prop icon: string = '';
  onTap: () => void = (): void => {
  };

  build() {
    Row({ space: fx(6) }) {
      if (this.icon.length > 0) {
        Ic({ name: this.icon, sz: sr(17, 16), color: C.PRIMARY_DK, sw: 2.2 })
      }
      Text(this.label)
        .fontSize(sr(14, 13))
        .fontWeight(FontWeight.Bold)
        .fontColor(C.PRIMARY_DK)
        .maxLines(1)
    }
    .height(fx(38))
    .padding({ left: sr(15, 14), right: sr(15, 14) })
    .alignItems(VerticalAlign.Center)
    .borderRadius(999)
    .backgroundColor(C.CARD)
    .border({ width: 1, color: C.LINE })
    .shadow(shSm())
    .flexShrink(0)
    .onClick(() => {
      this.onTap();
    })
  }
}

// ---------- 数据卡 ----------
@Component
export struct StatCard {
  @Prop val: StatVal = sv('', '');
  onTap: () => void = (): void => {
  };

  private dot(): ResourceColor {
    if (this.val.tone === 'ok') {
      return C.OK;
    }
    return this.val.tone === 'warn' ? C.WARN_BAR : C.DOT_OFF;
  }

  build() {
    Column() {
      Row({ space: fx(8) }) {
        if (this.val.icon.length > 0) {
          Row() {
            Ic({
              name: this.val.icon,
              sz: fx(15),
              color: this.val.tone.length === 0 ? C.PRIMARY : toneColor(this.val.tone),
              sw: 2.2
            })
          }
          .width(fx(26))
          .height(fx(26))
          .justifyContent(FlexAlign.Center)
          .borderRadius(fx(8))
          .backgroundColor(C.RAISED)
        }
        Text(this.val.label)
          .fontSize(sr(14, 13))
          .fontWeight(FontWeight.Medium)
          .fontColor(C.MUTED)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(VerticalAlign.Center)

      Row({ space: fx(4) }) {
        Text(this.val.value)
          .fontSize(sr(38, 34))
          .fontWeight(FontWeight.Bold)
          .fontColor(toneColor(this.val.tone))
          .maxLines(1)
        if (this.val.unit.length > 0) {
          Text(this.val.unit)
            .fontSize(sr(14, 13))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.MUTED)
            .maxLines(1)
            .margin({ bottom: fx(7) })
        }
      }
      .alignItems(VerticalAlign.Bottom)
      .margin({ top: fx(10) })

      if (this.val.note.length > 0) {
        Row({ space: fx(6) }) {
          Column()
            .width(fx(6))
            .height(fx(6))
            .borderRadius(999)
            .backgroundColor(this.dot())
          Text(this.val.note)
            .fontSize(sr(13, 12))
            .fontColor(C.MUTED)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(VerticalAlign.Center)
        .margin({ top: fx(8) })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(fx(18))
    .borderRadius(fx(22))
    .backgroundColor(C.CARD)
    .shadow(shCard())
    .constraintSize({ maxWidth: fx(380) })
    .onClick(() => {
      this.onTap();
    })
  }
}

// 一排数据卡:lg 一行最多 4 张,md 排成 2×2。不足时靠左放,不把卡片拉宽
@Component
export struct StatRow {
  @Prop vals: StatVal[] = [];
  onTap: (idx: number) => void = (idx: number): void => {
  };
  @StorageLink('fitAreaW') areaW: number = 0;

  @Builder
  chunk(from: number, n: number) {
    ForEach(this.vals.slice(from, from + n), (v: StatVal, i: number) => {
      StatCard({
        val: v, onTap: () => {
          this.onTap(from + i);
        }
      })
        .layoutWeight(1)
    }, (v: StatVal, i: number) => `${from + i}-${v.label}-${v.value}-${v.unit}-${v.note}-${v.tone}-${v.icon}`)
  }

  build() {
    Column({ space: fx(14) }) {
      if (Fit.isLg(this.areaW) || this.vals.length <= 2) {
        Row({ space: fx(14) }) {
          this.chunk(0, 4)
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
      } else {
        Row({ space: fx(14) }) {
          this.chunk(0, 2)
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)

        Row({ space: fx(14) }) {
          this.chunk(2, 2)
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
      }
    }
    .width('100%')
  }
}

// ---------- 面板:白卡 + 标题行(右上可以带一个"全部 ›")+ 内容 ----------
// pad = 内容四周的内边距;里面放列表行(RowItem)时传 0,自己给列表套一层左右 18 的内边距
@Component
export struct DashPanel {
  @Prop title: string = '';
  @Prop sub: string = '';
  @Prop more: string = '';          // 右上的文字链接(如"全部"),'' = 不放
  @Prop pad: number = 18;
  @BuilderParam moreView: () => void = this.none;   // 右上自己放的东西(优先于 more)
  @BuilderParam content: () => void = this.none;
  onMore: () => void = (): void => {
  };

  @Builder
  none() {
  }

  build() {
    Column() {
      Row({ space: fx(8) }) {
        Column({ space: fx(2) }) {
          Text(this.title)
            .fontSize(sr(19, 17))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.TEXT)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.sub.length > 0) {
            Text(this.sub)
              .fontSize(sr(13, 12))
              .fontColor(C.MUTED)
              .maxLines(1)
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        if (this.more.length > 0) {
          Row({ space: fx(2) }) {
            Text(this.more)
              .fontSize(sr(14, 13))
              .fontWeight(FontWeight.Bold)
              .fontColor(C.PRIMARY_DK)
              .maxLines(1)
            Ic({ name: 'right', sz: sr(16, 15), color: C.PRIMARY_DK, sw: 2.4 })
          }
          .alignItems(VerticalAlign.Center)
          .padding({ left: fx(6), top: fx(6), bottom: fx(6) })
          .flexShrink(0)
          .onClick(() => {
            this.onMore();
          })
        }
        this.moreView()
      }
      .width('100%')
      .padding({ left: fx(18), right: this.pad > 0 ? fx(18) : fx(12), top: fx(18), bottom: fx(10) })
      .alignItems(VerticalAlign.Center)

      Column() {
        this.content()
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: fx(this.pad), right: fx(this.pad), bottom: fx(this.pad) })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .borderRadius(fx(22))
    .backgroundColor(C.CARD)
    .shadow(shCard())
    .clip(true)
  }
}

// 面板里的列表要套的一层:和标题对齐的左右内边距
@Component
export struct PadList {
  @BuilderParam content: () => void = this.none;

  @Builder
  none() {
  }

  build() {
    Column() {
      this.content()
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: fx(18), right: fx(18), top: fx(2), bottom: fx(6) })
  }
}

// 面板里的一句说明(没有内容时写"还没有…")
@Component
export struct Note {
  @Prop text: string = '';

  build() {
    Text(this.text)
      .fontSize(sr(14, 13))
      .fontColor(C.MUTED)
      .maxLines(3)
      .textOverflow({ overflow: TextOverflow.Ellipsis })
  }
}

// ---------- 能点的入口卡:图标 + 标题 + 副标题 + 箭头 ----------
@Component
export struct ActionCard {
  @Prop icon: string = '';
  @Prop title: string = '';
  @Prop sub: string = '';
  onTap: () => void = (): void => {
  };

  build() {
    Row({ space: fx(12) }) {
      Tile({ icon: this.icon, d: 44 })
      Column({ space: fx(2) }) {
        Text(this.title)
          .fontSize(sr(17, 16))
          .fontWeight(FontWeight.Medium)
          .fontColor(C.TEXT)
          .maxLines(1)
        if (this.sub.length > 0) {
          Text(this.sub)
            .fontSize(sr(13, 12))
            .fontColor(C.MUTED)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Ic({ name: 'right', sz: sr(18, 17), color: C.CHEV, sw: 2.2 })
    }
    .width('100%')
    .padding(fx(16))
    .borderRadius(fx(22))
    .backgroundColor(C.CARD)
    .shadow(shCard())
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      this.onTap();
    })
  }
}

// ---------- 左右分栏 ----------
// lg:左栏 : 右栏 = ratio : 1 并排;md:上下排。两个槽里各放一个 Column(space 14)包住的面板
// equal = true(2026-12-18 用户说电脑上"不整齐、歪歪扭扭"之后加的):并排时两栏**最后一张卡片的底边对齐**——
//   矮的一栏照自然高度排,量出比另一栏矮多少,在它最后一张卡片下面补一截同色的卡片底(圆角、阴影和面板一样),
//   看上去就是那张卡片变高了。所以用了 equal 的页面,每一栏的最后一样东西要是一张整栏宽的卡片(面板 / WhiteCard / 入口卡);
//   "切换模式"那种浅色整行别放在栏的最后(像家人端"我的"那样放在两栏下面通栏放)。
// 不写 equal 的页面样子和原来一样。
// 为什么不直接让矮的一栏"撑满":试过的写法在这里都不行(2026-12-18 晚在模拟器上各看过一次)——
//   在 DashPage 这种"滚动区里的 Column"里,只要某一栏里有按权重撑满的子组件(layoutWeight / Flex + ItemAlign.Stretch),
//   这一栏就会占满整个可视高度(父容器没有确定高度时,权重拿到的是父容器的最大约束 = 视口),两栏都被拉成一屏高;
//   Flex 不写高度时本身就占满父容器高度。所以改成量尺寸 + 贴一截卡片底,不碰布局权重。
//   自定义组件(DashPanel / WhiteCard)后面挂 .layoutWeight 还有个毛病:只撑大外壳、卡片本身不变高
@Component
export struct DashCols {
  @Prop ratio: number = 2;
  @Prop equal: boolean = false;
  @BuilderParam left: () => void = this.none;
  @BuilderParam right: () => void = this.none;
  @StorageLink('fitAreaW') areaW: number = 0;
  @State hL: number = 0;        // 左栏内容的自然高度(vp),量到之后才有
  @State hR: number = 0;        // 右栏

  @Builder
  none() {
  }

  // 这一栏要补的高度:两栏都量到了、并且它比另一栏矮时才补
  private gapL(): number {
    if (this.hL <= 0 || this.hR <= 0) {
      return 0;
    }
    return Math.max(0, this.hR - this.hL);
  }

  private gapR(): number {
    if (this.hL <= 0 || this.hR <= 0) {
      return 0;
    }
    return Math.max(0, this.hL - this.hR);
  }

  // 左栏:内容(自然高度)+ 矮了的话在最后一张卡片下面补的一截卡片底
  @Builder
  colL() {
    Column() {
      this.colBody('L')
      if (this.gapL() > 0.5) {
        this.padCard(this.gapL())
      }
    }
    .layoutWeight(this.ratio)
    .alignItems(HorizontalAlign.Start)
  }

  // 右栏,同上
  @Builder
  colR() {
    Column() {
      this.colBody('R')
      if (this.gapR() > 0.5) {
        this.padCard(this.gapR())
      }
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Start)
  }

  // 一栏的内容层。onSizeChange 给的高度**已经是 vp**(不是 px,别再 px2vp —— 第一版多除了一个密度,只补了一半,
  // 2026-12-18 模拟器上靠 hilog 才看出来);它是布局过程中同步回调的,官方建议把改状态变量的动作挪到下一拍(setTimeout 0)。
  // 这一栏被补高时(补的那块往上压了 22):内容画在补块上面 —— 原来补块盖在内容上,会把最后一行贴着底边的字和照片盖掉半截
  // (2026-12-18 在模拟器的用药页"我的药品"上看到)。再把内容层裁成卡片自己的圆角形状:卡片自己的阴影(含下圆角外那两小道
  // 弧影)就不落到补块上了,补块从圆角缺口里透出来正好把缺口补方。没被补高的那一栏两样都不加(它的卡片照常带阴影)。
  // (裁形状要用 clipShape(clip 只收布尔),RectShape 从 @kit.ArkUI 导入;两支切换时这一栏的内容会重建一次)
  @Builder
  colBody(side: string) {
    if ((side === 'L' ? this.gapL() : this.gapR()) > 0.5) {
      Column() {
        if (side === 'L') {
          this.left()
        } else {
          this.right()
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .onSizeChange((_old: SizeOptions, now: SizeOptions): void => {
        this.onColSize(side, Number(now.height));
      })
      .clipShape(new RectShape({ width: '100%', height: '100%' }).radiusWidth(fx(22)).radiusHeight(fx(22)))
      .zIndex(1)
    } else {
      Column() {
        if (side === 'L') {
          this.left()
        } else {
          this.right()
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .onSizeChange((_old: SizeOptions, now: SizeOptions): void => {
        this.onColSize(side, Number(now.height));
      })
    }
  }

  private onColSize(side: string, h: number): void {
    setTimeout((): void => {
      if (side === 'L') {
        if (h !== this.hL) {
          this.hL = h;
        }
      } else {
        if (h !== this.hR) {
          this.hR = h;
        }
      }
    }, 0);
  }

  // 补的那一截卡片底(只用自己的参数,由 colL / colR 重画时带进来)。
  // 往上压住卡片原来的下圆角(22),补出来的这一块和卡片连成一整张。阴影和面板用的是同一套(shCard):
  // 上沿那一点落在上面那张卡的后面(内容层 zIndex 更高),露不出来;两侧的淡阴影和上面的卡片连得上
  // (2026-12-18 试过只往下落的阴影:侧边阴影在卡片原来的底边处断一下,放大看得出)
  @Builder
  padCard(gap: number) {
    Column()
      .width('100%')
      .height(gap + fx(22))
      .margin({ top: -fx(22) })
      .backgroundColor(C.CARD)
      .borderRadius({ bottomLeft: fx(22), bottomRight: fx(22) })
      .shadow(shCard())
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      if (Fit.isLg(this.areaW)) {
        Row({ space: fx(14) }) {
          if (this.equal) {
            this.colL()
            this.colR()
          } else {
            Column() {
              this.left()
            }
            .layoutWeight(this.ratio)
            .alignItems(HorizontalAlign.Start)

            Column() {
              this.right()
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
      } else {
        Column({ space: fx(14) }) {
          this.left()
          this.right()
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }
    }
    .width('100%')
  }
}

// ---------- 二级页在宽屏上的骨架 ----------
// 左边还是主界面那条侧边导航(选中的是"主界面"而不是某一页),右边是这一页自己的内容,居中、最宽 maxW。
// 手机竖屏(不够宽)就是原来的整页内容,什么都不多加
@Component
export struct SubPage {
  @Prop maxW: number = 860;
  @Prop items: NavItem[] = [];
  @Prop role: string = 'elder';
  @Prop name: string = '';
  onPick: (idx: number) => void = (idx: number): void => {
  };
  @BuilderParam content: () => void = this.none;
  // 放进左侧导航栏的一块(导航项下面;只有 ≥ 840vp 带文字的侧栏才显示)。茶类页 / 茶饮详情页用它放一组茶类(views/TeaSide)
  @BuilderParam side: () => void = this.none;
  @StorageLink('fitAreaW') areaW: number = 0;

  @Builder
  none() {
  }

  build() {
    Stack() {
      if (this.areaW >= Fit.BREAK_MD) {
        Row() {
          SideNav({
            items: this.items,
            current: -1,
            role: this.role,
            name: this.name,
            onPick: (idx: number): void => {
              this.onPick(idx);
            },
            extra: (): void => {
              this.side();
            }
          })
          Row() {
            Column() {
              this.content()
            }
            .width('100%')
            .height('100%')
            .constraintSize({ maxWidth: fx(this.maxW) })
          }
          .layoutWeight(1)
          .height('100%')
          .justifyContent(FlexAlign.Center)
        }
        .width('100%')
        .height('100%')
      } else {
        this.content()
      }
    }
    .width('100%')
    .height('100%')
  }
}

// 二级页里点侧边导航:回到主界面并切到那一页(主界面不在页面栈里,比如从系统通知直接进来的,就换成主界面)
export function goMainTab(role: string, idx: number): void {
  const main: string = role === 'family' ? 'pages/FamilyMain' : 'pages/ElderMain';
  AppStorage.setOrCreate(role === 'family' ? 'familyTab' : 'elderTab', idx);
  // 页面栈的深度(系统给的是字符串):只有这一页,说明不是从主界面点进来的
  if (Number(router.getLength()) <= 1) {
    router.replaceUrl({ url: main });
  } else {
    router.back({ url: main });
  }
}

// 底部半模态(添加老人 / 处理告警 / 身份建档 / 助手确认卡)的宽度:手机上原样(不写 width,沿用系统默认的通栏贴底),
// 窗口 ≥ 600vp 时限成 560 宽,免得一个表单横贯整屏。用法:bindSheet($$this.show, this.body(), sheetAt(this.areaW, { ...原选项 }))
export function sheetAt(areaW: number, base: SheetOptions): SheetOptions {
  if (areaW >= Fit.BREAK_MD) {
    base.width = fx(560);
  }
  return base;
}
