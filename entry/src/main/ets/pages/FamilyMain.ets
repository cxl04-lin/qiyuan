// 家人模式容器:5个Tab(总览/养生/告警/报告/我的),常规字号
// 来电/用药提醒/紧急告警/周报改为页面顶部横幅 + 系统通知(见 common/Notice),不再使用需要点"知道了"的底部弹层
// 多端:窗口够宽(≥ 600vp:折叠屏展开 / 平板 / 电脑窗口)时,导航挪到左边一栏(common/Dash 的 SideNav),
// 内容区铺满、各页走自己的大屏版式;手机竖屏还是底部胶囊栏。断点见 common/FitScale
// 2026-12-18 起 App 以养生为主,页签顺序是 总览 / 养生 / 告警 / 报告 / 我的(下标见 common/TabIx,别写数字)
import { router } from '@kit.ArkUI';
import { C, fx } from '../common/Theme';
import { Store } from '../common/Store';
import { CmdMessage } from '../common/Model';
import { Notice } from '../common/Notice';
import { TabIx } from '../common/TabIx';
import { Ic } from '../common/Ui';
import { FamilyOverview } from '../views/FamilyOverview';
import { CareView } from '../views/CareView';
import { AlertCenter } from '../views/AlertCenter';
import { ReportView } from '../views/ReportView';
import { SettingsView } from '../views/SettingsView';
import { Fit, FitFrame } from '../common/Fit';
import { NavItem, SideNav } from '../common/Dash';
import { GlowTop, watchSysTop } from '../common/Kit';
import { Appearance } from '../common/Appearance';

// 左侧边栏的导航项(宽屏时用),顺序就是页签下标(TabIx)。加页签要改三处:这里加一行、下面 Tabs 里加一个 TabContent、tabItem 里加一格。
// 二级页的侧边导航也用它(export 给它们引)
export const NAV_ITEMS: NavItem[] = [
  { icon: 'home', label: '总览' },
  { icon: 'leaf', label: '养生' },
  { icon: 'bell', label: '告警' },
  { icon: 'chart', label: '报告' },
  { icon: 'sliders', label: '我的' }
];

@Entry
@Component
struct FamilyMain {
  @StorageLink('familyTab') familyTab: number = 0;
  // 多端:页面可用宽度(vp)。够宽时导航在左边一栏,不够宽时在底部(FitFrame 量到尺寸后写进来)
  @StorageLink('fitAreaW') areaW: number = 0;
  // 屏幕底部手势条的避让区高度(vp,common/Kit 的 watchSysTop 量的;没有手势条的设备是 0):只用来判断这台设备有没有手势条(见 barGap)
  @StorageLink('navBottom') navBottom: number = 0;

  // 宽屏(≥ 600vp):导航放左边。读的是订阅着的 areaW,窗口变宽 / 变窄(旋转、分屏、拖拽电脑窗口)时这一层会重画
  private wide(): boolean {
    return this.areaW >= Fit.BREAK_MD;
  }

  // 胶囊底边离屏幕底边多远(vp),和老人端底栏一致:有手势条的系统留 20(手势条只贴着底边 10vp 左右),没有手势条的设备留 12。
  // 别按系统报的避让区(navBottom,Mate 60 Pro 上有 55vp)整块让开——那样底栏会高出一大截
  private barGap(): number {
    return fx(this.navBottom > 0 ? 20 : 12);
  }

  // 底部页签栏占的高度(vp):胶囊 70 + 底下的间隙 barGap
  private barH(): number {
    return fx(70) + this.barGap();
  }
  @StorageLink('popupMessage') @Watch('onPopup') popupMessage: string = '';
  @StorageLink('pendingPage') @Watch('onPendingPage') pendingPage: string = '';   // 点击系统通知后要打开的页面
  private pollTimer: number = -1;

  aboutToAppear(): void {
    Store.init();
    // 家人端按设置里选的那档显示(老人端固定浅色,见 common/Appearance)
    Appearance.setElderLook(false);
    Notice.attach(this.getUIContext());
    // 这一页在宽屏时左边有侧边导航:横幅要让开它(见 Notice.setSideNav)
    Notice.setSideNav(true);
    // 量一下状态栏的高度:页签页顶上的光晕要补到状态栏下面(见下面的 GlowTop)
    watchSysTop(this.getUIContext());
    // 来电/呼救横幅上的"回拨":按消息来源拨对方的号码
    Notice.setBackHandler((m: CmdMessage): string => Store.callbackNumber(m));
    // "已吃药"按钮和用药语音播报只有老人端才有:同一台手机从老人端切到家人端时把它们清掉
    Notice.setTakeHandler(null);
    Notice.setReminderHandler(null);
    Store.checkIncoming();
    this.onPopup();   // 值可能与上次相同,@Watch 不触发,这里手动补一次
    this.onPendingPage();
    Store.pullActiveElderState();
    Store.pullSharedReports();  // 拉取其他家人账号分享的周报
    this.startLivePoll();
  }

  // 点击系统通知回到 App:打开消息中心
  onPendingPage(): void {
    if (this.pendingPage !== 'messages') {
      return;
    }
    AppStorage.setOrCreate('pendingPage', '');
    router.pushUrl({ url: 'pages/MessageCenter' });
  }

  // 回到这一页 / 离开这一页(进了二级页):告诉提醒中心左边还有没有侧边导航,横幅好让位(见 Notice.setSideNav)
  onPageShow(): void {
    Notice.setSideNav(true);
  }

  onPageHide(): void {
    Notice.setSideNav(false);
  }

  aboutToDisappear(): void {
    Notice.setSideNav(false);
    if (this.pollTimer >= 0) {
      clearInterval(this.pollTimer);
      this.pollTimer = -1;
    }
  }

  private startLivePoll(): void {
    if (this.pollTimer >= 0) {
      clearInterval(this.pollTimer);
    }
    // 每 4 秒静默拉取当前查看老人的最新实时健康/用药/告警状态,并补传之前没送到后台的周报
    this.pollTimer = setInterval((): void => {
      Store.pullActiveElderState();
      Store.flushPendingReports();
    }, 4000);
  }

  onPopup(): void {
    if (this.popupMessage.length === 0) { return; }
    try {
      const m: CmdMessage = JSON.parse(this.popupMessage) as CmdMessage;
      if (m.toRole !== 'family') { return; }
      if (m.kind === 'report') {
        const myName: string = Store.familyName().trim();
        if (myName.length > 0 && m.fromName.indexOf(myName) >= 0) {
          return;
        }
      }
      // 正看着另一位老人时,那位老人的吃药打卡 / 提醒不弹横幅(切过去时在消息中心里能看到);紧急呼救 / 来电照弹
      if (m.kind !== 'sos' && m.kind !== 'call' && !Store.messageShownNow(m)) {
        return;
      }
      // 来电/用药提醒/紧急告警/用药打卡/周报:页面顶部横幅(点击查看、上滑关闭、不按时间自动收起)+ 系统通知
      Notice.incoming(m, Store.msgElderId(m));
    } catch (e) {
      // 非法报文忽略
    }
  }

  @Builder
  tabItem(icon: string, label: string, idx: number) {
    // 选中的页签整块是品牌浅底(圆角 18);这里用外边距把它卡在胶囊里(胶囊在栏的最上面 70 高,底下留 barGap 让开手势条)
    Column({ space: fx(4) }) {
      Ic({ name: icon, sz: fx(23), color: this.familyTab === idx ? C.WHITE : C.MUTED, sw: 2.2 })
      Text(label)
        .fontSize(fx(12.5))
        .fontWeight(this.familyTab === idx ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.familyTab === idx ? C.WHITE : C.MUTED)
    }
    .width('100%')
    .height(fx(58))
    .justifyContent(FlexAlign.Center)
    .borderRadius(fx(18))
    .backgroundColor(this.familyTab === idx ? C.PRIMARY : Color.Transparent)
    .margin({ top: fx(6), bottom: this.barGap() + fx(6) })
  }

  // 悬浮的白色胶囊底板,垫在透明的 Tabs 栏后面(贴在屏幕底部,底下留 barGap 让开手势条)
  @Builder
  barCapsule() {
    Row() {
      Column()
        .height(fx(70))
        .layoutWeight(1)
        .borderRadius(fx(24))
        .backgroundColor(C.BAR)
        .border({ width: 1, color: C.GLASS_LINE })
        .shadow({ radius: fx(26), color: 'rgba(20,80,68,0.12)', offsetY: fx(8) })
    }
    .width('100%')
    .padding({ left: fx(12), right: fx(12), bottom: this.barGap() })
    .hitTestBehavior(HitTestMode.None)
  }

  // Stack 里装的那几样:手机版的状态栏光晕、胶囊底板、页签内容(Tabs)。
  // 宽屏 / 手机两个 Stack 装的都是它(见 pageBody)
  @Builder
  tabsArea() {
    // 状态栏下面那一截光晕:页签页自己的光晕被 Tabs 裁到页面上沿为止,这里在 Tabs 外面、最底层补上
    // (同 ElderMain)。宽屏时左边是导航栏,不补
    if (!this.wide()) {
      GlowTop()
    }
    if (!this.wide()) {
      this.barCapsule()
    }
    Column() {
      Tabs({ barPosition: BarPosition.End, index: this.familyTab }) {
        TabContent() {
          FamilyOverview()
        }
        .tabBar(this.tabItem('home', '总览', TabIx.F_HOME))

        TabContent() {
          CareView()
        }
        .tabBar(this.tabItem('leaf', '养生', TabIx.F_CARE))

        TabContent() {
          AlertCenter()
        }
        .tabBar(this.tabItem('bell', '告警', TabIx.F_ALERT))

        TabContent() {
          ReportView()
        }
        .tabBar(this.tabItem('chart', '报告', TabIx.F_REPORT))

        TabContent() {
          SettingsView()
        }
        .tabBar(this.tabItem('sliders', '我的', TabIx.F_ME))
      }
      .width('100%')
      .layoutWeight(1)
      .barBackgroundColor(Color.Transparent)
      // 窄屏:栏高 = 胶囊 + 给手势条让的那块(垫在胶囊上);宽屏:Tabs 自己的栏收成 0 高(导航在左边,第二个参数 true = 不受最小高度限制)
      .barHeight(this.wide() ? 0 : this.barH(), true)
      .onChange((idx: number) => {
        this.familyTab = idx;
      })
    }
    .width('100%')
    .height('100%')
  }

  // 页面主体:外面套一层适配外框,平板上按屏幕放大(见下面的 build)。
  // 手机竖屏 = 底部胶囊栏 + 单栏;宽屏 = 左边 SideNav,内容区铺满(不居中限宽,各页自己按宽度排版)
  @Builder
  pageBody() {
    Row() {
      if (this.wide()) {
        SideNav({
          items: NAV_ITEMS,
          current: this.familyTab,
          role: 'family',
          name: Store.familyName(),
          onPick: (idx: number): void => {
            this.familyTab = idx;
          }
        })
      }
      // 放内容的那一层:宽屏 / 手机各写一个 Stack,里面装的是同一份(tabsArea)。两支只差两处属性 —— 高度怎么定、
      // 要不要往底部手势条区延伸;属性没法按条件加,所以只能分开写。
      // 2026-12-19 凌晨电脑模拟器上看到:这一层的高度用了 LayoutPolicy.matchParent 以后,它不再按 layoutWeight 拿
      // "导航栏以外剩下的宽度",而是按整个宽度排,右边被裁掉一截;所以宽屏这一支的高度仍是 100%
      if (this.wide()) {
        Stack({ alignContent: Alignment.Bottom }) {
          this.tabsArea()
        }
        .width('100%')
        .height('100%')
        .layoutWeight(1)
      } else {
        Stack({ alignContent: Alignment.Bottom }) {
          this.tabsArea()
        }
        .width('100%')
        .height(LayoutPolicy.matchParent)
        .layoutWeight(1)
        // 手机版:这一层的布局往下延伸进底部手势条那条区域(系统默认会把它从页面里扣掉 28vp),底栏才能真的贴到底边、
        // 离屏幕底边 barGap 那么高(同 ElderMain)。宽屏走上面那一支,不延伸。
        // 注意用的是 ignoreLayoutSafeArea(布局跟着延伸),不是 expandSafeArea(只扩绘制区域、子组件不动)
        .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.BOTTOM])
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C.BG)
  }

  build() {
    Column() {
      FitFrame() { this.pageBody() }
    }
    .width('100%')
    .height('100%')
  }
}
