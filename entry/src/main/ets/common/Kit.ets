// 亮色版的共用组件:页面顶部的彩色光晕、白卡片、图标块、列表行、胶囊按钮、状态点、头像、圆钮、
// 小节标题、平滑曲线。页面只管排内容和绑数据,圆角 / 阴影 / 配色从这里取,各页保持一致。
// 排版原则(和设计稿一致):
//   · 一屏只有一个实心的主按钮(Pill 的 brand / med),其余能点的地方都是列表行(RowItem)
//   · 颜色只给主卡和主数字;列表里的图标块统一用品牌浅色
//   · 状态用“一个点加一个词”(St),不用彩色胶囊
import { UIContext, window } from '@kit.ArkUI';
import { C, fx, sr, shCard, shNone, shSm, gBrand, gMed, gSoft } from './Theme';
import { Ic } from './Ui';

// ---------- 纯计算:把数值序列变成平滑曲线的 Path 命令 ----------
class Pt {
  x: number = 0;
  y: number = 0;
}

// 把数值映射成坐标点。lo / hi 传 0 就按数据的最小最大值
function chartPts(vals: number[], w: number, h: number, pad: number, lo: number, hi: number): Pt[] {
  const out: Pt[] = [];
  if (vals.length === 0) {
    return out;
  }
  let mn: number = vals[0];
  let mx: number = vals[0];
  for (let i = 1; i < vals.length; i++) {
    if (vals[i] < mn) {
      mn = vals[i];
    }
    if (vals[i] > mx) {
      mx = vals[i];
    }
  }
  if (lo !== 0 || hi !== 0) {
    mn = lo;
    mx = hi;
  }
  const range: number = Math.max(mx - mn, 1);
  const n: number = vals.length;
  for (let i = 0; i < n; i++) {
    const p: Pt = new Pt();
    p.x = Math.round((pad + i * (w - 2 * pad) / Math.max(n - 1, 1)) * 10) / 10;
    p.y = Math.round((h - pad - (vals[i] - mn) / range * (h - 2 * pad)) * 10) / 10;
    out.push(p);
  }
  return out;
}

// Catmull-Rom 转三次贝塞尔:折线变圆滑的曲线
function smoothPath(pts: Pt[]): string {
  if (pts.length === 0) {
    return '';
  }
  let d: string = `M${pts[0].x.toFixed(1)} ${pts[0].y.toFixed(1)}`;
  for (let i = 0; i < pts.length - 1; i++) {
    const p0: Pt = i > 0 ? pts[i - 1] : pts[i];
    const p1: Pt = pts[i];
    const p2: Pt = pts[i + 1];
    const p3: Pt = i + 2 < pts.length ? pts[i + 2] : p2;
    const c1x: number = p1.x + (p2.x - p0.x) / 6;
    const c1y: number = p1.y + (p2.y - p0.y) / 6;
    const c2x: number = p2.x - (p3.x - p1.x) / 6;
    const c2y: number = p2.y - (p3.y - p1.y) / 6;
    d += `C${c1x.toFixed(1)} ${c1y.toFixed(1)} ${c2x.toFixed(1)} ${c2y.toFixed(1)} ${p2.x.toFixed(1)} ${p2.y.toFixed(1)}`;
  }
  return d;
}

// ---------- 页面顶部的两团柔光(雾光:薄荷在左上、蜜桃在右上) ----------
// 放在页面根 Stack 的第一层,铺在卡片下面;不响应点击。
// 自己钉在页面左上角:根 Stack 不写对齐方式时默认居中,这层只有 220 高,会被摆到页面中间去
@Component
export struct Glow {
  @Prop c1: ResourceColor = $r('app.color.glow_blue');
  @Prop c2: ResourceColor = $r('app.color.glow_pink');

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column()
        .width(fx(430))
        .height(fx(430))
        .borderRadius(999)
        .radialGradient({ center: ['50%', '50%'], radius: '50%', colors: [[this.c1, 0], [this.c1, 0.45], [$r('app.color.glow_end'), 1]] })
        .position({ x: fx(-200), y: fx(-205) })
      Column()
        .width(fx(390))
        .height(fx(390))
        .borderRadius(999)
        .radialGradient({ center: ['50%', '50%'], radius: '50%', colors: [[this.c2, 0], [this.c2, 0.45], ['rgba(255,176,196,0)', 1]] })
        .position({ x: fx(225), y: fx(-215) })
    }
    .width('100%')
    .height(fx(260))
    .position({ x: 0, y: 0 })
    .hitTestBehavior(HitTestMode.None)
  }
}

// ---------- 状态栏下面那一截光晕(只给页签页用) ----------
// 2026-12-18 用户反馈"手机顶部留白,应该全屏":二级页(测血压这些)的光晕本来就画到状态栏下面;
// 首页 / 养生 / 用药 / 健康 / 我的在页签里,Tabs 会把超出自己的部分裁掉,光晕到页面上沿就断了,
// 状态栏那一条只剩窗口底色(和页面底色一样),看着像一条白带。
// 这个组件放在 ElderMain / FamilyMain 的页面根 Stack 里(Tabs 外面、最底层):只画"页面上沿以上、状态栏以下"那一条,
// 两团光晕的位置和 Glow 对齐(整体往上挪一个状态栏的高度),裁成一条,和页面里的光晕接成一片。
// 没有状态栏的设备(电脑窗口)sysTop = 0,这一条高度是 0,什么都不画
let sysWatched: boolean = false;

// 量状态栏的高度(vp)记到 AppStorage 的 sysTop;状态栏高度变了(分屏 / 悬浮窗 / 旋转)跟着改。
// 顺便量屏幕底部手势条(导航条)的避让区高度,记到 navBottom。注意它比手势条本身高得多(Mate 60 Pro 上报 55vp,手势条只贴着底边 10vp),
// 底部页签栏不按它整块让(那样比原来还高,用户本来就嫌页签"太上面了"),只拿它判断"这台设备有没有手势条"(见 ElderMain / FamilyMain 的 barGap);
// 没有手势条的设备(电脑窗口)是 0
// 用 GlowTop 的页面在 aboutToAppear 里调一次(this.getUIContext() 传进来)
export function watchSysTop(ui: UIContext): void {
  if (sysWatched) {
    return;
  }
  const ctx = ui.getHostContext();
  if (ctx === undefined) {
    return;
  }
  try {
    window.getLastWindow(ctx).then((win: window.Window): void => {
      sysWatched = true;
      const read = (): void => {
        const px: number = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM).topRect.height;
        AppStorage.setOrCreate('sysTop', ui.px2vp(px));
        const nav: number = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR).bottomRect.height;
        AppStorage.setOrCreate('navBottom', nav > 0 ? ui.px2vp(nav) : 0);
      };
      read();
      win.on('avoidAreaChange', (_opt: window.AvoidAreaOptions): void => {
        read();
      });
    }).catch((): void => {
      // 窗口还没出来:下次进页面再量,这之前按 0 算(什么都不画)
    });
  } catch (e) {
    // 同上
  }
}

@Component
export struct GlowTop {
  @StorageLink('sysTop') sysTop: number = 0;

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column()
        .width(fx(430))
        .height(fx(430))
        .borderRadius(999)
        .radialGradient({ center: ['50%', '50%'], radius: '50%', colors: [[$r('app.color.glow_blue'), 0], [$r('app.color.glow_blue'), 0.45], [$r('app.color.glow_end'), 1]] })
        .position({ x: fx(-200), y: this.sysTop + fx(-205) })
      Column()
        .width(fx(390))
        .height(fx(390))
        .borderRadius(999)
        .radialGradient({ center: ['50%', '50%'], radius: '50%', colors: [[$r('app.color.glow_pink'), 0], [$r('app.color.glow_pink'), 0.45], ['rgba(255,176,196,0)', 1]] })
        .position({ x: fx(225), y: this.sysTop + fx(-215) })
    }
    .width('100%')
    .height(this.sysTop)
    .clip(true)
    .position({ x: 0, y: -this.sysTop })
    .hitTestBehavior(HitTestMode.None)
  }
}

// ---------- 磨砂玻璃卡 ----------
// 默认是"雾光"那种半透明白卡(72% 白 + 1px 白高光边 + 很淡的绿影),压在页面顶上的柔光上会透出一点底色;
// list = 列表卡(上下内边距 4);soft = 品牌色很淡的渐变底;
// wash = 从这种浅色渐变到白的“提示”底(该吃药了、待处理);flat = 不要阴影(弹层里的卡)
@Component
export struct WhiteCard {
  @Prop list: boolean = false;
  @Prop soft: boolean = false;
  @Prop wash: ResourceColor = '';
  @Prop flat: boolean = false;
  @Prop hPad: number = -1;       // 左右内边距;-1 = 跟上下一样,“今日三项”那种分栏的卡传 4
  @BuilderParam content: () => void = this.none;

  @Builder
  none() {
  }

  private padV(): number {
    if (this.list) {
      return fx(4);
    }
    return sr(16, 14);
  }

  private padH(): number {
    if (this.list) {
      return fx(16);
    }
    return this.hPad >= 0 ? fx(this.hPad) : this.padV();
  }

  private bg(): LinearGradientOptions {
    if (this.wash !== '') {
      return { angle: 100, colors: [[this.wash, 0], [C.CARD, 0.68]] };
    }
    if (this.soft) {
      return gSoft();
    }
    return { angle: 180, colors: [[C.CARD, 0], [C.CARD, 1]] };
  }

  build() {
    Column() {
      this.content()
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({
      left: this.padH(),
      right: this.padH(),
      top: this.padV(),
      bottom: this.padV()
    })
    .borderRadius(fx(26))
    .linearGradient(this.bg())
    .border({ width: 1, color: C.GLASS_LINE })
    .shadow(this.flat ? shNone() : shCard())
  }
}

// ---------- 图标块:列表行左边的小方块,统一是品牌浅色 ----------
@Component
export struct Tile {
  @Prop icon: string = '';
  @Prop gray: boolean = false;
  @Prop d: number = 0;          // 0 = 默认尺寸

  private diam(): number {
    return fx(this.d > 0 ? this.d : 40);
  }

  build() {
    Row() {
      Ic({ name: this.icon, sz: this.diam() * 0.52, color: this.gray ? C.MUTED : C.PRIMARY, sw: 2.1 })
    }
    .width(this.diam())
    .height(this.diam())
    .justifyContent(FlexAlign.Center)
    .borderRadius(this.diam() * 0.33)
    .backgroundColor(this.gray ? C.GRAY : C.TINT)
    .flexShrink(0)
  }
}

// ---------- 状态:一个点加一个词 ----------
@Component
export struct St {
  @Prop text: string = '';
  @Prop kind: string = 'muted';    // ok / warn / muted

  private col(): ResourceColor {
    return this.kind === 'ok' ? C.OK : (this.kind === 'warn' ? C.ORANGE_TX : C.MUTED);
  }

  private dot(): ResourceColor {
    return this.kind === 'ok' ? C.OK : (this.kind === 'warn' ? C.WARN_BAR : C.DOT_OFF);
  }

  build() {
    Row({ space: sr(6, 5) }) {
      Column()
        .width(sr(8, 8))
        .height(sr(8, 8))
        .borderRadius(999)
        .backgroundColor(this.dot())
      Text(this.text)
        .fontSize(sr(14, 13))
        .fontWeight(FontWeight.Bold)
        .fontColor(this.col())
        .maxLines(1)
    }
    .alignItems(VerticalAlign.Center)
    .flexShrink(0)
  }
}

// ---------- 头像 ----------
@Component
export struct Avatar {
  @Prop text: string = '';
  @Prop icon: string = '';
  @Prop kind: string = '';       // '' 中性灰 / brand(品牌色渐变) / sos / heart
  @Prop d: number = 0;           // 0 = 默认 42;个人资料卡传 60

  private diam(): number {
    return fx(this.d > 0 ? this.d : 42);
  }

  private bg(): LinearGradientOptions {
    // 默认(家人、老人、个人资料里的头像)统一是薄荷渐变 + 白字:一屏里最"实"的那个小圆点
    if (this.kind === 'sos' || this.kind === 'heart') {
      const solid: ResourceColor = this.kind === 'sos' ? C.SOS_T : C.HEART_T;
      return { angle: 180, colors: [[solid, 0], [solid, 1]] };
    }
    return gBrand();
  }

  private fg(): ResourceColor {
    if (this.kind === 'sos') {
      return C.SOS;
    }
    if (this.kind === 'heart') {
      return C.HEART_TX;
    }
    return C.WHITE;
  }

  build() {
    Row() {
      if (this.icon.length > 0) {
        Ic({ name: this.icon, sz: this.diam() * 0.48, color: this.fg(), sw: 2.2 })
      } else {
        Text(this.text)
          .fontSize(this.diam() * 0.41)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.fg())
      }
    }
    .width(this.diam())
    .height(this.diam())
    .justifyContent(FlexAlign.Center)
    .borderRadius(999)
    .linearGradient(this.bg())
    .flexShrink(0)
  }
}

// ---------- 圆钮:打电话、朗读这类只有一个图标的动作 ----------
// 默认是实心薄荷 + 白色图标(家人行右边那个电话键);sos = 求助浅底;white = 白底带影
@Component
export struct CircleBtn {
  @Prop icon: string = 'phone';
  @Prop kind: string = 'brand';    // brand(实心薄荷) / sos / white(白底带影)
  @Prop d: number = 0;
  onTap: () => void = (): void => {
  };

  private diam(): number {
    return fx(this.d > 0 ? this.d : 42);
  }

  build() {
    Row() {
      Ic({
        name: this.icon,
        sz: this.diam() * 0.48,
        color: this.kind === 'sos' ? C.SOS : (this.kind === 'white' ? C.TEXT : C.WHITE),
        sw: 2.2
      })
    }
    .width(this.diam())
    .height(this.diam())
    .justifyContent(FlexAlign.Center)
    .borderRadius(999)
    .backgroundColor(this.kind === 'sos' ? C.SOS_T : (this.kind === 'white' ? C.RAISED : C.PRIMARY))
    .shadow(this.kind === 'white' ? shSm() : {
      radius: fx(12), color: 'rgba(18,150,128,0.28)', offsetY: fx(5)
    })
    .flexShrink(0)
    .onClick(() => {
      this.onTap();
    })
  }
}

// ---------- 胶囊按钮 ----------
// kind = brand(品牌色渐变) / med(用药绿渐变) / ghost(品牌浅底) / line(白底描边) / sos(呼叫红渐变)
// small = 卡片里用的小一号。一屏只放一个 brand / med,别多放
@Component
export struct Pill {
  @Prop label: string = '';
  @Prop icon: string = '';
  @Prop kind: string = 'brand';
  @Prop small: boolean = false;
  onTap: () => void = (): void => {
  };

  private fg(): ResourceColor {
    if (this.kind === 'ghost') {
      return C.PRIMARY_DK;
    }
    return this.kind === 'line' ? C.TEXT : C.WHITE;
  }

  private bg(): LinearGradientOptions {
    if (this.kind === 'brand') {
      return gBrand();
    }
    if (this.kind === 'med') {
      return gMed();
    }
    if (this.kind === 'sos') {
      return { angle: 135, colors: [['#FF6E5F', 0], [C.DANGER_DK, 1]] };
    }
    const solid: ResourceColor = this.kind === 'ghost' ? C.TINT : C.RAISED;
    return { angle: 180, colors: [[solid, 0], [solid, 1]] };
  }

  private sh(): ShadowOptions {
    if (this.kind === 'brand') {
      return { radius: fx(16), color: 'rgba(18,150,128,0.28)', offsetY: fx(6) };
    }
    if (this.kind === 'sos') {
      return { radius: fx(16), color: 'rgba(200,40,40,0.22)', offsetY: fx(6) };
    }
    if (this.kind === 'med') {
      return { radius: fx(12), color: 'rgba(6,128,105,0.26)', offsetY: fx(4) };
    }
    return shNone();
  }

  build() {
    Row({ space: sr(6, 5) }) {
      if (this.icon.length > 0) {
        Ic({ name: this.icon, sz: this.small ? sr(16, 15) : sr(19, 18), color: this.fg(), sw: 2.6 })
      }
      Text(this.label)
        .fontSize(this.small ? sr(14, 13) : sr(17, 16))
        .fontWeight(FontWeight.Bold)
        .fontColor(this.fg())
        .maxLines(1)
    }
    .justifyContent(FlexAlign.Center)
    .height(this.small ? sr(36, 34) : sr(46, 42))
    .padding({
      left: this.small ? sr(14, 13) : sr(22, 20),
      right: this.small ? sr(14, 13) : sr(22, 20)
    })
    .borderRadius(999)
    .linearGradient(this.bg())
    .border({ width: this.kind === 'line' ? 1.5 : 0, color: C.LINE })
    .shadow(this.sh())
    .flexShrink(0)
    .onClick(() => {
      this.onTap();
    })
  }
}

// ---------- 列表行 ----------
// 图标块 + 标题 + 副标题,右边默认一个箭头;trailing 里可以放自己的内容(状态、圆钮)。
// 点整行触发 onTap
@Component
export struct RowItem {
  @Prop icon: string = '';
  @Prop title: string = '';
  @Prop sub: string = '';
  @Prop chevron: boolean = true;
  @Prop last: boolean = false;       // 列表里最后一行不画分隔线
  onTap: () => void = (): void => {
  };
  @BuilderParam trailing: () => void = this.none;

  @Builder
  none() {
  }

  build() {
    Row() {
      if (this.icon.length > 0) {
        Tile({ icon: this.icon, d: 36 })
      }
      Column({ space: sr(2, 2) }) {
        Text(this.title)
          .fontSize(sr(17, 16))
          .fontWeight(FontWeight.Medium)
          .fontColor(C.TEXT)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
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
      .margin({ left: sr(12, 10) })
      this.trailing()
      if (this.chevron) {
        Ic({ name: 'right', sz: sr(18, 17), color: C.CHEV, sw: 2.2 })
          .margin({ left: sr(4, 4) })
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .constraintSize({ minHeight: sr(62, 56) })
    .padding({ top: sr(10, 8), bottom: sr(10, 8) })
    .border({ width: { bottom: this.last ? 0 : 0.8 }, color: { bottom: C.LINE } })
    .onClick(() => {
      this.onTap();
    })
  }
}

// ---------- 小节标题(右边可以带一个文字链接) ----------
@Component
export struct Sec {
  @Prop text: string = '';
  @BuilderParam more: () => void = this.none;

  @Builder
  none() {
  }

  build() {
    Row() {
      Text(this.text)
        .fontSize(sr(15, 14))
        .fontWeight(FontWeight.Bold)
        .fontColor(C.MUTED)
      Blank()
      this.more()
    }
    .width('100%')
    .padding({ left: sr(6, 4), right: sr(6, 4) })
    .alignItems(VerticalAlign.Center)
  }
}

// ---------- 文字链接 TextLink(“添加”“撤销”这类不动声色的动作;不能叫 Link,和 ArkUI 的 @Link 装饰器重名) ----------
@Component
export struct TextLink {
  @Prop text: string = '';
  @Prop icon: string = '';
  @Prop muted: boolean = false;    // 灰色的文字链接(“删除”这类不希望太显眼的动作)
  onTap: () => void = (): void => {
  };

  build() {
    Row({ space: sr(4, 3) }) {
      if (this.icon.length > 0) {
        Ic({ name: this.icon, sz: sr(16, 15), color: this.muted ? C.MUTED : C.PRIMARY_DK, sw: 2.4 })
      }
      Text(this.text)
        .fontSize(sr(14, 13))
        .fontWeight(FontWeight.Bold)
        .fontColor(this.muted ? C.MUTED : C.PRIMARY_DK)
    }
    .alignItems(VerticalAlign.Center)
    .padding({ left: sr(6, 5), right: sr(6, 5), top: sr(8, 6), bottom: sr(8, 6) })
    .flexShrink(0)
    .onClick(() => {
      this.onTap();
    })
  }
}

// ---------- 平滑曲线 ----------
// 主卡上的迷你曲线(白色)、健康页的心率趋势(红色)都用它;下面垫一层同色的淡填充。
// 坐标按 vw × vh 的逻辑画布算,显示时拉到组件的实际宽度
@Component
export struct Spark {
  @Prop vals: number[] = [];
  @Prop vw: number = 300;
  @Prop vh: number = 54;
  @Prop hgt: number = 68;           // 显示高度(vp)(不能叫 height,和组件自带的属性重名)
  @Prop color: ResourceColor = '#FFFFFF';
  @Prop fill: ResourceColor = 'rgba(255,255,255,0.22)';
  @Prop lo: number = 0;             // 纵轴范围;都传 0 就按数据自动
  @Prop hi: number = 0;
  @Prop stroke: number = 2;
  @Prop dot: boolean = false;       // 末端画一个点(趋势图用)
  @Prop fit: boolean = false;       // true = 曲线铺满组件的宽高、不描黑边(大屏版式用)。默认 false = 原来的画法,手机上一直是这样,别动

  private pts(): Pt[] {
    return chartPts(this.vals, this.vw, this.vh, 4, this.lo, this.hi);
  }

  private lineCmd(): string {
    const pts: Pt[] = this.pts();
    if (pts.length > 1) {
      return smoothPath(pts);
    }
    // 没有数据:画一条居中的平线,卡片不会空着
    return `M0 ${this.vh / 2}L${this.vw} ${this.vh / 2}`;
  }

  private areaCmd(): string {
    const pts: Pt[] = this.pts();
    if (pts.length <= 1) {
      return '';
    }
    const first: Pt = pts[0];
    const last: Pt = pts[pts.length - 1];
    return `${smoothPath(pts)}L${last.x.toFixed(1)} ${this.vh}L${first.x.toFixed(1)} ${this.vh}Z`;
  }

  private dotCmd(): string {
    const pts: Pt[] = this.pts();
    if (!this.dot || pts.length === 0) {
      return '';
    }
    const p: Pt = pts[pts.length - 1];
    return `M${(p.x + 4).toFixed(1)} ${p.y.toFixed(1)}A4 4 0 1 0 ${(p.x - 4).toFixed(1)} ${p.y.toFixed(1)}A4 4 0 1 0 ${(p.x + 4).toFixed(1)} ${p.y.toFixed(1)}Z`;
  }

  build() {
    if (this.fit) {
      // 铺满组件的画法:Path 的坐标是按 px 解析的,视口要和坐标范围一样大(都换算成 vp,同 Ui 里的 Ic),
      // 这样曲线会跟着组件的宽高拉伸;填充和末端圆点不描边(不写的话默认有一圈黑边)
      Shape() {
        Path()
          .commands(this.areaCmd())
          .fill(this.fill)
          .stroke(Color.Transparent)
          .strokeWidth(0)
        Path()
          .commands(this.lineCmd())
          .fill(Color.Transparent)
          .stroke(this.color)
          .strokeWidth(this.getUIContext().px2vp(this.stroke))
          .strokeLineCap(LineCapStyle.Round)
          .strokeLineJoin(LineJoinStyle.Round)
        Path()
          .commands(this.dotCmd())
          .fill(this.color)
          .stroke(Color.Transparent)
          .strokeWidth(0)
      }
      .viewPort({
        x: 0, y: 0, width: this.getUIContext().px2vp(this.vw), height: this.getUIContext().px2vp(this.vh)
      })
      .width('100%')
      .height(fx(this.hgt))
    } else {
      this.legacy()
    }
  }

  // 原来的画法(手机上一直是这样)
  @Builder
  legacy() {
    Shape() {
      Path()
        .commands(this.areaCmd())
        .fill(this.fill)
      Path()
        .commands(this.lineCmd())
        .fill(Color.Transparent)
        .stroke(this.color)
        .strokeWidth(this.stroke)
        .strokeLineCap(LineCapStyle.Round)
        .strokeLineJoin(LineJoinStyle.Round)
      Path()
        .commands(this.dotCmd())
        .fill(this.color)
    }
    .viewPort({ x: 0, y: 0, width: this.vw, height: this.vh })
    .width('100%')
    .height(fx(this.hgt))
  }
}
