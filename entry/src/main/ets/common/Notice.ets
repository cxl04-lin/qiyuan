// 统一提醒中心(微信式):
//   · 页面内:所有提示从页面顶部以横幅卡片滑入;轻提示停留后自动收起,跨设备来的消息不按时间收起
//     (一直留到往上滑走,见 incoming);点击执行动作,上滑直接关掉
//     (替代原来的底部 toast 和需要点"知道了"的底部弹层)。横幅挂在窗口最上层的浮层上,
//     切换页面、弹出半屏面板都压不住它;顶部让开状态栏,不会被状态栏盖住
//   · 系统通知:消息类提醒同时写进系统通知中心,下拉可见。App 在后台时按"社交通讯"渠道发
//     (系统横幅 + 铃声,是否弹横幅取决于用户在系统设置里给本应用开的开关);
//     App 在前台时静默写入,避免系统横幅和页面横幅重复
//   · 授权:首次用到时申请通知授权;系统授权框只弹一次,被拒绝后到 设置 → 消息通知 里手动开启
// 说明:系统"社交通讯"渠道默认带横幅和铃声;不指定渠道会落到"其他类型"(不横幅、不响铃)。
import { BusinessError } from '@kit.BasicServicesKit';
import { WantAgent, common, wantAgent } from '@kit.AbilityKit';
import notification from '@ohos.notification';
import { notificationManager } from '@kit.NotificationKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { ComponentContent, UIContext, curves, display, promptAction, window } from '@kit.ArkUI';
import { C, fs, fx } from './Theme';
import { CmdMessage } from './Model';
import { Fit } from './FitScale';
import { Ic } from './Ui';
import { Phone, PhoneResult } from './Phone';

export class NoticeData {
  title: string = '';          // 第一行标题;为空 = 轻提示(只显示正文)
  text: string = '';
  kind: string = 'info';       // info / call / sos / reminder / medTaken / report / sms
  tag: string = '';            // 标题右侧小字(来源或时间)
  duration: number = 2400;     // 页面横幅停留毫秒
  toast: boolean = true;       // true = 轻提示(只弹页面横幅);false = 消息提醒(同时进系统通知中心)
  actionLabel: string = '';    // 横幅右侧按钮文字,空 = 不显示
  onTap: (() => void) | null = null;
  onAction: (() => void) | null = null;
  topPad: number = 14;         // 不考虑上方横幅时,卡片离浮层顶端的距离 vp:按"浮层从窗口最顶端开始"预留了状态栏高度,Notice 显示时填好
  extra: number = 0;           // 上方还有一条消息横幅时,需要再往下让出的距离 vp(Notice 显示时填好)
  hostWidth: number = 360;     // 屏幕宽度 vp:横幅占满一行
  sidePad: number = 0;         // 左边要给侧边导航让出的宽度 vp(宽屏的页签页上横幅不盖住导航栏;Notice 显示时填好)
  asDialog: boolean = false;   // true = 这一条是用弹窗方式兜底显示的(收起时走弹窗的关闭接口)
  exit: (() => void) | null = null;   // 卡片挂上后登记的"播退场动画",收起前由 Notice 调用
  cardH: number = 0;                  // 这张卡片的实际高度 vp(挂到页面上后量出来),下面的轻提示按它让位
  shift: ((extra: number) => void) | null = null;   // 上方的消息横幅收起时,由 Notice 调用让轻提示上移
  elderId: string = '';               // 这条横幅说的是哪位老人(家人端切换老人时据此收起另一位老人的横幅);空 = 没说,不动它
}

// 各类消息的配色 [渐变起, 渐变止]:图标块、动作按钮、停留进度线共用同一组颜色
// 亮色版(和 Theme 里的渐变工厂是同一组色):用药 = 绿,紧急 = 红,
// 来电 / 打卡 / 周报 / 短信这些普通通知 = 品牌蓝
function kindColors(kind: string): string[] {
  if (kind === 'reminder' || kind === 'medTaken') {
    return ['#1CC793', '#079D6B'];   // 用药:绿(gMed)
  }
  if (kind === 'sos') {
    return ['#FF6E5F', '#F4302F'];   // 紧急:呼叫红(gSos)
  }
  return ['#3FCFB0', '#0B8C74'];     // 来电 / 周报 / 短信 / 普通通知:品牌蓝(gBrand)
}

// 顶部横幅卡片:彩色图标块 + 标题/来源 + 正文 + 右侧动作按钮,底部一条细线随停留时间走完;
// 从上方滑入、到时向上滑走;整卡可点,上滑直接关掉
@Component
struct NoticeCard {
  data: NoticeData = new NoticeData();
  @State shiftY: number = -120;    // 入场/退场位移
  @State alpha: number = 0;        // 入场/退场透明度
  @State dragY: number = 0;        // 手指上滑带动的位移(≤0)
  @State running: boolean = false; // 底部细线是否开始走
  private closing: boolean = false;

  aboutToAppear(): void {
    this.data.exit = (): void => {
      this.playExit();
    };
    this.extraNow = this.data.extra;
    // 上方的消息横幅收起了:轻提示跟着上移,回到紧贴状态栏的位置
    this.data.shift = (extra: number): void => {
      this.getUIContext().animateTo({ duration: 220, curve: Curve.EaseOut }, (): void => {
        this.extraNow = extra;
      });
    };
    setTimeout((): void => {
      this.getUIContext().animateTo({ duration: 340, curve: curves.springMotion(0.6, 0.86) }, (): void => {
        this.shiftY = 0;
        this.alpha = 1;
      });
      this.running = true;
    }, 30);
  }

  // 退场:向上滑走并淡出(Notice 收起横幅时先调这里,再摘掉节点)
  private playExit(): void {
    if (this.closing) {
      return;
    }
    this.closing = true;
    this.getUIContext().animateTo({ duration: 200, curve: Curve.EaseIn }, (): void => {
      this.shiftY = -120;
      this.alpha = 0;
    });
  }

  private tileGradient(): LinearGradientOptions {
    const c: string[] = kindColors(this.data.kind);
    return { angle: 135, colors: [[c[0], 0], [c[1], 1]] };
  }

  private lineGradient(): LinearGradientOptions {
    const c: string[] = kindColors(this.data.kind);
    return { angle: 90, colors: [[c[0], 0], [c[1], 1]] };
  }

  // 图标块的影:中性的淡影,不跟着消息的颜色发彩光(和页面里卡片的影一个路子)
  private tileShadow(): ShadowOptions {
    return { radius: 10, color: 'rgba(20,80,68,0.10)', offsetY: 4 };
  }

  // 上滑关闭(像微信把消息推走):跟手位移并变淡;松手时滑得够远、或者快速往上一甩,就收起,否则弹回。
  //
  // 直接看原始触摸事件(onTouch),不用 PanGesture:手势识别要和点击、系统手势抢,起步慢一点、方向斜一点都不认,
  // 真机上老人往上推基本推不掉(2026-12-17 用户反馈"一点都不灵敏")。原始事件只要手指按在卡片上就一定收得到。
  private pressX: number = 0;        // 按下时手指的位置(vp,窗口坐标)
  private pressY: number = -1;       // < 0 = 现在没有按在卡片上
  private pressAt: number = 0;       // 按下的时刻
  private fingerId: number = -1;     // 按在卡片上的那根手指(多指时不处理)
  private drift: number = 0;         // 这次按下里手指离按下点最远挪了多少 vp
  private peak: number = 0;          // 往上挪过的最远距离(vp,负数):滑上去又缩回来一点,也算滑过

  // (方法不能叫 onTouch:和组件自带的 onTouch 属性重名,编译不过)
  private trackTouch(e: TouchEvent): void {
    if (e.type === TouchType.Down) {
      if (e.touches.length !== 1) {
        // 第二根手指也按上来了:这次不算上滑
        this.pressY = -1;
        return;
      }
      const first: TouchObject = e.touches[0];
      this.pressX = first.windowX;
      this.pressY = first.windowY;
      this.pressAt = Date.now();
      this.fingerId = first.id;
      this.drift = 0;
      this.peak = 0;
      return;
    }
    if (this.pressY < 0) {
      return;
    }
    const finger: TouchObject | undefined = this.fingerOf(e);
    if (finger === undefined) {
      return;
    }
    const dy: number = finger.windowY - this.pressY;
    this.drift = Math.max(this.drift, Math.abs(finger.windowX - this.pressX), Math.abs(dy));
    this.peak = Math.min(this.peak, dy);
    if (e.type === TouchType.Move) {
      // 往上滑才跟手(先留 4vp 的余地,点一下时手抖不带动卡片);往下滑不动
      this.dragY = Math.min(0, dy + 4);
      this.alpha = Math.max(0.3, 1 + this.dragY / 200);
    } else if (e.type === TouchType.Up || e.type === TouchType.Cancel) {
      this.settleDrag(this.peak, Date.now() - this.pressAt);
      this.pressY = -1;
    }
  }

  // 按在卡片上的那根手指现在的位置(抬起时它还在 touches 或 changedTouches 里)
  private fingerOf(e: TouchEvent): TouchObject | undefined {
    for (const t of e.touches) {
      if (t.id === this.fingerId) {
        return t;
      }
    }
    for (const t of e.changedTouches) {
      if (t.id === this.fingerId) {
        return t;
      }
    }
    return undefined;
  }

  // 松手时的判定(按往上挪过的最远距离 peak 算):滑过 14vp(约 2 毫米)就收起;滑得少、但明显是往上一甩(每秒 240vp 以上)也收起
  private settleDrag(peak: number, ms: number): void {
    const speed: number = ms > 0 ? peak / ms * 1000 : 0;   // vp/s,往上为负
    hilog.info(0x0000, 'YianNotice', 'swipe peak %{public}s vp drift %{public}s vp in %{public}d ms',
      `${Math.round(peak)}`, `${Math.round(this.drift)}`, ms);
    if (peak <= -14 || (peak <= -4 && speed <= -240)) {
      Notice.dismiss(this.data);
    } else {
      this.getUIContext().animateTo({ duration: 220, curve: Curve.Friction }, (): void => {
        this.dragY = 0;
        this.alpha = 1;
      });
    }
  }

  // 轻提示:只有正文的一张小卡片
  @Builder
  toastCard() {
    Row() {
      Text(this.data.text)
        .fontSize(fs(14))
        .fontColor(C.TEXT)
        .maxLines(3)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .lineHeight(fs(20))
        .textAlign(TextAlign.Center)
    }
    .justifyContent(FlexAlign.Center)
    .width('100%')
    .padding({ left: 16, right: 16, top: 11, bottom: 11 })
    .backgroundColor(C.CARD)
    .borderRadius(16)
    .shadow({ radius: 24, color: 'rgba(20,80,68,0.10)', offsetY: 8 })
    .onClick(() => {
      // 手指挪开过 7vp 以上:这是在滑(没滑够),不是在点,不要打开页面。
      // 原来靠 PanGesture 让点击作废,改成读原始触摸后点击不会再自动作废,得在这里挡一下
      if (this.drift > 7) {
        return;
      }
      Notice.tap(this.data);
    })
    .onTouch((e: TouchEvent): void => {
      this.trackTouch(e);
    })
  }

  // 消息横幅:图标块 + 标题/来源 + 正文 + 动作按钮;底部一条随停留时间走完的细线(不自动收起的换成"上滑关闭")
  @Builder
  messageCard() {
    Stack({ alignContent: Alignment.Bottom }) {
      Row({ space: 12 }) {
        Row() {
          Ic({ name: Notice.iconOf(this.data.kind), sz: fs(20), color: C.WHITE, sw: 2.2 })
        }
        .width(fs(40))
        .height(fs(40))
        .justifyContent(FlexAlign.Center)
        .borderRadius(14)
        .linearGradient(this.tileGradient())
        .shadow(this.tileShadow())
        .flexShrink(0)

        Column({ space: 3 }) {
          Row({ space: 6 }) {
            Text(this.data.title)
              .fontSize(fs(15))
              .fontWeight(FontWeight.Bold)
              .fontColor(this.data.kind === 'sos' ? C.DANGER : C.TEXT)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: '56%' })
            if (this.data.tag.length > 0) {
              Text(this.data.tag)
                .fontSize(fs(10))
                .fontColor(C.MUTED)
                .maxLines(1)
                .layoutWeight(1)
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
          Text(this.data.text)
            .fontSize(fs(14))
            .fontColor(C.TEXT)
            .maxLines(3)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .lineHeight(fs(20))
            .width('100%')
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        if (this.data.actionLabel.length > 0) {
          Text(this.data.actionLabel)
            .fontSize(fs(13))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.WHITE)
            .backgroundColor(C.PRIMARY)
            .borderRadius(999)
            .padding({ left: 14, right: 14, top: 8, bottom: 8 })
            .linearGradient(this.lineGradient())
            .shadow({ radius: 10, color: 'rgba(18,150,128,0.20)', offsetY: 4 })
            .flexShrink(0)
            .onClick(() => {
              Notice.runAction(this.data);
            })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ left: 12, right: 12, top: 12, bottom: 14 })

      if (this.data.duration > 0) {
        // 停留进度线:从满走到空,走完时横幅正好自动收起
        Column()
          .width(this.running ? '0%' : '100%')
          .height(3)
          .linearGradient(this.lineGradient())
          .animation({ duration: this.data.duration, curve: Curve.Linear })
      } else {
        // 不按时间收起(跨设备来的消息都这样,一直留到往上滑走):底部换成一行小字,告诉老人怎么关
        Text('上滑关闭')
          .fontSize(fs(10))
          .fontColor(C.MUTED)
          .margin({ bottom: 2 })
      }
    }
    .width('100%')
    .backgroundColor(C.CARD)
    .borderRadius(20)
    .shadow({ radius: 28, color: 'rgba(20,80,68,0.12)', offsetY: 10 })
    .clip(true)
    .onClick(() => {
      // 手指挪开过 7vp 以上:这是在滑(没滑够),不是在点,不要打开页面。
      // 原来靠 PanGesture 让点击作废,改成读原始触摸后点击不会再自动作废,得在这里挡一下
      if (this.drift > 7) {
        return;
      }
      Notice.tap(this.data);
    })
    .onTouch((e: TouchEvent): void => {
      this.trackTouch(e);
    })
  }

  // 离浮层顶端的距离(vp)。padTop = 不考虑上方横幅时的位置(浮层挂到页面上量一次才准);
  // extraNow = 上方有消息横幅时要再往下让的距离
  @State padTop: number = 14;
  @State extraNow: number = 0;

  // 浮层(OverlayManager)默认把挂上去的节点摆在页面正中。这里让根节点铺满整个浮层、把卡片顶到上边;
  // 根节点自己不接收触摸(卡片照常可点),卡片以外区域的触摸会落到下面的页面上。
  // 根节点上不带任何位移动画(滑入动画在内层节点),否则这里会量到动画中途的位置
  private measureTop(area: Area): void {
    // 真机上量到的是 vp(Mate 60 Pro 状态栏 123px 时这里读到约 38),所以直接按 vp 用
    const topVp: number = Number(area.globalPosition.y);
    if (!Number.isFinite(topVp) || topVp < 0) {
      return;
    }
    // 浮层从状态栏下沿开始(页面没有铺进安全区,真机就是这样):横幅紧贴状态栏,只留 TOP_GAP 一线间距,
    // 看起来就在摄像头正下方;浮层从窗口最顶端开始时才需要让开整个状态栏的高度(topPad 里已经算好)
    this.padTop = topVp > 4 ? Notice.TOP_GAP : this.data.topPad;
    hilog.info(0x0000, 'YianNotice', 'overlay top=%{public}s padTop=%{public}s extra=%{public}s', `${topVp}`, `${this.padTop}`, `${this.extraNow}`);
  }

  // 卡片的实际高度:下面的轻提示按它让位(估算的和实际常有十来 vp 出入)
  private measureCard(area: Area): void {
    const h: number = Number(area.height);
    if (Number.isFinite(h) && h > 0) {
      this.data.cardH = h;
    }
  }

  build() {
    Column() {
      // 内层:卡片本身 + 滑入/滑出/跟手位移和淡入淡出
      Column() {
        if (this.data.title.length > 0) {
          this.messageCard()
        } else {
          this.toastCard()
        }
      }
      .width('100%')
      .translate({ y: this.shiftY + this.dragY })
      .opacity(this.alpha)
      .onAreaChange((_old: Area, now: Area): void => {
        this.measureCard(now);
      })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Start)
    // 宽屏的页签页上左边给侧边导航让位(2026-12-20 用户说吃药提醒"挡住我点其他页面":横幅横跨整个窗口,
    // 把左边导航栏最上面那一项盖住了,点不了)。让开之后横幅只盖内容区,导航栏随时能点
    .padding({ top: this.padTop + this.extraNow, left: 10 + this.data.sidePad, right: 10 })
    .hitTestBehavior(HitTestMode.None)
    .onAreaChange((oldValue: Area, newValue: Area): void => {
      this.measureTop(newValue);
    })
  }
}

@Builder
function noticeCardBuilder(d: NoticeData) {
  NoticeCard({ data: d })
}

const noticeBuilder: WrappedBuilder<[NoticeData]> = wrapBuilder<[NoticeData]>(noticeCardBuilder);

// 横幅显示位:消息横幅和轻提示各占一个位置,互不排队
class NoticeSlot {
  data: NoticeData | null = null;                              // 正在显示的内容
  content: ComponentContent<NoticeData> | null = null;         // 对应的卡片节点
  timerId: number = -1;                                        // 到时自动收起的定时器
}

export class Notice {
  private static ui: UIContext | null = null;        // 当前页面的 UI 上下文(主页面进入时登记一次)
  private static ctx: common.UIAbilityContext | null = null;
  private static foreground: boolean = true;         // App 是否在前台(EntryAbility 生命周期里更新)
  private static msgSlot: NoticeSlot = new NoticeSlot();     // 来电/用药/告警等消息横幅(最上方)
  private static toastSlot: NoticeSlot = new NoticeSlot();   // 轻提示(有消息横幅时显示在它下方)
  private static queue: NoticeData[] = [];                   // 排队中的消息横幅
  private static seq: number = 0;
  private static persisted: boolean = false;
  // 由业务层登记的回调(避免 Notice 反向依赖 Store/SyncService 形成循环引用)
  private static reminderHandler: ((text: string) => void) | null = null;
  private static backHandler: ((m: CmdMessage) => string) | null = null;
  private static takeHandler: ((dry: boolean) => string) | null = null;
  // 横幅位置:两条横幅之间的间距 vp(轻提示排在消息横幅下面时用它让开)
  static readonly GAP: number = 8;
  // 横幅顶端离状态栏下沿的间距 vp:只留一线,横幅紧贴在摄像头下面
  static readonly TOP_GAP: number = 1;
  private static readonly EXIT_MS: number = 230;        // 退场动画时长,播完才摘掉节点
  private static readonly FALLBACK_BAR_VP: number = 40; // 状态栏高度还没取到时的估计值 vp
  private static statusBarPx: number = -1;              // 状态栏高度 px;-1 = 还没取到
  private static insetsLoading: boolean = false;
  private static sideNav: boolean = false;              // 当前页面左边有没有侧边导航(见 setSideNav)

  // ---------- 登记 ----------
  static attach(ui: UIContext): void {
    Notice.ensurePersist();
    Notice.ui = ui;
    Phone.setHostUi(ui);   // 电脑上点"打电话"时的说明框要挂在当前页面上(见 Phone.dialOnPc)
    Notice.loadInsets();
  }

  static setContext(ctx: common.UIAbilityContext): void {
    Notice.ctx = ctx;
  }

  // 当前登记的页面(业务层在页面之外触发提示/拨号时用它;没有页面时为 null)
  static hostUi(): UIContext | null {
    return Notice.ui;
  }

  static setForeground(front: boolean): void {
    Notice.foreground = front;
  }

  // 当前显示的页面左边有没有侧边导航(老人端 / 家人端的页签页在宽屏时有,进页面时登记 true、离开时 false)。
  // 有的话横幅让开导航栏那一条(见 sidePad),不然横幅会盖住导航栏最上面的项,点不了
  static setSideNav(on: boolean): void {
    Notice.sideNav = on;
  }

  // 横幅左边要让出的宽度(vp):宽屏 + 当前页面有侧边导航时 = 导航栏的宽度(common/Dash 的 SideNav:大屏 188、中屏 88),其余是 0
  private static sidePad(): number {
    const w: number = Fit.areaW();
    if (!Notice.sideNav || w < Fit.BREAK_MD) {
      return 0;
    }
    return fx(w >= Fit.BREAK_LG ? 188 : 88);
  }

  // 切到别的页面时把"用药提醒"横幅收起(2026-12-20 用户要求:吃药提醒不要挡着点其他页面)。
  // 只收提醒这一种,排队的提醒也丢掉 —— 它们都已经进了系统通知中心,首页的吃药卡上也看得到;紧急告警、来电照旧留在顶部
  static dismissReminders(): void {
    const d: NoticeData | null = Notice.msgSlot.data;
    if (d !== null && d.kind === 'reminder') {
      Notice.closeSlot(Notice.ui, Notice.msgSlot);
      Notice.next();
    }
    Notice.queue = Notice.queue.filter((q: NoticeData): boolean => q.kind !== 'reminder');
  }

  // 家人端切换查看的老人时调用:收起"不是当前这位老人"的消息横幅(排着队的也丢掉),它们都已经进了消息中心。
  // keep = 这一条要不要留着;没说是哪位老人的横幅(elderId 为空)由调用方决定,通常留着
  static dismissMessagesUnless(keep: (d: NoticeData) => boolean): void {
    Notice.queue = Notice.queue.filter((q: NoticeData): boolean => keep(q));
    const d: NoticeData | null = Notice.msgSlot.data;
    if (d !== null && !keep(d)) {
      Notice.closeSlot(Notice.ui, Notice.msgSlot);
      Notice.next();
    }
  }

  // 老人端收到用药提醒时,横幅弹出同时要做的语音播报
  static setReminderHandler(h: ((text: string) => void) | null): void {
    Notice.reminderHandler = h;
  }

  // 来电/呼救横幅上"回拨"要拨的号码(由业务层按消息来源判断该拨给谁),没有可拨号码返回 ''
  static setBackHandler(h: ((m: CmdMessage) => string) | null): void {
    Notice.backHandler = h;
  }

  // 用药提醒横幅上"已吃药"按钮要做的事(由老人端登记):
  // dry = true 只问"现在有没有该吃的药"(返回 '' = 有,才显示按钮);
  // dry = false 直接给现在该吃的那顿药打卡,返回 '' = 打卡成功,否则是没打成的原因(提示给用户)
  static setTakeHandler(h: ((dry: boolean) => string) | null): void {
    Notice.takeHandler = h;
  }

  // 两个跨启动保存的状态:通知授权是否问过、哪些消息已经提醒过(避免未读消息每次回首页都重弹)
  private static ensurePersist(): void {
    if (Notice.persisted) {
      return;
    }
    Notice.persisted = true;
    try {
      PersistentStorage.persistProp('notifiedMsgIds', new Array<string>());
    } catch (e) {
      // 单键失败不影响横幅显示
    }
    try {
      PersistentStorage.persistProp('noticeAsked', false);
    } catch (e) {
      // 同上
    }
  }

  // ---------- 系统通知授权 ----------
  static authorized(): boolean {
    Notice.ensurePersist();
    try {
      return notificationManager.isNotificationEnabledSync();
    } catch (e) {
      return false;
    }
  }

  // 首次申请通知授权。系统授权框只会出现一次:用户拒绝后再调用不会再弹(只返回失败),
  // 这时需要到系统通知设置里手动打开(见 openSettings)。
  static async ensureAuthorized(ctx: common.UIAbilityContext | null | undefined): Promise<boolean> {
    Notice.ensurePersist();
    if (Notice.authorized()) {
      return true;
    }
    if (ctx === null || ctx === undefined || (AppStorage.get('noticeAsked') as boolean) === true) {
      return false;
    }
    AppStorage.setOrCreate('noticeAsked', true);
    try {
      await notificationManager.requestEnableNotification(ctx);
      return true;
    } catch (e) {
      // 1600004 = 用户关闭了通知;其它错误码(服务抖动/弹窗已在显示)不算问过,下次还可以再申请
      if ((e as BusinessError).code !== 1600004) {
        AppStorage.setOrCreate('noticeAsked', false);
      }
      return false;
    }
  }

  // 打开本应用的系统通知设置(半模态),可开启通知、横幅、铃声等
  static async openSettings(): Promise<void> {
    let ctx: common.UIAbilityContext | null = Notice.ctx;
    if (ctx === null && Notice.ui !== null) {
      const host = Notice.ui.getHostContext();
      ctx = host as common.UIAbilityContext;
    }
    if (ctx === null || ctx === undefined) {
      return;
    }
    try {
      await notificationManager.openNotificationSettings(ctx);
    } catch (e) {
      Notice.toast(Notice.ui, '无法打开系统通知设置');
    }
  }

  // ---------- 对外入口 ----------
  // 轻提示(替代原来的底部 toast):只在页面顶部弹横幅,不进系统通知
  static toast(ui: UIContext | null, message: string, duration: number = 2400): void {
    if (ui === null) {
      return;
    }
    // 同一句提示还在显示:不重新弹一遍(连续触发只弹一次)
    const showing: NoticeData | null = Notice.toastSlot.data;
    if (showing !== null && showing.text === message) {
      return;
    }
    Notice.attach(ui);
    const d: NoticeData = new NoticeData();
    d.text = message;
    d.duration = duration;
    Notice.push(d);
  }

  // 生成一条"消息提醒"(会同时进系统通知中心),调用方可再补 actionLabel / onAction 后 push
  static make(title: string, text: string, kind: string, tag: string, duration: number): NoticeData {
    Notice.ensurePersist();
    const d: NoticeData = new NoticeData();
    d.title = title;
    d.text = text;
    d.kind = kind;
    d.tag = tag;
    d.duration = duration;
    d.toast = false;
    return d;
  }

  // 显示一条横幅;消息提醒类同时写进系统通知中心
  static push(d: NoticeData): void {
    if (!d.toast) {
      Notice.publish(d, 5000 + (Notice.seq++) % 30000);
    }
    const ui: UIContext | null = Notice.ui;
    // 不在页面内(或 App 在后台):只发系统通知,不弹页面横幅
    if (ui === null || !Notice.foreground) {
      return;
    }
    if (d.toast) {
      // 轻提示:有消息横幅时显示在它下方,否则占最上方;新的直接顶替旧的,不排队
      Notice.closeSlot(ui, Notice.toastSlot);
      Notice.open(ui, d, Notice.toastSlot,
        Notice.msgSlot.data !== null ? Notice.cardHeight(Notice.msgSlot.data) + Notice.GAP : 0);
      return;
    }
    const showing: NoticeData | null = Notice.msgSlot.data;
    if (showing !== null && showing.duration <= 0 && showing.kind !== 'sos' && d.kind !== 'sos') {
      // 正在显示的那条不会自己收起:后来的直接顶替它(它已经进了消息中心,不会丢)。
      // 不顶替的话新消息会一直压在队列里,要等用户把上一条滑走才看得见
      Notice.closeSlot(ui, Notice.msgSlot);
      Notice.openMessage(ui, d);
      return;
    }
    if (Notice.msgSlot.data !== null) {
      // 已有消息横幅在显示:后来的排队(最多留 3 条,再多的丢弃最早的)
      Notice.queue.push(d);
      if (Notice.queue.length > 3) {
        Notice.queue.shift();
      }
      return;
    }
    Notice.openMessage(ui, d);
  }

  // 只发系统通知(不弹页面横幅):用于当前没有页面接住消息时,提醒仍要出现在通知中心/系统横幅
  static systemNotify(title: string, text: string, kind: string, tag: string): void {
    const d: NoticeData = Notice.make(title, text, kind, tag, 0);
    Notice.publish(d, 5000 + (Notice.seq++) % 30000);
  }

  // 跨设备消息(来电/用药提醒/紧急告警/用药打卡/周报):统一走顶部横幅 + 系统通知。
  // 居家传感器(燃气 / 明火)发来的消息已经下线:另一台设备还是旧版时可能转来这种消息,这里不再弹
  // 同一条消息只弹一次:进主页时"查未读"触发的 @Watch 和紧跟着的手动补弹会前后各调到这里一次,
  // 第二次会排进队列、等第一条收起后再弹一遍,所以已经提醒过的直接跳过
  // elderId = 这条消息说的是哪位老人('' = 不知道):记在横幅上,家人端切换老人时据此收起另一位老人的横幅
  static incoming(m: CmdMessage, elderId: string = ''): void {
    if (m.fromRole === 'sensor') {
      return;
    }
    if (m.id.length > 0 && Notice.wasNotified(m.id)) {
      return;
    }
    Notice.remember(m.id);
    const urgent: boolean = m.kind === 'sos';
    const title: string = Notice.titleOf(m.kind);
    const tag: string = `来自:${m.fromName}`;
    // 停留时间 0 = 不按时间自动收起:一直留在顶部,往上滑才消失(紧急告警也一样,不会被后来的消息顶掉)
    const d: NoticeData = Notice.make(title, m.text, m.kind, tag, 0);
    d.elderId = elderId;
    d.onTap = (): void => {
      Notice.openMessages();
    };
    const back: ((msg: CmdMessage) => string) | null = Notice.backHandler;
    if ((urgent || m.kind === 'call') && back !== null) {
      // 来电/呼救:给一个"回拨"入口,拨对方的号码(老人打来的拨老人,家人打来的拨家人)
      const num: string = back(m);
      if (num.length > 0) {
        d.actionLabel = '回拨';
        d.onAction = (): void => {
          Phone.dial(num).then((r: PhoneResult): void => {
            if (!r.ok) {
              Notice.toast(Notice.ui, r.tip);
            }
          });
        };
      }
    }
    // 老人端收到用药提醒:同步语音播报现在该吃的药
    const speak: ((text: string) => void) | null = Notice.reminderHandler;
    if (m.kind === 'reminder' && speak !== null) {
      speak(m.text);
    }
    // 提醒条上直接带"已吃药":老人点一下就给现在该吃的那顿药打卡,不用再找用药页
    const take: ((dry: boolean) => string) | null = Notice.takeHandler;
    if (m.kind === 'reminder' && take !== null && take(true).length === 0) {
      d.actionLabel = '已吃药';
      d.onAction = (): void => {
        const why: string = take(false);
        if (why.length > 0) {
          Notice.toast(Notice.ui, why, 2000);
        }
      };
    }
    Notice.push(d);
  }

  static titleOf(kind: string): string {
    if (kind === 'call') { return '来电提醒'; }
    if (kind === 'sos') { return '紧急告警'; }
    if (kind === 'reminder') { return '用药提醒'; }
    if (kind === 'medTaken') { return '用药打卡'; }
    if (kind === 'report') { return '收到健康周报'; }
    return '新消息';
  }

  static iconOf(kind: string): string {
    if (kind === 'call') { return 'phone'; }
    if (kind === 'sos') { return 'alert'; }
    if (kind === 'reminder') { return 'pill'; }
    if (kind === 'medTaken') { return 'check'; }
    if (kind === 'report') { return 'file'; }
    if (kind === 'sms') { return 'chat'; }
    return 'bell';
  }

  // 这条消息是否已经提醒过(未读消息每次回首页只弹一次横幅)
  static wasNotified(id: string): boolean {
    Notice.ensurePersist();
    return ((AppStorage.get('notifiedMsgIds') as string[]) ?? []).includes(id);
  }

  // ---------- 横幅交互(卡片内调用) ----------
  static tap(d: NoticeData): void {
    Notice.activate(d, true);
  }

  static runAction(d: NoticeData): void {
    Notice.activate(d, false);
  }

  static dismiss(d: NoticeData): void {
    const slot: NoticeSlot | null = Notice.slotOf(d);
    if (slot !== null) {
      Notice.closeSlot(Notice.ui, slot);
      Notice.next();
    }
  }

  // ---------- 私有 ----------
  private static slotOf(d: NoticeData): NoticeSlot | null {
    if (Notice.msgSlot.data === d) {
      return Notice.msgSlot;
    }
    return Notice.toastSlot.data === d ? Notice.toastSlot : null;
  }

  // 点击卡片 / 点卡片上的按钮:先收起横幅,再执行动作
  private static activate(d: NoticeData, isTap: boolean): void {
    const slot: NoticeSlot | null = Notice.slotOf(d);
    if (slot === null) {
      return;
    }
    const cb: (() => void) | null = isTap ? d.onTap : d.onAction;
    Notice.closeSlot(Notice.ui, slot);
    Notice.next();
    if (cb !== null) {
      cb();
    }
  }

  private static remember(id: string): void {
    if (id.length === 0) {
      return;
    }
    const list: string[] = (AppStorage.get('notifiedMsgIds') as string[]) ?? [];
    if (list.includes(id)) {
      return;
    }
    AppStorage.setOrCreate('notifiedMsgIds', [id].concat(list).slice(0, 300));
  }

  private static openMessages(): void {
    const ui: UIContext | null = Notice.ui;
    if (ui === null) {
      return;
    }
    try {
      ui.getRouter().pushUrl({ url: 'pages/MessageCenter' }, (err: BusinessError): void => {
      });
    } catch (e) {
      // 页面栈异常时忽略
    }
  }

  // 系统通知:未授权时静默跳过(页面横幅照常显示)。
  // 前台走"其他类型"渠道(只进通知中心,不弹系统横幅),后台走"社交通讯"渠道(系统横幅 + 铃声)。
  // 3 秒内标题和正文都相同的通知只发一条(安防告警会由两个入口各发一次)
  private static lastTitle: string = '';
  private static lastText: string = '';
  private static lastTs: number = 0;

  private static async publish(d: NoticeData, id: number): Promise<void> {
    if (!Notice.authorized()) {
      return;
    }
    const now: number = Date.now();
    if (d.title === Notice.lastTitle && d.text === Notice.lastText && now - Notice.lastTs < 3000) {
      return;
    }
    Notice.lastTitle = d.title;
    Notice.lastText = d.text;
    Notice.lastTs = now;
    const ctx: common.UIAbilityContext | null = Notice.ctx;
    try {
      const req: notificationManager.NotificationRequest = {
        id: id,
        notificationSlotType: Notice.foreground
          ? notificationManager.SlotType.OTHER_TYPES
          : notificationManager.SlotType.SOCIAL_COMMUNICATION,
        content: {
          contentType: notification.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
          normal: {
            title: d.title.length > 0 ? d.title : '颐养四季',
            text: d.text,
            additionalText: d.tag
          }
        },
        tapDismissed: true
      };
      if (ctx !== null) {
        req.wantAgent = await Notice.agent(ctx);
      }
      await notificationManager.publish(req);
    } catch (e) {
      // 通知被关闭或系统限制:静默
    }
  }

  // 点系统通知回到 App 并打开消息中心
  private static async agent(ctx: common.UIAbilityContext): Promise<WantAgent | undefined> {
    try {
      const info: wantAgent.WantAgentInfo = {
        wants: [{
          bundleName: ctx.abilityInfo.bundleName,
          abilityName: ctx.abilityInfo.name,
          parameters: { targetPage: 'messages' }
        }],
        operationType: wantAgent.OperationType.START_ABILITY,
        requestCode: 0,
        wantAgentFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
      };
      return await wantAgent.getWantAgent(info);
    } catch (e) {
      return undefined;
    }
  }

  // 消息横幅显示在最上方:先把占着上方位置的轻提示收掉
  private static openMessage(ui: UIContext, d: NoticeData): void {
    Notice.closeSlot(ui, Notice.toastSlot);
    Notice.open(ui, d, Notice.msgSlot, 0);
  }

  // 取状态栏高度(横幅要让开它)。只取一次缓存起来;取不到就按估计值算
  private static loadInsets(): void {
    const ctx: common.UIAbilityContext | null = Notice.ctx;
    if (Notice.statusBarPx >= 0 || Notice.insetsLoading || ctx === null) {
      return;
    }
    Notice.insetsLoading = true;
    window.getLastWindow(ctx).then((w: window.Window): void => {
      const area: window.AvoidArea = w.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      Notice.statusBarPx = Math.max(0, area.topRect.height);
      Notice.insetsLoading = false;
      // 状态栏和摄像头挖孔的位置记进日志:横幅要贴在摄像头下面,换机型时靠它核对
      hilog.info(0x0000, 'YianNotice', 'status bar top=%{public}dpx', Notice.statusBarPx);
      try {
        const cut: window.AvoidArea = w.getWindowAvoidArea(window.AvoidAreaType.TYPE_CUTOUT);
        hilog.info(0x0000, 'YianNotice', 'cutout top=%{public}dpx rectTop=%{public}d rectLeft=%{public}d rectW=%{public}d visible=%{public}s',
          cut.topRect.height, cut.topRect.top, cut.topRect.left, cut.topRect.width, `${cut.visible}`);
      } catch (e) {
        // 个别系统不提供挖孔信息:按状态栏高度算
      }
    }).catch((): void => {
      Notice.insetsLoading = false;
    });
  }

  // 一条横幅的高度(vp):轻提示要排在它下面,不能被它压住。挂到页面上后量到的是实际高度,量到之前先估算
  private static cardHeight(d: NoticeData): number {
    if (d.cardH > 0) {
      return d.cardH;
    }
    if (d.title.length === 0) {
      return 27 + Math.ceil(d.text.length / 18) * fs(20);
    }
    const actionW: number = d.actionLabel.length > 0 ? d.actionLabel.length * fs(13) + 28 : 0;
    const charsPerLine: number = Math.max(8, Math.floor((d.hostWidth - 20 - 24 - fs(40) - 12 - actionW - 12) / fs(14)));
    const lines: number = Math.min(3, Math.max(1, Math.ceil(d.text.length / charsPerLine)));
    const bodyH: number = fs(15) * 1.4 + 3 + lines * fs(20);
    // 不自动收起的横幅底部多一行"上滑关闭"的小字
    return 26 + Math.max(fs(40), bodyH) + (d.duration <= 0 ? fs(10) * 1.4 + 5 : 3);
  }

  // 屏幕宽度 vp(横幅占满一行);取不到时按常见手机宽度算
  private static screenWidthVp(ui: UIContext): number {
    try {
      return ui.px2vp(display.getDefaultDisplaySync().width);
    } catch (e) {
      return 360;
    }
  }

  // 横幅挂在页面之上的一层浮层(OverlayManager):切换页面、弹出半屏面板都压不住它。
  // 浮层里的节点默认居中,所以 NoticeCard 的根节点铺满浮层再把卡片顶到上边;
    // 这里先按"浮层顶端在窗口最顶端"预留状态栏高度,卡片挂上去量到实际位置后再修正(见 NoticeCard.measureTop)。
    // topPad 不含上方横幅让出的距离(extra),这样上方横幅收起、extra 归零后量的结果照样是对的
    private static open(ui: UIContext, d: NoticeData, slot: NoticeSlot, extra: number): void {
      Notice.loadInsets();
      const barVp: number = Notice.statusBarPx > 0 ? ui.px2vp(Notice.statusBarPx) : Notice.FALLBACK_BAR_VP;
      d.topPad = barVp + Notice.TOP_GAP;
    d.extra = extra;
    d.hostWidth = Notice.screenWidthVp(ui) - Notice.sidePad();
    d.sidePad = Notice.sidePad();
    const content: ComponentContent<NoticeData> = new ComponentContent<NoticeData>(ui, noticeBuilder, d);
    slot.data = d;
    slot.content = content;
    try {
      ui.getOverlayManager().addComponentContent(content);
    } catch (e) {
      Notice.openAsDialog(ui, d, slot);
      return;
    }
    Notice.arm(ui, d, slot);
  }

  // 停留时间 > 0 的横幅:到时自动收起并显示下一条;停留时间为 0 的不设定时器,等用户往上滑
  private static arm(ui: UIContext, d: NoticeData, slot: NoticeSlot): void {
    if (d.duration <= 0) {
      return;
    }
    slot.timerId = setTimeout((): void => {
      Notice.closeSlot(ui, slot);
      Notice.next();
    }, d.duration);
  }

  // 兜底(浮层不可用时):退回顶部弹窗的方式显示,同样让开状态栏
  // (卡片自己量出弹窗顶端的位置再留出状态栏高度,所以这里不再额外加偏移)
  private static openAsDialog(ui: UIContext, d: NoticeData, slot: NoticeSlot): void {
    const content: ComponentContent<NoticeData> = slot.content as ComponentContent<NoticeData>;
    d.asDialog = true;
    const opts: promptAction.BaseDialogOptions = {
      alignment: DialogAlignment.Top,
      offset: { dx: 0, dy: 0 },
      isModal: false,
      autoCancel: false,
      maskColor: Color.Transparent,
      transition: TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: -60 }))
        .animation({ duration: 200 })
    };
    ui.getPromptAction().openCustomDialog(content, opts).then((): void => {
      if (slot.content !== content) {
        // 打开期间已经被顶掉:现在才真正显示出来,立即关掉
        try {
          ui.getPromptAction().closeCustomDialog(content).catch((): void => {
          });
        } catch (e) {
          // 忽略
        }
        Notice.discard(content);
        return;
      }
      Notice.arm(ui, d, slot);
    }).catch((): void => {
      // 页面正在切换等导致顶部横幅没能弹出:丢弃这一条,改用系统自带的提示兜底,继续显示后面的
      if (slot.content === content) {
        slot.data = null;
        slot.content = null;
        Notice.discard(content);
        Notice.fallback(ui, d);
        Notice.next();
      }
    });
  }

  // 顶部横幅没能弹出时的兜底(极少见):退回系统自带的小提示,保证该看到的提示不会丢
  private static fallback(ui: UIContext, d: NoticeData): void {
    try {
      ui.getPromptAction().showToast({
        message: d.title.length > 0 ? `${d.title}:${d.text}` : d.text,
        duration: Math.min(d.duration, 3500)
      });
    } catch (e) {
      // 界面尚未就绪:忽略
    }
  }

  // ui 可能为空(只是防御):没有界面时只清空记录
  private static closeSlot(ui: UIContext | null, slot: NoticeSlot): void {
    if (slot.timerId >= 0) {
      clearTimeout(slot.timerId);
      slot.timerId = -1;
    }
    const d: NoticeData | null = slot.data;
    const content: ComponentContent<NoticeData> | null = slot.content;
    slot.data = null;
    slot.content = null;
    if (slot === Notice.msgSlot) {
      Notice.restack();
    }
    if (ui === null || content === null || d === null) {
      return;
    }
    if (d.exit !== null) {
      d.exit();   // 先播退场动画
    }
    const host: UIContext = ui;
    const viaDialog: boolean = d.asDialog;
    setTimeout((): void => {
      try {
        if (viaDialog) {
          host.getPromptAction().closeCustomDialog(content).catch((): void => {
          });
        } else {
          host.getOverlayManager().removeComponentContent(content);
        }
      } catch (e) {
        // 还没挂上等情况:忽略
      }
      Notice.discard(content);
    }, Notice.EXIT_MS);
  }

  // 等收起动画播完再释放卡片节点
  private static discard(content: ComponentContent<NoticeData>): void {
    setTimeout((): void => {
      try {
        content.dispose();
      } catch (e) {
        // 已释放
      }
    }, 800);
  }

  // 消息横幅位置空出来了:显示排队的下一条
  private static next(): void {
    if (Notice.msgSlot.data !== null || Notice.queue.length === 0) {
      return;
    }
    const ui: UIContext | null = Notice.ui;
    if (ui === null) {
      Notice.queue = [];
      return;
    }
    const d: NoticeData | undefined = Notice.queue.shift();
    if (d !== undefined) {
      Notice.openMessage(ui, d);
    }
  }

  // 上方的消息横幅收起了:原来排在它下面的轻提示上移,回到紧贴状态栏的位置
  private static restack(): void {
    const t: NoticeData | null = Notice.toastSlot.data;
    if (t === null || t.extra === 0 || t.shift === null) {
      return;
    }
    t.extra = 0;
    t.shift(0);
  }
}
