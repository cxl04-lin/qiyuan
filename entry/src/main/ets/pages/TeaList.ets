// 茶类页(养生页点一个茶类进来):上面一排茶类能随手切,下面是这一类的全部茶饮(带图的卡片),点一张进做法页。
// 筛选和标记跟养生页是同一套:按人群(老人 / 上班族)取适合的茶,和"在吃的药"有交叉的标"先问医生 / 和药要留意"。
// 宽屏(平板 / 电脑)和茶饮详情页一样,套 SubPage 的骨架(左边侧边导航,内容居中限宽);手机竖屏就是整页。
import { router } from '@kit.ArkUI';
import { C, fx, sr, shCard } from '../common/Theme';
import { Store } from '../common/Store';
import { Medication, TeaListParams, TeaParams } from '../common/Model';
import { CareDB, Tea, TeaNeed } from '../common/CareDB';
import { CareCheck, MedKnown } from '../common/CareCheck';
import { CarePics } from '../common/CarePics';
import { FitFrame } from '../common/Fit';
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
  @State need: string = '';          // 当前的茶类('' = 全部)
  @State gen: number = 0;
  @State gridW: number = 0;          // 卡片那一片量到的宽度(vp)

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

  // 上面那一排:"全部" + 每个茶类
  private chips(): TeaNeed[] {
    const out: TeaNeed[] = [];
    const all: TeaNeed = { id: '', name: '全部', sub: '' };
    out.push(all);
    for (const n of CareDB.needs()) {
      out.push(n);
    }
    return out;
  }

  // 一排放几张:按卡片那一片的宽度算,手机两张,平板 / 电脑最多四张
  private gap(): number {
    return sr(12, 10);
  }

  private cols(): number {
    return Math.max(2, Math.min(4, Math.floor((this.gridW + this.gap()) / sr(176, 160))));
  }

  private cardW(): number {
    const w: number = this.gridW > 0 ? this.gridW : 172;
    return Math.floor((w - (this.cols() - 1) * this.gap()) / this.cols());
  }

  @Builder
  chip(n: TeaNeed) {
    Text(n.name)
      .fontSize(sr(15, 14))
      .fontWeight(FontWeight.Bold)
      .fontColor(this.need === n.id ? C.WHITE : C.PRIMARY_DK)
      .backgroundColor(this.need === n.id ? C.CARE : C.TINT)
      .borderRadius(999)
      .padding({ left: sr(15, 13), right: sr(15, 13), top: sr(8, 7), bottom: sr(8, 7) })
      .flexShrink(0)
      .onClick(() => {
        this.need = n.id;
      })
  }

  // 选了茶类时顶部那一张:茶类图 + 渐变 + 茶类名 + 一句话 + 款数
  @Builder
  banner() {
    Stack({ alignContent: Alignment.BottomStart }) {
      Image(CarePics.need(this.need))
        .width('100%')
        .height(sr(156, 134))
        .objectFit(ImageFit.Cover)
      Column()
        .width('100%')
        .height('70%')
        .linearGradient({ angle: 180, colors: [['rgba(6,64,60,0)', 0], ['rgba(6,64,60,0.84)', 1]] })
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

  // 页面主体
  @Builder
  pageBody() {
    Stack({ alignContent: Alignment.Top }) {
      Glow()
      Column() {
        ListNavBar({
          title: this.title(), onTap: () => {
            router.back();
          }
        })
          .width('100%')
          .padding({ left: fx(16), right: fx(16), top: fx(10), bottom: fx(6) })

        Scroll() {
          Column({ space: sr(14, 12) }) {
            // 茶类切换(横着划)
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

            if (this.need.length > 0) {
              this.banner()
            } else {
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

            // 这一类(或全部)的茶,一张卡一款
            Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween }) {
              ForEach(this.list(), (t: Tea) => {
                TeaCard({
                  code: t.id, name: t.name, effect: t.effect, state: this.stateOf(t), warn: this.warnLevel(t), off: t.off,
                  w: this.cardW(), onTap: (): void => {
                    this.openTea(t);
                  }
                })
              }, (t: Tea) => `${t.id}-${this.warnLevel(t)}-${this.gen}-${this.cardW()}`)
            }
            .width('100%')
            .onAreaChange((_old: Area, now: Area): void => {
              const w: number = Number(now.width);
              if (w > 0) {
                this.gridW = Math.round(w);
              }
            })

            // 实话:茶饮不能代替治疗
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
          .width('100%')
          .padding({ left: sr(16, 16), right: sr(16, 16), top: sr(4, 4), bottom: sr(24, 24) })
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .align(Alignment.Top)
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
      // 宽屏(平板 / 电脑):左边是主界面那条侧边导航,这一页的内容居中限宽;手机上就是整页
      FitFrame() {
        SubPage({
          maxW: 860,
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
