// 老人模式容器:5个Tab(首页/养生/用药/健康/我的),底部是一条白色胶囊页签栏,5 个页签均匀排开
// 来电/用药提醒/紧急告警改为页面顶部横幅 + 系统通知(见 common/Notice),不再使用需要点"知道了"的底部弹层
// 底栏是自己画的(Tabs 自己的栏藏起来),页签内容还是各页自己的组件
// 2026-12-18 起 App 以养生为主,页签顺序是 首页 / 养生 / 用药 / 健康 / 我的(下标见 common/TabIx,别写数字)
// 同一天用户要求去掉底栏中间的红色紧急呼叫钮("直接五个图标正常放就行 然后放在底部"):紧急呼救的入口只剩桌面「紧急呼救」卡片
// (点一下直接通知家人并拨号,见 EntryAbility.applyCardTarget 的 sos)、"我的"里的紧急联系人、问助手
// 多端:窗口够宽(≥ 600vp:折叠屏展开 / 平板 / 电脑窗口)时,导航挪到左边一栏(common/Dash 的 SideNav),
// 内容区铺满、各页走自己的大屏版式;手机竖屏还是底部胶囊栏 + 单栏卡片。断点见 common/FitScale
import { router } from '@kit.ArkUI';
import { C, fx, shNone } from '../common/Theme';
import { Store } from '../common/Store';
import { CmdMessage } from '../common/Model';
import { Notice } from '../common/Notice';
import { SpeechPlayer } from '../common/SpeechPlayer';
import { TabIx } from '../common/TabIx';
import { Ic } from '../common/Ui';
import { ElderHome } from '../views/ElderHome';
import { CareView } from '../views/CareView';
import { MedView } from '../views/MedView';
import { HealthView } from '../views/HealthView';
import { SettingsView } from '../views/SettingsView';
import { Fit, FitFrame } from '../common/Fit';
import { NavItem, SideNav } from '../common/Dash';
import { GlowTop, watchSysTop } from '../common/Kit';
import { Appearance } from '../common/Appearance';

// 左侧边栏的导航项(宽屏时用)。加页签要改三处:这里加一行、下面 Tabs 里加一个 TabContent、底栏 tabBar 里加一格(手机版和宽屏的顺序一致)
export const NAV_ITEMS: NavItem[] = [
  { icon: 'home', label: '首页' },
  { icon: 'leaf', label: '养生' },
  { icon: 'pill', label: '用药' },
  { icon: 'heart', label: '健康' },
  { icon: 'user', label: '我的' }
];

// 底栏胶囊的高度(vp)
const BAR_PILL: number = 70;

@Entry
@Component
struct ElderMain {
  @StorageLink('elderTab') @Watch('onTabChange') elderTab: number = 0;
  @StorageLink('popupMessage') @Watch('onPopup') popupMessage: string = '';
  @StorageLink('medRemindNoVoice') @Watch('onNoVoice') medRemindNoVoice: boolean = false;
  @StorageLink('pendingPage') @Watch('onPendingPage') pendingPage: string = '';   // 点击系统通知后要打开的页面
  @StorageLink('cardTip') @Watch('onCardTip') cardTip: string = '';   // 桌面卡片「已吃药」的打卡结果,进页面后弹提示
  // 两台真机:和家人的手机重新连上时去后台对齐一次(断开期间家人改的联系人/处理的告警没推过来)
  @StorageLink('mqttConnected') @Watch('onMqttChange') mqttConnected: boolean = false;
  // 多端:页面可用宽度(vp)。够宽时导航在左边一栏,不够宽时在底部(FitFrame 量到尺寸后写进来)
  @StorageLink('fitAreaW') areaW: number = 0;
  // 屏幕底部手势条的避让区高度(vp,common/Kit 的 watchSysTop 量的;没有手势条的设备是 0):只用来判断这台设备有没有手势条(见 barGap)
  @StorageLink('navBottom') navBottom: number = 0;
  private alignTimer: number = -1;   // 定时去后台对齐家人手机上的改动(设置/联系人/已处理的告警)

  // 宽屏(≥ 600vp):导航放左边。读的是订阅着的 areaW,窗口变宽 / 变窄(旋转、分屏、拖拽电脑窗口)时这一层会重画
  private wide(): boolean {
    return this.areaW >= Fit.BREAK_MD;
  }

  // 胶囊底边离屏幕底边多远(vp)。有手势条的系统留 20:手势条本身只贴着底边 10vp 左右,20 正好落在它上面;
  // 没有手势条的设备留 12。别按系统报的手势条避让区(navBottom,Mate 60 Pro 上有 55vp)整块让开——
  // 2026-12-18 试过,底栏比原来还高了 11vp,而用户本来就嫌它"太上面了"
  private barGap(): number {
    return fx(this.navBottom > 0 ? 20 : 12);
  }

  // 底栏占的高度(vp):胶囊 + 底下的间隙,页面内容给它让出这么多
  private barH(): number {
    return fx(BAR_PILL) + this.barGap();
  }

  aboutToAppear(): void {
    Store.init();
    // 老人端固定浅色(2026-12-20 用户要求):不管设置里存的是哪档、系统是不是深色,老人端的主页面都是浅色
    Appearance.setElderLook(true);
    Notice.attach(this.getUIContext());
    // 这一页在宽屏时左边有侧边导航:提醒横幅要让开它(见 Notice.setSideNav)
    Notice.setSideNav(true);
    // 量一下状态栏的高度:页签页顶上的光晕要补到状态栏下面(见下面的 GlowTop)
    watchSysTop(this.getUIContext());
    // 老人端:用药提醒横幅弹出时同步语音播报
    Notice.setReminderHandler((text: string): void => {
      Store.speakMedReminder(text);
    });
    // 来电/呼救横幅上的"回拨":按消息来源拨对方的号码
    Notice.setBackHandler((m: CmdMessage): string => Store.callbackNumber(m));
    // 用药提醒横幅上的"已吃药":有该吃的药才显示按钮,点一下给现在这一顿打卡
    Notice.setTakeHandler((dry: boolean): string => {
      if (dry) {
        return Store.dueMedication() === null ? '今天的药都吃完了' : '';
      }
      return Store.takeDueNow();
    });
    Store.checkIncoming();
    this.onPopup();   // 值可能与上次相同,@Watch 不触发,这里手动补一次
    this.onPendingPage();
    this.onCardTip();
    this.onNoVoice();
    Store.alignWithFamily();   // 两台真机:跟上家人手机上的改动(只有一台手机时后台是本机传的,直接跳过)
    // 推送偶尔会错过(老人端退到后台断开的那几下):之后每隔几秒再看一眼后台,家人改的设置、联系人迟早会补上。
    // 顺便把昨天的服药打卡清掉:页面一直开着过了半夜,"今日用药"也要回到 0
    this.alignTimer = setInterval((): void => {
      Store.alignWithFamily();
      Store.rollMedDay();
    }, 8000);
  }

  // 两台真机:回到这个页面、从后台回到前台时再对齐一次(退到后台期间收不到家人端的推送)
  onPageShow(): void {
    Store.alignWithFamily();
    Notice.setSideNav(true);
  }

  // 切到别的页面(底栏 / 侧边导航换了页签,或者跳进了二级页):
  //   ① 正在念的语音提醒立刻停掉(2026-12-18 用户要求:切到其他页面取消语音提醒;2026-12-20 又说"立刻停止,不要延迟");
  //   ② 顶上的"用药提醒"横幅收起(2026-12-20 用户要求:吃药提醒不要挡着点其他页面)—— 它已经进了系统通知中心,
  //      首页的吃药卡上也看得到;紧急告警、来电这些横幅不动,还是往上滑才消失
  onTabChange(): void {
    SpeechPlayer.stop();
    Notice.dismissReminders();
  }

  onPageHide(): void {
    SpeechPlayer.stop();
    Notice.dismissReminders();
    Notice.setSideNav(false);
  }

  onMqttChange(): void {
    if (this.mqttConnected) {
      Store.alignWithFamily();
    }
  }

  // 桌面卡片点「已吃药」后 App 才打开:打卡已经完成,这里把结果提示出来(App 已在运行时由 @Watch 触发)
  onCardTip(): void {
    if (this.cardTip.length === 0) {
      return;
    }
    const tip: string = this.cardTip;
    AppStorage.setOrCreate('cardTip', '');
    Notice.toast(this.getUIContext(), tip);
  }

  // 点击系统通知回到 App:打开消息中心
  onPendingPage(): void {
    if (this.pendingPage !== 'messages') {
      return;
    }
    AppStorage.setOrCreate('pendingPage', '');
    router.pushUrl({ url: 'pages/MessageCenter' });
  }

  // 桌面卡片触发的吃药提醒没连上语音服务时,老人端补一条文字提示(卡片入口自己没有页面可弹提示)
  onNoVoice(): void {
    if (this.medRemindNoVoice) {
      this.medRemindNoVoice = false;
      Notice.toast(this.getUIContext(), '语音服务未连上,已改为文字提醒');
    }
  }

  onPopup(): void {
    if (this.popupMessage.length === 0) { return; }
    try {
      const m: CmdMessage = JSON.parse(this.popupMessage) as CmdMessage;
      if (m.toRole !== 'elder') { return; }
      // 来电/用药提醒/紧急告警/用药打卡:页面顶部横幅(点击查看、上滑关闭、不按时间自动收起)+ 系统通知
      Notice.incoming(m);
    } catch (e) {
      // 非法报文忽略
    }
  }

  aboutToDisappear(): void {
    Notice.setSideNav(false);
    if (this.alignTimer >= 0) {
      clearInterval(this.alignTimer);
      this.alignTimer = -1;
    }
  }

  // 底栏里的一格:选中的页签是一块实心的薄荷胶囊,图标和字都翻白(一整屏里最"重"的一块)
  @Builder
  tabItem(icon: string, label: string, idx: number) {
    Column({ space: fx(4) }) {
      Ic({ name: icon, sz: fx(23), color: this.elderTab === idx ? C.WHITE : C.MUTED, sw: 2.2 })
      Text(label)
        .fontSize(fx(14))
        .fontWeight(FontWeight.Bold)
        .fontColor(this.elderTab === idx ? C.WHITE : C.MUTED)
        .maxLines(1)
    }
    .layoutWeight(1)
    .height(fx(58))
    .justifyContent(FlexAlign.Center)
    .borderRadius(fx(19))
    .backgroundColor(this.elderTab === idx ? C.PRIMARY : Color.Transparent)
    .shadow(this.elderTab === idx ? {
      radius: fx(14), color: 'rgba(18,150,128,0.30)', offsetY: fx(5)
    } : shNone())
    .onClick(() => {
      this.elderTab = idx;
    })
  }

  // 底栏:贴在屏幕最下面的磨砂胶囊(半透明白 + 1px 白高光边),5 个页签均匀排开
  // (2026-12-18 用户要求去掉中间的紧急呼叫钮、整条放到最底部)。
  // 胶囊底下留 barGap 那一点(让开手势条);外层 Stack 是底对齐的,所以这条胶囊一直贴在屏幕底部
  @Builder
  tabBar() {
    Row() {
      Row() {
        this.tabItem('home', '首页', TabIx.E_HOME)
        this.tabItem('leaf', '养生', TabIx.E_CARE)
        this.tabItem('pill', '用药', TabIx.E_MED)
        this.tabItem('heart', '健康', TabIx.E_HEALTH)
        this.tabItem('user', '我的', TabIx.E_ME)
      }
      .width('100%')
      .height(fx(BAR_PILL))
      .padding(fx(6))
      .borderRadius(fx(26))
      .backgroundColor(C.BAR)
      .border({ width: 1, color: C.GLASS_LINE })
      .shadow({ radius: fx(26), color: 'rgba(20,80,68,0.12)', offsetY: fx(8) })
    }
    .width('100%')
    .padding({ left: fx(12), right: fx(12) })
    .margin({ bottom: this.barGap() })
  }

  // Stack 里装的那几样:手机版的状态栏光晕、页签内容(Tabs)、底栏。
  // 宽屏 / 手机两个 Stack 装的都是它(见 pageBody)
  @Builder
  tabsArea() {
    // 状态栏下面那一截光晕:页签页自己的光晕被 Tabs 裁到页面上沿为止,这里在 Tabs 外面、最底层补上,
    // 和页面里的光晕接成一片(2026-12-18 用户反馈手机顶部留白)。宽屏时左边是导航栏,不补
    if (!this.wide()) {
      GlowTop()
    }
    Column() {
      // 页签内容(Tabs 自己的栏藏起来,底栏用下面自己画的)
      Tabs({ barPosition: BarPosition.End, index: this.elderTab }) {
        TabContent() {
          ElderHome()
        }

        TabContent() {
          CareView()
        }

        TabContent() {
          MedView()
        }

        TabContent() {
          HealthView()
        }

        TabContent() {
          SettingsView()
        }
      }
      .width('100%')
      .layoutWeight(1)
      // Tabs 自己的栏收成 0 高(第二个参数 true = 不受最小高度限制),也不画栏和内容之间的那条线
      .barHeight(0, true)
      .divider(null)
      .onChange((idx: number) => {
        this.elderTab = idx;
      })

      // 给底栏让位:胶囊 + 底下给手势条让的那块(宽屏时底栏不在下面)
      if (!this.wide()) {
        Column()
          .height(this.barH())
      }
    }
    .width('100%')
    .height('100%')

    if (!this.wide()) {
      this.tabBar()
    }
  }

  // 页面主体:外面套一层适配外框,平板上按屏幕放大(见下面的 build)。
  // 手机竖屏 = 底部胶囊栏 + 单栏;宽屏 = 左边 SideNav,内容区铺满(不居中限宽,各页自己按宽度排版)
  @Builder
  pageBody() {
    Row() {
      if (this.wide()) {
        SideNav({
          items: NAV_ITEMS,
          current: this.elderTab,
          role: 'elder',
          name: Store.elderName(),
          onPick: (idx: number): void => {
            this.elderTab = idx;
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
        // 离屏幕底边 barGap 那么高。宽屏走上面那一支,不延伸。页面内容自己留了 barH 的空位,不会被底栏挡住。
        // 注意用的是 ignoreLayoutSafeArea(布局跟着延伸),不是 expandSafeArea(只扩绘制区域、子组件不动,2026-12-18 试过没效果)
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
