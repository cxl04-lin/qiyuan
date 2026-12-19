// 养生页(老人端和家人端共用,按身份取尺寸):这是 App 的主线页。
//   · 四季轮播(views/CareSeason):春 / 夏 / 秋 / 冬 各推荐一款当季最常喝的茶,自动轮换,点一张进做法页
//   · 茶类:养气血 / 解疲累 / 睡得稳 / 脾胃好 / 眼睛亮 / 嗓子润 / 心情好,一类一张卡(带图),后面还有一张"全部茶饮";
//     点进去是茶类页(pages/TeaList):这一类的全部茶,一款一张卡,和药有交叉的标"先问医生 / 和药要留意"
//   · 时令一句
//   · 资料依据:页面上只留一个入口,点进去是资料依据页(pages/CareSources),那里才列每一条出处和网址
//   · 一句实话:茶饮是日常调理,不能代替治疗
// 2026-12-18 晚用户看过真机后要求:养生页下面那张绿色的"今日一杯"卡去掉("好突兀");"你在吃的药,喝茶要留意"和
// "忌口查一查"挪到用药页(views/MedView);资料依据不在页面上摊开、点进去才看。所以这一页现在只有 轮播 + 茶类 + 时令一句 + 资料依据入口。
// "今日一杯"在这页四季轮播的下面(views/CareHero,白底小卡;2026-12-18 晚用户嫌它在老人首页的绿色大卡难看,挪到了这里,首页不再放)。
// 茶饮只用药食同源目录里的材料和普通食物(见 common/CareDB);这一页没有实心按钮,能点的都是卡片和列表行。
// 卡片在 views/CareCards,配图对照在 common/CarePics。
// 多端:窗口 ≥ 600vp(折叠屏展开 / 平板 / 电脑)走看板版式(common/Dash:页头 + 轮播通栏 + 茶类 4 列 + 一条"时令一句 / 资料依据"),
// 手机竖屏是单栏。断点见 common/FitScale
import { router } from '@kit.ArkUI';
import { C, fx, sr } from '../common/Theme';
import { Fit } from '../common/Fit';
import { DashPage, QPill } from '../common/Dash';
import { Store } from '../common/Store';
import { TeaListParams, TeaParams } from '../common/Model';
import { CareDB, Tea, TeaNeed } from '../common/CareDB';
import { CareCheck } from '../common/CareCheck';
import { Ic } from '../common/Ui';
import { CareSeason } from './CareSeason';
import { NeedCard } from './CareCards';
import { CareHero } from './CareHero';
import { Glow, RowItem, Sec, WhiteCard } from '../common/Kit';
import { SrcParams } from '../pages/CareSources';

@Component
export struct CareView {
  @StorageLink('role') role: string = 'elder';
  @StorageLink('fitAreaW') areaW: number = 0;    // 页面可用宽度(vp):够宽时走看板版式(FitFrame 量到尺寸后写进来)
  @State gridW: number = 0;                      // 茶类卡那一片量到的宽度(vp)
  // 桌面「今日养生茶」卡片带进来的茶饮编号('' = 不是从卡片进来的):进了养生页就打开这款茶的做法页
  @StorageLink('cardTeaId') @Watch('onCardTea') cardTeaId: string = '';

  aboutToAppear(): void {
    Store.init();
    this.onCardTea();
  }

  // 桌面卡片点进来要打开的那款茶:页面刚出来、或者页面开着时又点了一次卡片都会走到这里
  private onCardTea(): void {
    const tid: string = this.cardTeaId;
    if (tid.length === 0 || CareDB.tea(tid) === null) {
      return;
    }
    AppStorage.setOrCreate('cardTeaId', '');
    // 刚进页面时切页签的动画还没完,马上再 push 会丢;稍等一下再打开
    setTimeout((): void => {
      const p: TeaParams = { id: tid };
      router.pushUrl({ url: 'pages/TeaDetail', params: p });
    }, 600);
  }

  private season(): string {
    return CareDB.seasonNow(new Date().getMonth() + 1);
  }

  // 某个茶类(id = '' 是全部)里,适合这个人群的茶有几款(和茶类页的筛选是同一个口径)
  private countOf(id: string): number {
    let n: number = 0;
    const audience: string = this.role === 'elder' ? 'elder' : 'worker';
    for (const t of CareDB.teas()) {
      if (CareDB.matchesNeed(t, id) && CareDB.forAudience(t, audience)) {
        n = n + 1;
      }
    }
    return n;
  }

  private openTeaList(id: string): void {
    const p: TeaListParams = { need: id };
    router.pushUrl({ url: 'pages/TeaList', params: p });
  }

  // 资料依据页:teaId = '' 列全部;带了茶饮编号只列这款茶用到的
  private openSources(teaId: string): void {
    const p: SrcParams = { teaId: teaId };
    router.pushUrl({ url: 'pages/CareSources', params: p });
  }

  // ---------------- 茶类卡那一网格的尺寸 ----------------
  private gap(): number {
    return sr(12, 10);
  }

  // 一排放几张:按量到的宽度算,手机两张,平板 / 电脑最多四张
  private cols(): number {
    return Math.max(2, Math.min(4, Math.floor((this.gridW + this.gap()) / sr(176, 160))));
  }

  private cardW(): number {
    const w: number = this.gridW > 0 ? this.gridW : 172;
    return Math.floor((w - (this.cols() - 1) * this.gap()) / this.cols());
  }

  // 七个茶类 + "全部茶饮",一类一张卡
  @Builder
  needCards() {
    Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween }) {
      ForEach(CareDB.needs(), (n: TeaNeed) => {
        NeedCard({
          code: n.id, name: n.name, sub: n.sub, count: this.countOf(n.id), w: this.cardW(), onTap: (): void => {
            this.openTeaList(n.id);
          }
        })
      }, (n: TeaNeed) => `${n.id}-${this.countOf(n.id)}-${this.role}`)
      NeedCard({
        code: '', name: '全部茶饮', sub: `一共 ${this.countOf('')} 款,不挑类都看看`, count: this.countOf(''), w: this.cardW(),
        onTap: (): void => {
          this.openTeaList('');
        }
      })
    }
    .width('100%')
    .onAreaChange((_old: Area, now: Area): void => {
      const w: number = Number(now.width);
      if (w > 0) {
        this.gridW = Math.round(w);
      }
    })
  }

  // 资料依据的入口:只有一行,点进去才看每一条
  @Builder
  sourceEntry() {
    WhiteCard({ list: true }) {
      RowItem({
        icon: 'info', title: '资料依据',
        sub: `${CareDB.sources().length} 份官方文件和指南,点开看出处和网址`,
        onTap: () => {
          this.openSources('');
        }
      })
    }
  }

  build() {
    Stack() {
      if (this.wide()) {
        this.wideBody()
      } else {
        this.phoneBody()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C.BG)
  }

  // 时令一句
  @Builder
  tipLine() {
    Text(CareCheck.seasonTip(this.season()))
      .fontSize(sr(14, 13))
      .fontColor(C.MUTED)
      .lineHeight(sr(20, 18))
      .width('100%')
      .padding({ left: sr(6, 4), right: sr(6, 4) })
  }

  // 实话:茶饮不能代替治疗
  @Builder
  disclaimer() {
    Row({ space: sr(8, 6) }) {
      Ic({ name: 'info', sz: sr(16, 15), color: C.MUTED, sw: 2.2 })
      Text('茶饮是日常调理,不是药,不能代替治疗。有慢性病、正在吃药、怀孕或哺乳,喝之前先问医生;不舒服持续或加重,请及时就医。')
        .fontSize(sr(12, 11))
        .fontColor(C.MUTED)
        .lineHeight(sr(17, 16))
        .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .padding({ left: sr(6, 4), right: sr(6, 4) })
  }

  // ---------------- 手机竖屏 ----------------
  // 页头 + 四季轮播 + 今日一杯 + 茶类卡 + 时令一句 + 资料依据入口 + 实话
  @Builder
  phoneBody() {
    Stack() {
      Glow()
      Scroll() {
        Column({ space: sr(14, 12) }) {
          // 页头:标题 + 日期季节
          Column({ space: sr(3, 2) }) {
            Text('养生')
              .fontSize(sr(26, 24))
              .fontWeight(FontWeight.Bold)
              .fontColor(C.TEXT)
            Text(CareCheck.dateLine(new Date()))
              .fontSize(sr(14, 13))
              .fontColor(C.MUTED)
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')

          CareSeason()
          // 今日一杯:轮播下面一张白底小卡(2026-12-18 晚从老人首页挪过来的:用户嫌首页那条绿色大卡难看,让它换个页面)
          CareHero()

          Sec({ text: '茶类' }) {
            Row({ space: sr(4, 3) }) {
              Text(`全部 ${this.countOf('')} 款`)
                .fontSize(sr(13, 12))
                .fontWeight(FontWeight.Bold)
                .fontColor(C.PRIMARY_DK)
              Ic({ name: 'right', sz: sr(14, 13), color: C.PRIMARY_DK, sw: 2.6 })
            }
            .padding({ left: sr(6, 5), top: sr(8, 6), bottom: sr(8, 6) })
            .onClick(() => {
              this.openTeaList('');
            })
          }
          this.needCards()

          this.tipLine()

          this.sourceEntry()

          this.disclaimer()
        }
        .width('100%')
        .padding({ left: sr(16, 16), right: sr(16, 16), top: sr(10, 10), bottom: sr(6, 6) })
      }
      .width('100%')
      .height('100%')
      .scrollBar(BarState.Off)
      .align(Alignment.Top)
    }
    .width('100%')
    .height('100%')
  }

  // ---------------- 宽屏(平板 / 电脑):看板版式 ----------------
  // 页头(右上"资料依据")+ 四季轮播通栏 + 茶类(4 列)+ 一条"时令一句 | 资料依据" + 实话。
  // 2026-12-18 去掉了左右分栏:右栏原来那几张卡挪走以后只剩两三行,分两栏会空一大块(用户嫌宽屏版式不整齐)
  private wide(): boolean {
    return this.areaW >= Fit.BREAK_MD;
  }

  // 页头右上的"资料依据"(宽屏)。注意:给 DashPage 的 right 传的函数里只能调 @Builder 方法,直接写 QPill({...}) 会在运行时崩
  // (class constructor cannot called without 'new',编译查不出来;2026-12-18 在模拟器上踩过)
  @Builder
  wideHead() {
    QPill({
      label: '资料依据', icon: 'info', onTap: () => {
        this.openSources('');
      }
    })
  }

  @Builder
  wideBody() {
    DashPage({
      title: '养生',
      sub: CareCheck.dateLine(new Date()),
      avatar: (this.role === 'elder' ? Store.elderName() : Store.familyName()).substring(0, 1),
      right: (): void => {
        this.wideHead();
      },
      content: (): void => {
        this.wideMain();
      }
    })
  }

  @Builder
  wideMain() {
    Column({ space: fx(14) }) {
      CareSeason()
      // 今日一杯:轮播下面一张白底小卡(和手机版同一个组件)
      CareHero()

      // 茶类:标题 + 右上"全部 ›"
      Row() {
        Text('茶类')
          .fontSize(sr(17, 16))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.MUTED)
        Blank()
        Row({ space: fx(3) }) {
          Text(`全部 ${this.countOf('')} 款`)
            .fontSize(sr(14, 13))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.PRIMARY_DK)
          Ic({ name: 'right', sz: sr(15, 14), color: C.PRIMARY_DK, sw: 2.6 })
        }
        .padding({ left: fx(6), top: fx(6), bottom: fx(6) })
        .onClick(() => {
          this.openTeaList('');
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      this.needCards()
      // 一条两块,一样高:左边时令一句(占满剩下的宽),右边资料依据入口(按内容宽)
      Row({ space: fx(14) }) {
        Row({ space: fx(8) }) {
          Ic({ name: 'sun', sz: fx(18), color: C.CARE_TX, sw: 2.4 })
          Text(CareCheck.seasonTip(this.season()))
            .fontSize(fx(14))
            .fontColor(C.MUTED)
            .lineHeight(fx(20))
            .layoutWeight(1)
        }
        .layoutWeight(1)
        .constraintSize({ minHeight: fx(56) })
        .padding({ left: fx(16), right: fx(16), top: fx(10), bottom: fx(10) })
        .borderRadius(18)
        .backgroundColor(C.CARD)

        Row({ space: fx(6) }) {
          Ic({ name: 'info', sz: fx(18), color: C.MUTED, sw: 2.2 })
          Text(`资料依据 · ${CareDB.sources().length} 份`)
            .fontSize(fx(14))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.TEXT)
          Ic({ name: 'right', sz: fx(16), color: C.CHEV, sw: 2.4 })
        }
        .height(fx(56))
        .padding({ left: fx(16), right: fx(12) })
        .borderRadius(18)
        .backgroundColor(C.CARD)
        .onClick(() => {
          this.openSources('');
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      this.disclaimer()
    }
    .width('100%')
    // 整块最宽 1100、居中:很宽的窗口里轮播和茶类卡左右对齐、两边留一样的白,不要让卡片铺满整屏(用户嫌宽屏版式不整齐)
    .constraintSize({ maxWidth: fx(1100) })
    .alignItems(HorizontalAlign.Start)
  }
}
