// 茶类页(养生页点一个茶类进来):上面一排茶类能随手切,下面是这一类的全部茶饮(带图的卡片),点一张进做法页。
// 筛选和标记跟养生页是同一套:按人群(老人 / 上班族)取适合的茶,和"在吃的药"有交叉的标"先问医生 / 和药要留意"。
// 手机竖屏就是整页。宽屏(平板 / 电脑)套 SubPage 的骨架(左边侧边导航),版式和手机是同一套:
//   · 2026-12-20 深夜重排(用户看了"左边一栏茶类清单 + 右边茶卡"那一版,说"能不能再弄得好一点 让他适配好一点"):
//     茶类胶囊横排在最上面、不跟着滚(≥ 840vp 时多标一个款数,放不下自动换行),不再占左边一栏(那一栏下面空着一大块);
//     茶卡排几列按"这一类有几款 + 有多宽 + 有多高"一起算(见 cols):最后一行别只剩一两张,整片尽量一屏看得完
//   · 600 ~ 839(平板竖屏):带图的横幅 + 2 ~ 4 列,居中限宽 860;≥ 840 横幅换成一行标题、限宽 1240
// 每个茶类有自己的颜色(CareDB.toneOf;2026-12-20 晚用户说"茶类颜色不要看起来都是统一的"):选中的胶囊、横幅上的渐变、
// 胶囊前的圆点都用它。茶卡一行行摆,最后一行不满的补空位(每张卡一样宽,和上面的行对齐)
import { router } from '@kit.ArkUI';
import { C, fx, sr, shCard } from '../common/Theme';
import { Store } from '../common/Store';
import { Medication, TeaListParams, TeaParams } from '../common/Model';
import { CareDB, Tea, TeaNeed } from '../common/CareDB';
import { CareCheck, MedKnown } from '../common/CareCheck';
import { CarePics } from '../common/CarePics';
import { Fit, FitFrame } from '../common/Fit';
import { SubPage, goMainTab } from '../common/Dash';
import { CircleBtn, Glow } from '../common/Kit';
import { TeaCard } from '../views/CareCards';
import { NAV_ITEMS as ELDER_NAV } from './ElderMain';
import { NAV_ITEMS as FAMILY_NAV } from './FamilyMain';

// 顶部导航:左边白色圆钮(返回),标题居中(和茶饮详情页同一个样子)
@Component
struct ListNavBar {
  @Prop title: string = '';
  onTap: () => void = (): void => {
  };

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Row() {
        CircleBtn({
          icon: 'left', kind: 'white', d: 40, onTap: () => {
            this.onTap();
          }
        })
      }
      .width('100%')
      Text(this.title)
        .fontSize(fx(23))
        .fontWeight(FontWeight.Bold)
        .fontColor(C.TEXT)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
  }
}

@Entry
@Component
struct TeaList {
  @StorageLink('meds') meds: Medication[] = [];
  @StorageLink('role') role: string = 'elder';
  // 药库是从本机数据库异步读出来的:读完让它重算一遍茶饮和药的交叉
  @StorageLink('drugDbReady') @Watch('onDb') dbReady: boolean = false;
  @StorageLink('fitAreaW') areaW: number = 0;
  @State need: string = '';          // 当前的茶类('' = 全部)
  @State gen: number = 0;
  @State gridW: number = 0;          // 茶卡那一片量到的宽度(vp)
  @State viewH: number = 0;          // 滚动区量到的高度(vp):宽屏上算排几列时要看一屏放不放得下
  private scroller: Scroller = new Scroller();

  aboutToAppear(): void {
    const raw: TeaListParams | undefined = router.getParams() as TeaListParams | undefined;
    if (raw !== null && raw !== undefined) {
      this.need = raw.need;
    }
    Store.init();
  }

  private onDb(): void {
    this.gen = this.gen + 1;
  }

  // 宽屏(平板横屏 / 电脑)
  private lg(): boolean {
    return Fit.isLg(this.areaW);
  }

  private audience(): string {
    return this.role === 'elder' ? 'elder' : 'worker';
  }

  private medList(): MedKnown[] {
    return CareCheck.medsOf(this.meds);
  }

  // 某个茶类(id = '' 是全部)里,适合这个人群的茶
  private listOf(id: string): Tea[] {
    const out: Tea[] = [];
    for (const t of CareDB.teas()) {
      if (CareDB.matchesNeed(t, id) && CareDB.forAudience(t, this.audience())) {
        out.push(t);
      }
    }
    return out;
  }

  private list(): Tea[] {
    return this.listOf(this.need);
  }

  private warnLevel(t: Tea): number {
    return CareCheck.worst(CareCheck.cautions(t, this.medList()));
  }

  // 卡片右下角的状态:和药有交叉的标"先问医生 / 和药要留意",否则只写偏温、平和、偏凉
  private stateOf(t: Tea): string {
    const lv: number = this.warnLevel(t);
    return lv >= 2 ? '先问医生' : (lv === 1 ? '和药要留意' : CareDB.warmText(t.warm));
  }

  private title(): string {
    return this.need.length > 0 ? CareDB.needName(this.need) : '全部茶饮';
  }

  private sub(): string {
    const n: TeaNeed | null = CareDB.need(this.need);
    return n !== null ? n.sub : '不挑类,都看看';
  }

  private openTea(t: Tea): void {
    const p: TeaParams = { id: t.id };
    router.pushUrl({ url: 'pages/TeaDetail', params: p });
  }

  // 换一个茶类:列表回到最上面(原来在"全部"里滚到一半,切到只有两款的那一类,停的位置就不对了)
  private pick(id: string): void {
    this.need = id;
    try {
      this.scroller.scrollEdge(Edge.Top);
    } catch (e) {
      // 滚动区还没画出来(刚进页面就点了):不用滚
    }
  }

  // 那一排胶囊:"全部" + 每个茶类
  private chips(): TeaNeed[] {
    const out: TeaNeed[] = [];
    const all: TeaNeed = { id: '', name: '全部', sub: '' };
    out.push(all);
    for (const n of CareDB.needs()) {
      out.push(n);
    }
    return out;
  }

  private gap(): number {
    return this.lg() ? fx(14) : sr(12, 10);
  }

  // 茶卡一排放几张。
  //   手机 / 平板竖屏:只按宽度算,2 ~ 4 张。
  //   宽屏(≥ 840):在放得下的范围里(每张至少 160、最宽 320)挑一个最合适的 —— 最后一行别只剩一两张、行数别太多、
  //   整片最好一屏看得完。原来只按宽度算:1642vp 宽的电脑上"养气血"12 款排成 5 + 5 + 2,最后一行只剩两张、右下空一大块,
  //   第三行和底下那句话还被窗口下沿切掉(2026-12-20 深夜用户的截图)。现在同一屏是 6 + 6,两行,不用滚动
  private cols(): number {
    const w: number = this.gridW;
    const gap: number = this.gap();
    if (!this.lg()) {
      return Math.max(2, Math.min(4, Math.floor((w + gap) / sr(176, 160))));
    }
    const n: number = this.list().length;
    // 最多几列 / 最少几列:每张至少 150 宽(再窄八个字的茶名就要缩得很小)、最宽 320(再宽图就太大了)
    const most: number = Math.max(2, Math.min(8, Math.floor((w + gap) / (fx(150) + gap))));
    const least: number = Math.min(most, Math.max(2, Math.ceil((w + gap) / (fx(320) + gap))));
    // 一屏里留给茶卡的高度:滚动区的高度减去标题、底下那句话和留白
    const room: number = Math.max(fx(200), this.viewH - fx(130));
    let best: number = least;
    let bestCost: number = -1;
    for (let c = least; c <= most; c++) {
      const rows: number = Math.max(1, Math.ceil(n / c));
      const last: number = n - (rows - 1) * c;
      const cw: number = (w - (c - 1) * gap) / c;
      // 这么排一共多高:卡片上的图是方的,下面一段字连留白大约 115
      const need: number = rows * (cw + fx(115)) + (rows - 1) * gap;
      const over: number = Math.max(0, need - room) / room;
      const under: number = Math.max(0, room - need) / room;
      // 四样加权:最后一行空多少、行数、一屏放不下多少、页面空着多少(只有 7 款的那一类排成一排小卡,下面空四分之三,不如 4 + 3 两排大卡)
      const cost: number = (1 - last / c) * 1.5 + rows * 0.15 + over * 3 + under * 1.2;
      if (bestCost < 0 || cost < bestCost - 0.001) {
        best = c;
        bestCost = cost;
      }
    }
    return best;
  }

  // 茶卡一行行分开(每行 cols 张)
  private rowsOf(list: Tea[]): Tea[][] {
    const out: Tea[][] = [];
    const n: number = this.cols();
    for (let i = 0; i < list.length; i = i + n) {
      out.push(list.slice(i, i + n));
    }
    return out;
  }

  // 最后一行差几个才满
  private pads(row: Tea[]): number[] {
    const out: number[] = [];
    for (let i = row.length; i < this.cols(); i++) {
      out.push(i);
    }
    return out;
  }

  // 一个茶类的胶囊。手机 / 平板竖屏:只有名字,选中的是这个茶类自己的颜色;
  // 宽屏:前面多一个茶类色的圆点、后面多一个款数,没选中的是白底描边
  @Builder
  chip(n: TeaNeed) {
    if (this.lg()) {
      // 紧凑一点:窗口约 1100vp 宽时八个胶囊正好排成一行(松一点的话最后一个"心情好"会单独掉到第二行)
      Row({ space: fx(6) }) {
        Column()
          .width(fx(8))
          .height(fx(8))
          .borderRadius(999)
          .backgroundColor(this.need === n.id ? C.WHITE : CareDB.toneOf(n.id))
        Text(n.name)
          .fontSize(fx(15))
          .fontWeight(FontWeight.Bold)
          .fontColor(this.need === n.id ? C.WHITE : C.TEXT)
          .maxLines(1)
        Text(`${this.listOf(n.id).length}`)
          .fontSize(fx(13))
          .fontWeight(FontWeight.Bold)
          .fontColor(this.need === n.id ? 'rgba(255,255,255,0.92)' : C.MUTED)
      }
      .alignItems(VerticalAlign.Center)
      .padding({ left: fx(12), right: fx(12), top: fx(9), bottom: fx(9) })
      .margin({ right: fx(7), bottom: fx(8) })
      .border({ width: 1, color: this.need === n.id ? CareDB.toneOf(n.id) : C.LINE })
      .borderRadius(999)
      .backgroundColor(this.need === n.id ? CareDB.toneOf(n.id) : C.CARD)
      .onClick(() => {
        this.pick(n.id);
      })
    } else {
      Text(n.name)
        .fontSize(sr(15, 14))
        .fontWeight(FontWeight.Bold)
        .fontColor(this.need === n.id ? C.WHITE : C.TEXT)
        .backgroundColor(this.need === n.id ? CareDB.toneOf(n.id) : C.CARD)
        .border({ width: 1, color: this.need === n.id ? CareDB.toneOf(n.id) : C.LINE })
        .borderRadius(999)
        .padding({ left: sr(15, 13), right: sr(15, 13), top: sr(8, 7), bottom: sr(8, 7) })
        .flexShrink(0)
        .onClick(() => {
          this.pick(n.id);
        })
    }
  }

  // 胶囊这一排:宽屏放不下自动换行(Flex 换行),手机 / 平板竖屏横着划
  @Builder
  chipRow() {
    if (this.lg()) {
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(this.chips(), (n: TeaNeed) => {
          this.chip(n)
        }, (n: TeaNeed) => `${n.id}-${this.need === n.id ? 1 : 0}-${this.listOf(n.id).length}`)
      }
      .width('100%')
    } else {
      Scroll() {
        Row({ space: sr(8, 8) }) {
          ForEach(this.chips(), (n: TeaNeed) => {
            this.chip(n)
          }, (n: TeaNeed) => `${n.id}-${this.need === n.id ? 1 : 0}`)
        }
        .padding({ left: sr(2, 2), right: sr(2, 2) })
      }
      .width('100%')
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .align(Alignment.Start)
    }
  }

  // 手机 / 平板竖屏,选了茶类时顶部那一张:茶类图 + 渐变 + 茶类名 + 一句话 + 款数。渐变用这个茶类自己的颜色
  @Builder
  banner() {
    Stack({ alignContent: Alignment.BottomStart }) {
      Image(CarePics.need(this.need))
        .width('100%')
        .height(sr(156, 134))
        .objectFit(ImageFit.Cover)
        .draggable(false)
      Column()
        .width('100%')
        .height('70%')
        .linearGradient({ angle: 180, colors: [['rgba(6,64,60,0)', 0], [CareDB.deepOf(this.need), 1]] })
      Column({ space: sr(3, 2) }) {
        Text(this.title())
          .fontSize(sr(25, 22))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.WHITE)
          .maxLines(1)
        Text(`${this.sub()} · ${this.list().length} 款`)
          .fontSize(sr(13, 12))
          .fontColor('rgba(255,255,255,0.94)')
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
      .padding({ left: sr(16, 14), right: sr(120, 100), bottom: sr(12, 10) })
    }
    .width('100%')
    .height(sr(156, 134))
    .borderRadius(fx(24))
    .clip(true)
    .shadow(shCard())
  }

  // 手机 / 平板竖屏,"全部"时没有横幅:一行"全部茶饮  N 款"
  @Builder
  plainHead() {
    Row({ space: sr(8, 6) }) {
      Text(this.title())
        .fontSize(sr(20, 18))
        .fontWeight(FontWeight.Bold)
        .fontColor(C.TEXT)
      Text(`${this.list().length} 款`)
        .fontSize(sr(13, 12))
        .fontColor(C.MUTED)
        .margin({ top: sr(4, 3) })
    }
    .width('100%')
    .padding({ left: sr(6, 4), right: sr(6, 4) })
  }

  // 宽屏:一行标题(色条 + 茶类名 + 一句话 …… 款数)。不用带图的横幅:那张图和这一类第一张茶卡是同一张照片,而且要多占 150 高,
  // 茶卡就得多滚一行
  @Builder
  wideHead() {
    Row({ space: fx(10) }) {
      Column()
        .width(fx(5))
        .height(fx(22))
        .borderRadius(999)
        .backgroundColor(CareDB.toneOf(this.need))
        .flexShrink(0)
      Text(this.title())
        .fontSize(fx(22))
        .fontWeight(FontWeight.Bold)
        .fontColor(this.need.length > 0 ? CareDB.toneOf(this.need) : C.TEXT)
        .maxLines(1)
        .flexShrink(0)
      Text(this.sub())
        .fontSize(fx(14))
        .fontColor(C.MUTED)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      Text(`${this.list().length} 款`)
        .fontSize(fx(13))
        .fontWeight(FontWeight.Bold)
        .fontColor(C.MUTED)
        .flexShrink(0)
    }
    .width('100%')
    .padding({ left: fx(4), right: fx(4), top: fx(2) })
    .alignItems(VerticalAlign.Center)
  }

  // 茶卡:一行行摆,每张一样宽(按权重分),最后一行不满的补空位
  @Builder
  teaGrid() {
    Column({ space: this.gap() }) {
      ForEach(this.rowsOf(this.list()), (row: Tea[], r: number) => {
        Row({ space: this.gap() }) {
          ForEach(row, (t: Tea) => {
            TeaCard({
              code: t.id, name: t.name, effect: t.effect, state: this.stateOf(t), warn: this.warnLevel(t), off: t.off, w: 0,
              onTap: (): void => {
                this.openTea(t);
              }
            })
              .layoutWeight(1)
          }, (t: Tea) => `${t.id}-${this.warnLevel(t)}-${this.gen}`)
          ForEach(this.pads(row), (k: number) => {
            Column()
              .layoutWeight(1)
          }, (k: number) => `pad-${r}-${k}`)
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
      }, (row: Tea[], r: number) => `${r}-${row.length}-${this.cols()}`)
    }
    .width('100%')
    .onAreaChange((_old: Area, now: Area): void => {
      const w: number = Number(now.width);
      if (w > 0) {
        this.gridW = Math.round(w);
      }
    })
  }

  // 实话:茶饮不能代替治疗
  @Builder
  disclaimer() {
    Row({ space: sr(8, 6) }) {
      Text('茶饮是日常调理,不是药,不能代替治疗。有慢性病、正在吃药、怀孕或哺乳,喝之前先问医生。')
        .fontSize(sr(12, 11))
        .fontColor(C.MUTED)
        .lineHeight(sr(17, 16))
        .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .padding({ left: sr(6, 4), right: sr(6, 4) })
  }

  // ---------------- 页面 ----------------
  // 顶上返回 + 标题;宽屏下面紧接着一排茶类胶囊(不跟着滚);再下面滚动:胶囊(手机)/ 横幅或标题 → 茶卡 → 底下那句话
  @Builder
  pageBody() {
    Stack({ alignContent: Alignment.Top }) {
      Glow()
      Column() {
        ListNavBar({
          title: this.lg() ? '茶类' : this.title(), onTap: () => {
            router.back();
          }
        })
          .width('100%')
          .padding({ left: this.lg() ? fx(10) : fx(16), right: this.lg() ? fx(10) : fx(16), top: fx(10), bottom: fx(6) })

        if (this.lg()) {
          Column() {
            this.chipRow()
          }
          .width('100%')
          .padding({ left: fx(24), right: fx(10), top: fx(2), bottom: fx(2) })
          .alignItems(HorizontalAlign.Start)
        }

        Scroll(this.scroller) {
          Column({ space: this.lg() ? fx(14) : sr(14, 12) }) {
            if (!this.lg()) {
              // 茶类切换(横着划)
              this.chipRow()
            }
            if (this.lg()) {
              this.wideHead()
            } else if (this.need.length > 0) {
              this.banner()
            } else {
              this.plainHead()
            }

            this.teaGrid()
            this.disclaimer()
          }
          .width('100%')
          .padding({
            left: this.lg() ? fx(24) : sr(16, 16), right: this.lg() ? fx(24) : sr(16, 16),
            top: this.lg() ? fx(8) : sr(4, 4), bottom: this.lg() ? fx(28) : sr(24, 24)
          })
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .align(Alignment.Top)
        .onAreaChange((_old: Area, now: Area): void => {
          const h: number = Number(now.height);
          if (h > 0) {
            this.viewH = Math.round(h);
          }
        })
      }
      .width('100%')
      .height('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C.BG)
  }

  build() {
    Column() {
      // 宽屏(平板 / 电脑):左边是主界面那条侧边导航,这一页的内容在右边;手机上就是整页
      FitFrame() {
        SubPage({
          maxW: this.lg() ? 1240 : 860,
          items: this.role === 'family' ? FAMILY_NAV : ELDER_NAV,
          role: this.role,
          name: this.role === 'family' ? Store.familyName() : Store.elderName(),
          onPick: (idx: number): void => {
            goMainTab(this.role, idx);
          },
          content: (): void => {
            this.pageBody();
          }
        })
      }
    }
    .width('100%')
    .height('100%')
  }
}
