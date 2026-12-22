// 养生页(老人端和家人端共用,按身份取尺寸):这是 App 的主线页。
//   · 四季轮播(views/CareSeason):春 / 夏 / 秋 / 冬 各推荐一款当季最常喝的茶,自动轮换,点一张进做法页
//   · 茶类:养气血 / 解疲累 / 睡得稳 / 脾胃好 / 眼睛亮 / 嗓子润 / 心情好,一类一张卡(带图),后面还有一张"全部茶饮";
//     点进去是茶类页(pages/TeaList):这一类的全部茶,一款一张卡,和药有交叉的标"先问医生 / 和药要留意"
// 2026-12-18 晚用户看过真机后要求:养生页下面那张绿色的"今日一杯"卡去掉("好突兀");"你在吃的药,喝茶要留意"和
// "忌口查一查"挪到用药页(views/MedView);资料依据不在页面上摊开、点进去才看。
// 2026-12-20 用户又要求:茶类下面那些字(时令一句、资料依据入口、"茶饮不能代替治疗"那句)全都不要显示
// ("显得好杂 老人也看不懂这些字啥的")。所以这一页到茶类卡就结束了;资料依据从茶饮详情页进(pages/CareSources),
// "不能代替治疗"那句茶类页和详情页里各自还留着。
// "今日一杯"这页不放(2026-12-20 晚用户:"首页有今日一杯就好 养生就不要有了 冲突不好看"):轮播下面原来那张白底小卡去掉了,
// 只在老人首页有一张(views/CareToday)。
// 茶饮只用药食同源目录里的材料和普通食物(见 common/CareDB);这一页没有实心按钮,能点的都是卡片和列表行。
// 卡片在 views/CareCards,配图对照在 common/CarePics。
// 多端:窗口 ≥ 600vp(折叠屏展开 / 平板 / 电脑)走看板版式(common/Dash:页头 + 四季轮播 / 四季最火清单 + 茶类一排),
// 手机竖屏是单栏。断点见 common/FitScale
import { router } from '@kit.ArkUI';
import { C, fx, sr } from '../common/Theme';
import { Fit } from '../common/Fit';
import { DashPage, DashCols } from '../common/Dash';
import { Store } from '../common/Store';
import { TeaListParams, TeaParams } from '../common/Model';
import { CareDB, TeaNeed } from '../common/CareDB';
import { CareCheck } from '../common/CareCheck';
import { Ic } from '../common/Ui';
import { CareSeason, SeasonList } from './CareSeason';
import { NeedCard } from './CareCards';
import { Glow, Sec } from '../common/Kit';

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

  // ---------------- 茶类卡那一网格的尺寸 ----------------
  private gap(): number {
    return sr(12, 10);
  }

  // 一排放几张:按量到的宽度算,手机两张,平板 / 电脑最多四张;很宽的电脑窗口(内容 ≥ 1180)八个茶类一排放下
  private cols(): number {
    if (this.wide() && this.gridW >= fx(1180)) {
      return 8;
    }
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

  // ---------------- 手机竖屏 ----------------
  // 页头 + 四季轮播 + 茶类卡。到茶类卡就结束了(下面原来还有时令一句、资料依据入口和一句实话,2026-12-20 用户要求去掉;
  // 轮播下面那张"今日一杯"白底小卡 2026-12-20 晚也去掉了:首页有一张就够)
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
        }
        .width('100%')
        .padding({ left: sr(16, 16), right: sr(16, 16), top: sr(10, 10), bottom: sr(16, 14) })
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
  // 2026-12-20 晚重排(用户说"多端适配还是很难看 特别是养生页面";原来是轮播通栏 + 今日一杯 + 茶类 4 列,整块限宽 1100 居中、又扁又空):
  //   · 很宽的窗口(≥ 1200):上面一行左边四季轮播(加高)、右边"四季最火"清单(四季各一行,见 views/CareSeason 的 SeasonList),两栏底边对齐;
  //     下面"茶类"八个茶类一排。整页不用滚动就看得全
  //   · 平板(600 ~ 1199):轮播通栏 + 茶类最多 4 列两排
  // 到茶类就结束了(页头右上的"资料依据"和最下面那条"时令一句 | 资料依据"2026-12-20 按用户要求去掉了)
  private wide(): boolean {
    return this.areaW >= Fit.BREAK_MD;
  }

  // 够不够宽到能把轮播和四季清单左右分开。右栏至少要有 310 左右("四季最火"每行 = 72 的小图 + 季节小标 + 一句功效);
  // 1100 宽的窗口试过,右栏只有 300、功效被截成"清肝明目、滋…",所以 1200 以下还是轮播通栏
  private split(): boolean {
    return this.areaW >= 1200;
  }

  @Builder
  wideBody() {
    DashPage({
      title: '养生',
      sub: CareCheck.dateLine(new Date()),
      avatar: (this.role === 'elder' ? Store.elderName() : Store.familyName()).substring(0, 1),
      right: (): void => {
      },
      content: (): void => {
        this.wideMain();
      }
    })
  }

  // 左栏:四季轮播(加高)。给 DashCols 的槽要包一层箭头函数,里面只调 @Builder 方法(见 common/Dash 文件头)
  @Builder
  seasonSlot() {
    CareSeason({ tall: true })
  }

  // 右栏:"四季最火"清单
  @Builder
  seasonListSlot() {
    SeasonList()
  }

  // 茶类:标题 + 右上"全部 ›"
  @Builder
  needHead() {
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
  }

  @Builder
  wideMain() {
    Column({ space: fx(16) }) {
      if (this.split()) {
        // 两栏一样高是定好的:轮播量出高度写进 AppStorage,右边那张清单照着这个高度排(见 views/CareSeason 的 SeasonList)。
        // 这里不用 equal(2026-12-21 凌晨去掉):equal 要再量两栏、给矮的补卡底,和清单那边互相等着量尺寸,偶尔卡在中间状态 ——
        // 轮播底下多出一大块空白、下面的茶类被顶出窗口
        DashCols({
          ratio: 2,
          left: (): void => {
            this.seasonSlot();
          },
          right: (): void => {
            this.seasonListSlot();
          }
        })
      } else {
        CareSeason()
      }
      this.needHead()
      this.needCards()
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
