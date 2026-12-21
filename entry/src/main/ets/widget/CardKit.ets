// 桌面卡片公用件(5 张卡片共用):配色、线性图标、伙伴形象、进度环、胶囊按钮、图标块、趋势线、卡片底板、跳转动作
// 卡片(Form)环境里能用到的组件和接口是有限的,也拿不到 UIContext,所以这里不引用 App 内的 Theme / Ui / Kit。
// 设计(和 App 里的亮色版是同一套语言,尺寸按真机上宽卡 342×157vp、方卡 158×161vp 推的):
//   · 卡片不再是纯白:每张卡一种很淡的渐变底(用药 = 薄荷、健康 / 呼叫 = 浅蓝、养生茶 = 青绿、呼救 = 正红渐变),再压一团淡光
//   · 一张卡只有一个实心按钮(胶囊),其余动作是浅底胶囊或只有图标的圆钮;颜色只给主数字和状态点
//   · 文字两级:标题 15 粗、说明 11 灰;字号按 vp 写死,不跟系统“字体大小”放大(卡片尺寸固定,放大会撑破版式)
export class K {
  // 下面的色值和 common/Theme.ets 里同名的 C.* 一一对应(卡片进程里不引 Theme,这里各存一份;改主题时两边一起改)
  static readonly TEXT: string = '#17223B';        // 正文
  static readonly MUTED: string = '#6E7C79';       // 说明文字
  static readonly CHEV: string = '#B3BFB9';        // 更淡的一级(空状态里的加号)
  static readonly WHITE: string = '#FFFFFF';
  static readonly AVATAR_BG: string = '#E8F5F1';   // 浅灰底(“提醒吃药”)
  static readonly PRIMARY: string = '#12A88E';
  static readonly PRIMARY_DK: string = '#0A8A73';
  static readonly TINT: string = '#E1F6F0';        // 品牌浅底
  static readonly OK: string = '#16A34A';          // 正常
  static readonly WARN_TX: string = '#A35C00';     // 偏高 / 需要留意:文字
  static readonly MED: string = '#12B981';         // 用药绿
  static readonly MED_T: string = '#DFF7EC';       // 用药绿浅底
  static readonly MED_TX: string = '#07875F';      // 用药绿文字
  static readonly MED_TRACK: string = 'rgba(18,185,129,0.16)';   // 进度环没走到的部分
  static readonly BP: string = '#2E86C1';          // 血压蓝(趋势线)
  static readonly BP_T: string = '#E6F1FA';
  static readonly BP_TX: string = '#1F6C9E';       // 血压大数字
  static readonly HEART_T: string = '#FFE9EE';     // 心率浅底
  static readonly HEART_TX: string = '#E8385F';
  static readonly SOS: string = '#FF4D4F';         // 求助红
  static readonly SOS_T: string = '#FFECEC';       // 紧急:浅底
  static readonly SOS_TX: string = '#E02E31';      // 求助红文字
  static readonly CARE: string = '#0E9E96';        // 养生青绿(今日养生茶卡)
  static readonly CARE_T: string = '#DCF5F2';      // 养生青绿浅底
  static readonly CARE_TX: string = '#0A7771';     // 养生青绿文字
}

// 字号/尺寸按 vp 写死
export function vp(n: number): string {
  return `${n}vp`;
}

// 卡片数据兜底:旧版本存下的卡片数据没有后加的字段,读到 undefined 时当空字符串
export function tx(s: string): string {
  return typeof s === 'string' ? s : '';
}

// 数组版的上一个:旧版本存下的快照没有的字段(今日养生茶卡的 teaAsk)读到 undefined 时当空数组
export function arr(a: string[]): string[] {
  return a instanceof Array ? a : [];
}

// 卡片上的跳转:进 App 的某个页签(home / med / health / care / help / settings),可带一个待办动作(takeMed / medRemind / callPrimary / sos)
export function openApp(card: Object, tab: string, action: string): void {
  postCardAction(card, {
    action: 'router',
    abilityName: 'EntryAbility',
    params: { targetTab: tab, cardAction: action }
  });
}

// 今日养生茶卡:进养生页并打开这款茶的做法页(EntryAbility.applyCardTarget 把 teaId 交给养生页)
export function openTea(card: Object, teaId: string): void {
  postCardAction(card, {
    action: 'router',
    abilityName: 'EntryAbility',
    params: { targetTab: 'care', cardAction: 'tea', teaId: teaId }
  });
}

// ---------- 卡片底色 ----------
// med = 薄荷到白 / health、call = 浅蓝到白 / care = 青绿到白(角度 135°:左上浓、右下淡,和页面里的柔和底一致)/ sos = 正红渐变(整张卡就是求助键)
export function cardBg(kind: string): LinearGradientOptions {
  if (kind === 'sos') {
    return { angle: 135, colors: [['#FF8069', 0], ['#FB4A3F', 0.52], ['#E62B2A', 1]] };
  }
  if (kind === 'med') {
    return { angle: 135, colors: [['#E4FAF0', 0], ['#F4FCF8', 0.40], [K.WHITE, 0.74]] };
  }
  if (kind === 'care') {
    return { angle: 135, colors: [['#D2F3EE', 0], ['#ECFAF6', 0.40], [K.WHITE, 0.74]] };
  }
  return { angle: 135, colors: [['#E4EFFF', 0], ['#F2F7FF', 0.40], [K.WHITE, 0.74]] };
}

// ---------- 胶囊 / 圆钮的配色 ----------
// kind: med = 实心用药绿 / brand = 实心品牌蓝 / gray = 浅灰 / red = 浅红 / medsoft = 浅绿 / blue = 浅品牌蓝
export function solid(kind: string): boolean {
  return kind === 'med' || kind === 'brand';
}

export function pillBg(kind: string): LinearGradientOptions {
  if (kind === 'med') {
    return { angle: 135, colors: [['#1CC793', 0], ['#079D6B', 1]] };
  }
  if (kind === 'brand') {
    return { angle: 135, colors: [['#3FCFB0', 0], ['#0B8C74', 1]] };
  }
  const c: string = kind === 'red' ? K.SOS_T : (kind === 'medsoft' ? K.MED_T : (kind === 'blue' ? K.TINT : K.AVATAR_BG));
  return { angle: 135, colors: [[c, 0], [c, 1]] };
}

export function pillFg(kind: string): string {
  if (solid(kind)) {
    return K.WHITE;
  }
  return kind === 'red' ? K.SOS_TX : (kind === 'medsoft' ? K.MED_TX : (kind === 'blue' ? K.PRIMARY_DK : K.TEXT));
}

export function pillShadow(kind: string): ShadowOptions {
  if (kind === 'med') {
    return { radius: 10, color: 'rgba(18,150,128,0.28)', offsetY: 4 };
  }
  if (kind === 'brand') {
    return { radius: 14, color: 'rgba(18,150,128,0.18)', offsetY: 6 };
  }
  return { radius: 0, color: 'rgba(0,0,0,0)', offsetY: 0 };
}

// ---------- 纯计算:数值序列 → 平滑曲线(和页面里的 Spark 同一个算法) ----------
class Pt {
  x: number = 0;
  y: number = 0;
}

// 把数值映射成坐标点(上下各留 pad)。点太少(不足 2 个)返回空数组
function chartPts(vals: number[], w: number, h: number, pad: number): Pt[] {
  const out: Pt[] = [];
  if (vals.length < 2) {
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
  const range: number = Math.max(mx - mn, 8);
  const n: number = vals.length;
  for (let i = 0; i < n; i++) {
    const p: Pt = new Pt();
    p.x = Math.round(pad + i * (w - 2 * pad) / (n - 1));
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

// ---------- 线性图标 ----------
// Path 命令画在 24×24 的坐标里,组件多大就等比放大(不需要 UIContext)。
// 注意:Path 的坐标是按 px 画的,视口要写成 24px(不能写 24vp),线宽同样按 px 给;否则图标只有正常大小的三分之一
@Component
export struct CardIcon {
  @Prop name: string = 'check';
  @Prop sz: number = 24;
  @Prop color: string = K.WHITE;
  @Prop sw: number = 2.2;

  private commands(): string {
    if (this.name === 'pill') {
      return 'M9.5 21L21 9.5A4.6 4.6 0 0 0 14.5 3L3 14.5A4.6 4.6 0 0 0 9.5 21Z M8.75 8.75L15.25 15.25';
    }
    if (this.name === 'bell') {
      return 'M18 9a6 6 0 1 0-12 0c0 6-2.5 7.5-2.5 7.5H20.5S18 15 18 9Z M13.7 20.2a2 2 0 0 1-3.4 0';
    }
    if (this.name === 'phone') {
      return 'M22 16.9v3a2 2 0 0 1-2.2 2a19.8 19.8 0 0 1-8.6-3.1a19.5 19.5 0 0 1-6-6A19.8 19.8 0 0 1 2.1 4.2A2 2 0 0 1 4.1 2h3a2 2 0 0 1 2 1.7c0.1 1 0.4 1.9 0.7 2.8a2 2 0 0 1-0.5 2.1L8.1 9.9a16 16 0 0 0 6 6l1.3-1.3a2 2 0 0 1 2.1-0.4c0.9 0.3 1.8 0.6 2.8 0.7a2 2 0 0 1 1.7 2Z';
    }
    if (this.name === 'heart') {
      return 'M20.2 5.3a5 5 0 0 0-7.1 0l-1.1 1l-1-1a5 5 0 0 0-7.1 7.1l1 1l7.1 7.2l7.2-7.2l1-1a5 5 0 0 0 0-7.1Z';
    }
    if (this.name === 'plus') {
      return 'M12 5v14 M5 12h14';
    }
    if (this.name === 'users') {
      return 'M16 19v-1a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v1 M9 11a4 4 0 1 0 0-8a4 4 0 0 0 0 8 M22 19v-1a4 4 0 0 0-3-3.9 M16 3.1a4 4 0 0 1 0 7.8';
    }
    if (this.name === 'activity') {
      return 'M3 12h4l2.5-7l5 14l2.5-7H21';
    }
    if (this.name === 'leaf') {
      return 'M4.5 19.5C4.5 11 10.5 5 20 4.5C20 13.5 14 19.5 4.5 19.5Z M4.5 19.5C8 14 11.5 10.5 16.5 8';
    }
    return 'M20 6.5L9.5 17L4 11.5';
  }

  build() {
    Shape() {
      Path()
        .commands(this.commands())
        .fill(Color.Transparent)
        .stroke(this.color)
        .strokeWidth(`${this.sw}px`)
        .strokeLineCap(LineCapStyle.Round)
        .strokeLineJoin(LineJoinStyle.Round)
    }
    .viewPort({ x: 0, y: 0, width: '24px', height: '24px' })
    .width(this.sz)
    .height(this.sz)
  }
}

// ---------- 图标块(不能点):圆角小方块 + 线性图标,卡片表头用 ----------
@Component
export struct CardTile {
  @Prop icon: string = 'heart';
  @Prop bg: string = K.TINT;
  @Prop fg: string = K.PRIMARY;
  @Prop d: number = 30;

  build() {
    Row() {
      CardIcon({ name: this.icon, sz: Math.round(this.d * 0.53), color: this.fg, sw: 2.2 })
    }
    .width(this.d)
    .height(this.d)
    .justifyContent(FlexAlign.Center)
    .borderRadius(Math.round(this.d * 0.34))
    .backgroundColor(this.bg)
    .flexShrink(0)
  }
}

// ---------- 伙伴形象:蓝色小球 + 眼睛 + 腮红 + 笑(和 App 里的“颐养助手”是同一个角色) ----------
@Component
export struct CardBuddy {
  @Prop d: number = 34;

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column()
        .width(this.d)
        .height(this.d)
        .borderRadius(999)
        .linearGradient({ angle: 135, colors: [['#D6E6FF', 0], ['#6D9BFF', 0.55], ['#3D6FF5', 1]] })
      Column()
        .width(this.d * 0.40)
        .height(this.d * 0.24)
        .borderRadius(999)
        .backgroundColor('rgba(255,255,255,0.55)')
        .position({ x: this.d * 0.15, y: this.d * 0.10 })
      Column()
        .width(this.d * 0.10)
        .height(this.d * 0.16)
        .borderRadius(999)
        .backgroundColor('#1E3A7A')
        .position({ x: this.d * 0.31, y: this.d * 0.40 })
      Column()
        .width(this.d * 0.10)
        .height(this.d * 0.16)
        .borderRadius(999)
        .backgroundColor('#1E3A7A')
        .position({ x: this.d * 0.59, y: this.d * 0.40 })
      Column()
        .width(this.d * 0.20)
        .height(this.d * 0.11)
        .borderRadius(999)
        .backgroundColor('rgba(255,143,163,0.62)')
        .position({ x: this.d * 0.13, y: this.d * 0.60 })
      Column()
        .width(this.d * 0.20)
        .height(this.d * 0.11)
        .borderRadius(999)
        .backgroundColor('rgba(255,143,163,0.62)')
        .position({ x: this.d * 0.67, y: this.d * 0.60 })
      Shape() {
        Path()
          .commands('M5 8Q18 24 31 8')
          .fill(Color.Transparent)
          .stroke('#1E3A7A')
          .strokeWidth('3.6px')
          .strokeLineCap(LineCapStyle.Round)
      }
      .viewPort({ x: 0, y: 0, width: '36px', height: '30px' })
      .width(this.d * 0.36)
      .height(this.d * 0.30)
      .position({ x: this.d * 0.32, y: this.d * 0.50 })
    }
    .width(this.d)
    .height(this.d)
    .flexShrink(0)
  }
}

// ---------- 进度环 ----------
// pct 是 0~1。中间放什么由 mode 决定:text = 一行字(label,如“2/3”)/ check = 实心用药绿的圆 + 白色对勾 / plus = 灰色加号
// 环本身用系统的环形 Progress 画,尺寸直接按 vp 给。不要改回 Shape + Path 画弧:
// 那段会随打卡变化的弧放在 Shape 的 if 里,真机上不跟着 viewPort 缩放,成了很小的一段弧压在数字上(编译查不出来)
@Component
export struct CardRing {
  @Prop d: number = 56;
  @Prop pct: number = 0;
  @Prop mode: string = 'text';
  @Prop label: string = '';

  // Progress 的值:0~100 的整数;还没添加计划(mode = plus)时只留底环
  private value(): number {
    return this.mode === 'plus' ? 0 : Math.min(100, Math.round(this.pct * 100));
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Progress({ value: this.value(), total: 100, type: ProgressType.Ring })
        .width(this.d)
        .height(this.d)
        .color(K.MED)
        .backgroundColor(K.MED_TRACK)
        .style({ strokeWidth: Math.round(this.d * 0.11 * 2) / 2, enableSmoothEffect: false })
      if (this.mode === 'check') {
        Column() {
          CardIcon({ name: 'check', sz: this.d * 0.36, color: K.WHITE, sw: 2.6 })
        }
        .width(this.d * 0.68)
        .height(this.d * 0.68)
        .justifyContent(FlexAlign.Center)
        .borderRadius(999)
        .linearGradient({ angle: 135, colors: [['#1CC793', 0], ['#079D6B', 1]] })
      } else if (this.mode === 'plus') {
        CardIcon({ name: 'plus', sz: this.d * 0.40, color: K.CHEV, sw: 2.2 })
      } else {
        Text(this.label)
          .fontSize(vp(this.d * 0.26))
          .fontWeight(FontWeight.Bold)
          .fontColor(K.TEXT)
          .maxLines(1)
      }
    }
    .width(this.d)
    .height(this.d)
    .flexShrink(0)
  }
}

// ---------- 胶囊按钮 ----------
// kind 见 pillBg。grow 由使用处自己挂 .layoutWeight(1)
@Component
export struct CardPill {
  @Prop label: string = '';
  @Prop icon: string = '';
  @Prop kind: string = 'gray';
  @Prop h: number = 34;
  @Prop fs: number = 13;
  @Prop padX: number = 10;
  onTap: () => void = (): void => {
  };

  build() {
    Row({ space: 5 }) {
      CardIcon({ name: this.icon, sz: this.fs + 2, color: pillFg(this.kind), sw: 2.4 })
      // 胶囊被外层 Row 压缩时,字先缩到最小 11,再省略;这样一排放不下时是按钮变小,而不是顶出卡片边框
      Text(this.label)
        .fontSize(vp(this.fs))
        .minFontSize(11)
        .maxFontSize(this.fs)
        .fontWeight(FontWeight.Bold)
        .fontColor(pillFg(this.kind))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .flexShrink(1)
    }
    .justifyContent(FlexAlign.Center)
    .height(this.h)
    .flexShrink(1)
    .borderRadius(999)
    .padding({ left: this.padX, right: this.padX })
    .linearGradient(pillBg(this.kind))
    .shadow(pillShadow(this.kind))
    .onClick(() => {
      this.onTap();
    })
  }
}

// ---------- 只有图标的圆钮(方卡右上角的“提醒吃药”“紧急呼救”) ----------
@Component
export struct CardCircle {
  @Prop icon: string = 'bell';
  @Prop kind: string = 'gray';    // blue = 浅品牌蓝底(提醒吃药)/ red = 浅红底红图标
  @Prop d: number = 26;
  onTap: () => void = (): void => {
  };

  build() {
    Row() {
      CardIcon({ name: this.icon, sz: Math.round(this.d * 0.56), color: pillFg(this.kind), sw: 2.3 })
    }
    .width(this.d)
    .height(this.d)
    .justifyContent(FlexAlign.Center)
    .borderRadius(999)
    .linearGradient(pillBg(this.kind))
    .flexShrink(0)
    .onClick(() => {
      this.onTap();
    })
  }
}

// ---------- 姓氏头像:品牌浅底的圆里一个字(和页面里联系人行的头像同一色) ----------
@Component
export struct CardAvatar {
  @Prop initial: string = '';
  @Prop d: number = 50;

  build() {
    Text(this.initial)
      .fontSize(vp(this.d * 0.40))
      .fontWeight(FontWeight.Bold)
      .fontColor(K.PRIMARY_DK)
      .textAlign(TextAlign.Center)
      .width(this.d)
      .height(this.d)
      .borderRadius(999)
      .backgroundColor(K.TINT)
      .flexShrink(0)
  }
}

// ---------- 小趋势线:最近几次收缩压,一条圆滑的蓝线 + 很淡的底 + 末端一个点 ----------
@Component
export struct CardSpark {
  @Prop vals: number[] = [];
  @Prop w: number = 118;
  @Prop h: number = 24;

  private line(): string {
    return smoothPath(chartPts(this.vals, this.w, this.h, 3));
  }

  private area(): string {
    const l: string = this.line();
    if (l.length === 0) {
      return '';
    }
    return `${l}L${this.w} ${this.h}L0 ${this.h}Z`;
  }

  private last(): Pt {
    return chartPts(this.vals, this.w, this.h, 3)[this.vals.length - 1];
  }

  build() {
    // 点太少就不画(方卡地方小,由使用处决定要不要留位置)
    if (this.vals.length < 2) {
      Column().width(this.w).height(0)
    } else {
      Shape() {
        Path()
          .commands(this.area())
          .fill('rgba(47,123,255,0.12)')
          .stroke(Color.Transparent)
          .strokeWidth('0px')
        Path()
          .commands(this.line())
          .fill(Color.Transparent)
          .stroke(K.BP)
          .strokeWidth('2px')
          .strokeLineCap(LineCapStyle.Round)
          .strokeLineJoin(LineJoinStyle.Round)
        Path()
          .commands(`M${(this.last().x - 3).toFixed(1)} ${this.last().y.toFixed(1)}a3 3 0 1 0 6 0a3 3 0 1 0 -6 0`)
          .fill(K.WHITE)
          .stroke(K.BP)
          .strokeWidth('2px')
      }
      .viewPort({ x: 0, y: 0, width: `${this.w}px`, height: `${this.h}px` })
      .width(this.w)
      .height(this.h)
    }
  }
}

// ---------- 卡片底板 ----------
// kind 见 cardBg。铺满整张卡(圆角由桌面统一裁,这里不再自己描一圈白框),压一团淡光,内容叠在上面;点空白处 = onTap
@Component
export struct CardShell {
  @Prop kind: string = 'med';
  onTap: () => void = (): void => {
  };
  @BuilderParam content: () => void = this.empty;

  @Builder
  empty() {
  }

  build() {
    Stack({ alignContent: Alignment.TopEnd }) {
      if (this.kind !== 'sos') {
        // 浅色卡:右上角一团淡光(贴着右上角往外溢,宽卡方卡都在对的位置)
        Column()
          .width(180)
          .height(180)
          .borderRadius(999)
          .radialGradient({
            center: ['50%', '50%'], radius: '50%',
            colors: this.kind === 'med' ? [['rgba(47,123,255,0.13)', 0], ['rgba(47,123,255,0)', 1]]
              : (this.kind === 'care' ? [['rgba(14,158,150,0.14)', 0], ['rgba(14,158,150,0)', 1]]
              : [['rgba(255,93,126,0.10)', 0], ['rgba(255,93,126,0)', 1]])
          })
          .margin({ top: -110, right: -46 })
      } else {
        // 红卡:左上方一团白光
        Column()
          .width(260)
          .height(260)
          .borderRadius(999)
          .radialGradient({ center: ['50%', '50%'], radius: '50%', colors: [['rgba(255,255,255,0.22)', 0], ['rgba(255,255,255,0)', 1]] })
          .position({ x: -70, y: -110 })
      }
      this.content()
    }
    .width('100%')
    .height('100%')
    .linearGradient(cardBg(this.kind))
    .clip(true)
    .onClick(() => {
      this.onTap();
    })
  }
}
