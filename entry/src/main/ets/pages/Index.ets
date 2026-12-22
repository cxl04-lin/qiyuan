// 页0 · 角色选择页:老人入口占满全屏(默认模式,零选择成本),家人入口缩为按钮下方小胶囊
// 进入家人端前弹出"您是老人的哪位家人",把登录手机号与真实家人身份绑定并同步后台。
// 亮色版:浅色底(C.BG)+ 页面顶部彩色光晕、深色字;"点击进入"是这一屏唯一的实心主按钮(品牌蓝渐变),家人入口是品牌浅底胶囊
// 平板 / 电脑(窗口 ≥ 600vp)换成一张居中的卡片、左右两个大入口(wideBody);手机上照旧是 pageBody
import { router } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { C, fx, gBrand, shBtn, shCard } from '../common/Theme';
import { Store } from '../common/Store';
import { Persist } from '../common/Persist';
import { DrugServer } from '../common/DrugServer';
import { Notice } from '../common/Notice';
import { Ic, Orb } from '../common/Ui';
import { Glow } from '../common/Kit';
import { FamilyIdentityPicker } from '../views/FamilyIdentityPicker';
import { Fit, FitFrame } from '../common/Fit';
import { sheetAt } from '../common/Dash';
import { Presence } from '../common/Presence';
import { PeerDiscovery } from '../common/PeerDiscovery';
import { UserPrefs } from '../common/UserPrefs';
import { Appearance } from '../common/Appearance';

@Entry
@Component
struct Index {
  @State role: string = 'elder';
  @State showIdentity: boolean = false;
  // 页面可用宽度(vp):够宽时走大屏版式(FitFrame 量到尺寸后写进来)
  @StorageLink('fitAreaW') areaW: number = 0;

  aboutToAppear(): void {
    // 先把外观 / 语音提醒这两个本机开关从盘上读进来并套用外观:这件事只能在页面这一侧做(EntryAbility 的回调里读不到盘上的值,
    // 还会把它冲掉,见 common/UserPrefs),而且要赶在任何 @StorageLink 之前,不然 @StorageLink 的初始值会盖掉盘上的
    UserPrefs.bind();
    Appearance.setContext(this.getUIContext().getHostContext() as common.UIAbilityContext);
    // 角色页按设置里选的那档显示(老人端固定浅色,进了老人端主页面才切过去,见 enter)
    Appearance.setElderLook(false);
    Appearance.apply();
    Store.init();
    Notice.attach(this.getUIContext());
    // 登录成功后申请一次通知授权(用户已同意隐私政策):来电/用药/告警提醒才能进系统通知中心和横幅。
    // 系统授权框只弹一次,拒绝后可在 设置 → 消息通知 里手动开启
    Notice.ensureAuthorized(this.getUIContext().getHostContext() as common.UIAbilityContext);
    // 从桌面卡片点进来(已吃药 / 提醒吃药 / 紧急呼救 / 亲情呼叫):这台手机本来就是老人端时,不停在角色选择页,
    // 直接进卡片指定的那一页(EntryAbility 已把页签写进 elderTab)。家人手机上照旧停在角色选择页
    if ((AppStorage.get('cardEnter') as boolean) === true && (AppStorage.get('role') as string) === 'elder') {
      AppStorage.setOrCreate('cardEnter', false);
      const tab: number = (AppStorage.get('elderTab') as number) ?? 0;
      setTimeout((): void => {
        this.enter('elder', tab);
      }, 80);
    }
  }

  // tab:进入老人端后停在哪个页签(从卡片进来时沿用卡片指定的页签)
  private enter(r: string, tab: number = 0): void {
    this.role = r;
    AppStorage.setOrCreate('role', r);
    // 老人端固定浅色(2026-12-20 用户要求);家人端按设置里选的那档
    Appearance.setElderLook(r === 'elder');
    AppStorage.setOrCreate('elderTab', tab);
    AppStorage.setOrCreate('familyTab', 0);
    // 身份定下来了:按新身份报心跳;老人手机把自己登记出去,家人手机去找老人手机(见 common/PeerDiscovery)
    AppStorage.setOrCreate('roleChosen', true);
    Presence.roleChanged();
    PeerDiscovery.refresh();
    const phone: string = Store.loginPhone();
    if (phone.length > 0) {
      DrugServer.reportRole(phone, r,
        r === 'family' ? Store.familyRelation() : '',
        r === 'family' ? Store.familyName() : '');
    }
    Store.syncToServer();
    if (r === 'elder') {
      router.replaceUrl({ url: 'pages/ElderMain' });
    } else {
      router.replaceUrl({ url: 'pages/FamilyMain' });
    }
  }

  // 窗口够宽(平板 / 电脑):走 wideBody
  private wide(): boolean {
    return this.areaW >= Fit.BREAK_MD;
  }

  // 家人身份建档半模态的选项:手机上和原来一样(不写宽度,通栏贴底);平板 / 电脑上限 560 宽(见 common/Dash 的 sheetAt)
  private sheetOpts(): SheetOptions {
    const opts: SheetOptions = sheetAt(this.areaW, {
      height: Fit.scaled(400),
      dragBar: true,
      showClose: false,
      backgroundColor: C.CARD
    });
    // 平板 / 电脑上内容不满一屏:按内容的高度收口(手机上还是固定的高度,不动)
    if (this.wide()) {
      opts.height = SheetSize.FIT_CONTENT;
    }
    return opts;
  }

  @Builder
  identitySheet() {
    FamilyIdentityPicker({
      preRelation: Store.isFamilyKnown() ? Store.familyRelation() : '',
      preName: Store.isFamilyKnown() ? Store.familyName() : '',
      confirmText: '进入家人端',
      onConfirm: (relation: string, name: string) => {
        Store.setFamilyIdentity(relation, name);
        this.showIdentity = false;
        this.enter('family');
      }
    })
  }

  // 页面主体(手机):外面套一层适配外框,平板上按手机版式等比放大(见下面的 build)
  @Builder
  pageBody() {
    // 顶端对齐:光晕(220 高)钉在页面顶部,不会被 Stack 默认的居中对齐挪到页面中间
    Stack({ alignContent: Alignment.Top }) {
      // 页面顶部的彩色光晕,画在内容下面
      Glow()
      // 老人入口:占满全屏
      Column({ space: 14 }) {
        Row() {
          Text('颐养')
            .fontSize(fx(16))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.TEXT)
          Blank()
          Text('切换账号')
            .fontSize(fx(12))
            .fontWeight(FontWeight.Medium)
            .fontColor(C.PRIMARY_DK)
            .padding({ left: 10, right: 2, top: 4, bottom: 4 })
            .onClick(() => {
              Persist.logout();
              router.clear();
              router.replaceUrl({ url: 'pages/Login' });
            })
        }
        .width('100%')
        .padding({ left: 24, right: 22, top: 18 })
        .alignItems(VerticalAlign.Center)

        Blank()

        Orb({ sz: fx(108) })

        Text('我是老人')
          .fontSize(fx(27))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.TEXT)
          .letterSpacing(5)

        // 2026-12-18 起 App 以养生为主:用药提醒、求助放在后面
        Text('每日一杯养生茶 · 用药提醒 · 一键求助')
          .fontSize(fx(14))
          .fontWeight(FontWeight.Medium)
          .fontColor(C.MUTED)

        // 超大进入按钮:这一屏唯一的实心主按钮(品牌蓝渐变、白字)
        Text('点 击 进 入')
          .fontSize(fx(22))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.WHITE)
          .letterSpacing(6)
          .linearGradient(gBrand())
          .borderRadius(999)
          .padding({ left: 52, right: 52, top: 18, bottom: 18 })
          .margin({ top: 10 })
          .shadow(shBtn())
          .onClick(() => {
            this.enter('elder');
          })

        // 家人入口:已录入家人身份直接进入,未录入时先弹出身份建档半模态(品牌浅底的次要按钮)
        Row({ space: 6 }) {
          Ic({ name: 'user', sz: fx(15), color: C.PRIMARY_DK })
          Text('家人入口')
            .fontSize(fx(13))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.PRIMARY_DK)
          Ic({ name: 'right', sz: fx(14), color: C.PRIMARY_DK })
        }
        .backgroundColor(C.TINT)
        .borderRadius(999)
        .padding({ left: 16, right: 14, top: 7, bottom: 7 })
        .margin({ top: 12 })
        .onClick(() => {
          if (Store.isFamilyKnown()) {
            this.enter('family');
          } else {
            this.showIdentity = true;
          }
        })

        Blank()
      }
      .width('100%')
      .height('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C.BG)
  }

  // 页面主体(平板 / 电脑):正中一张卡片,上面是品牌,下面左右两个入口(老人入口在左、更醒目)
  @Builder
  wideBody() {
    Stack({ alignContent: Alignment.Top }) {
      // 页面顶部的彩色光晕,画在内容下面。Glow 自己是贴着左上角画的,这里装进一个手机宽度的盒子里,
      // 外层 Stack 会把这个盒子水平居中,光晕正好落在卡片上方
      Stack({ alignContent: Alignment.TopStart }) {
        Glow()
      }
      .width(fx(388))
      .height(fx(220))
      .hitTestBehavior(HitTestMode.None)
      Column() {
        Column({ space: fx(30) }) {
          // 品牌行撑满卡片宽度、靠左,和下面两张入口卡的左边缘对齐
          Row({ space: fx(16) }) {
            Orb({ sz: fx(76) })
            Column({ space: fx(6) }) {
              Text('颐养四季')
                .fontSize(fx(26))
                .fontWeight(FontWeight.Bold)
                .fontColor(C.TEXT)
              Text('长辈用这一台,家人在另一台陪着')
                .fontSize(fx(15))
                .fontWeight(FontWeight.Medium)
                .fontColor(C.MUTED)
            }
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
          Row({ space: fx(18) }) {
            this.wideEntry(true)
            this.wideEntry(false)
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)
        }
        .width('100%')
        .constraintSize({ maxWidth: fx(780) })
        .padding(fx(40))
        .backgroundColor(C.CARD)
        .borderRadius(fx(32))
        .shadow(shCard())
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .padding({ left: fx(28), right: fx(28) })

      // 左上角的小字品牌、右上角的"切换账号"(和手机上一样)
      Row() {
        Text('颐养')
          .fontSize(fx(16))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.TEXT)
        Blank()
        Text('切换账号')
          .fontSize(fx(12))
          .fontWeight(FontWeight.Medium)
          .fontColor(C.PRIMARY_DK)
          .padding({ left: 10, right: 2, top: 4, bottom: 4 })
          .onClick(() => {
            Persist.logout();
            router.clear();
            router.replaceUrl({ url: 'pages/Login' });
          })
      }
      .width('100%')
      .padding({ left: 28, right: 22, top: 18 })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C.BG)
  }

  // 大屏入口卡:elder = 老人入口(品牌浅底 + 实心主按钮),否则是家人入口(浅色胶囊)。整张卡都能点
  @Builder
  wideEntry(elder: boolean) {
    Column({ space: fx(8) }) {
      if (elder) {
        Orb({ sz: fx(72) })
      } else {
        Column() {
          Ic({ name: 'users', sz: fx(34), color: C.PRIMARY_DK })
        }
        .width(fx(72))
        .height(fx(72))
        .borderRadius(999)
        .backgroundColor(C.TINT)
        .justifyContent(FlexAlign.Center)
      }
      Text(elder ? '我是老人' : '我是家人')
        .fontSize(fx(22))
        .fontWeight(FontWeight.Bold)
        .fontColor(C.TEXT)
        .margin({ top: fx(6) })
      // 老人入口的说明固定断成两行:平板档(600 ~ 839vp)卡片窄,不断行的话"一键求助"会被拆开、末尾只剩一个字
      Text(elder ? '每日一杯养生茶\n用药提醒 · 一键求助' : '看老人的养生、用药和告警')
        .fontSize(fx(14))
        .fontWeight(FontWeight.Medium)
        .fontColor(C.MUTED)
        .textAlign(TextAlign.Center)
      // 两张卡一样高(下面 alignSelf 拉伸),说明文字行数不一样时靠 Blank 把按钮都压到底部
      Blank()
      if (elder) {
        Text('点 击 进 入')
          .fontSize(fx(17))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.WHITE)
          .letterSpacing(3)
          .textAlign(TextAlign.Center)
          .width('100%')
          .padding({ top: fx(14), bottom: fx(14) })
          .borderRadius(999)
          .linearGradient(gBrand())
          .shadow(shBtn())
      } else {
        Text('家人入口')
          .fontSize(fx(17))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.PRIMARY_DK)
          .textAlign(TextAlign.Center)
          .width('100%')
          .padding({ top: fx(14), bottom: fx(14) })
          .borderRadius(999)
          .backgroundColor(C.TINT)
      }
    }
    .layoutWeight(1)
    .alignSelf(ItemAlign.Stretch)
    .padding({ left: fx(18), right: fx(18), top: fx(26), bottom: fx(26) })
    .backgroundColor(elder ? C.TINT : C.BG)
    .borderRadius(fx(24))
    .onClick(() => {
      if (elder) {
        this.enter('elder');
      } else if (Store.isFamilyKnown()) {
        this.enter('family');
      } else {
        this.showIdentity = true;
      }
    })
  }

  build() {
    Column() {
      FitFrame() {
        Stack() {
          if (this.wide()) {
            this.wideBody()
          } else {
            this.pageBody()
          }
        }
        .width('100%')
        .height('100%')
        .bindSheet($$this.showIdentity, this.identitySheet(), this.sheetOpts())
      }
    }
    .width('100%')
    .height('100%')
  }
}
