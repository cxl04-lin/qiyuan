// 忌口页:查"这种药要忌什么"(按药)和"这样东西谁要忌"(按食物)。老人端、家人端共用。
//   · 从别的页面点某种药进来(focus = 药名):最上面直接是这种药的全部忌口
//   · 搜索框里打药名 → 列出对得上的药,点一下展开忌口;打的是食物(酒、西柚、浓茶……)→ 按说法归类,列出忌它的药
//   · 没在搜索时:老人端先列"你在吃的药";下面是"常见食物"和"药品类别"两组入口
// 按食物找药走的是本机数据库的联表查询(DrugRepo.drugsAvoiding:drug_diet ⋈ drug)。
import { router } from '@kit.ArkUI';
import { C, sr } from '../common/Theme';
import { Store } from '../common/Store';
import { DietParams, Medication } from '../common/Model';
import { DrugDB, DrugInfo } from '../common/DrugDB';
import { CategoryCount, DrugRepo, FoodConflict } from '../common/DrugRepo';
import { DietList } from '../common/DietKit';
import { DietFoods, FoodKey } from '../common/DietFood';
import { CareCheck, MedKnown } from '../common/CareCheck';
import { Ic } from '../common/Ui';
import { CircleBtn, Glow, Sec } from '../common/Kit';
import { FitFrame } from '../common/Fit';
import { goMainTab, SubPage } from '../common/Dash';
import { NAV_ITEMS as ELDER_NAV } from './ElderMain';
import { NAV_ITEMS as FAMILY_NAV } from './FamilyMain';

// "按食物找药"的结果按说法归的一类:同一句话(同一种忌法)对应的一串药
class ConflictGroup {
  key: string = '';
  food: string = '';
  reason: string = '';
  kind: string = '';      // avoid 忌 / limit 少吃 / how 服法
  level: number = 0;
  drugs: string[] = [];
}

// 小标签:严禁 / 忌 / 少吃 / 隔开(忌口页里的药行和食物行共用)
@Component
struct DietTag {
  @Prop text: string = '';
  @Prop kind: string = 'avoid';
  @Prop level: number = 0;

  build() {
    Text(this.text)
      .fontSize(sr(11, 10))
      .fontWeight(FontWeight.Bold)
      .fontColor(this.kind === 'avoid' ? (this.level >= 3 ? C.SOS_TX : C.ORANGE_TX) : C.PRIMARY_DK)
      .backgroundColor(this.kind === 'avoid' ? (this.level >= 3 ? C.SOS_T : C.ORANGE_TINT) : C.TINT)
      .borderRadius(6)
      .padding({ left: sr(6, 5), right: sr(6, 5), top: sr(2, 2), bottom: sr(2, 2) })
      .flexShrink(0)
  }
}

// 顶部导航:左边白色圆钮(返回),标题居中
@Component
struct DietNavBar {
  @Prop title: string = '';
  onTap: () => void = (): void => {
  };

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Row() {
        CircleBtn({
          icon: 'left', kind: 'white', d: sr(40, 40), onTap: () => {
            this.onTap();
          }
        })
      }
      .width('100%')
      Text(this.title)
        .fontSize(sr(22, 20))
        .fontWeight(FontWeight.Bold)
        .fontColor(C.TEXT)
        .maxLines(1)
    }
    .width('100%')
  }
}

// 搜索结果里的一种药:点一下展开 / 收起全部忌口
@Component
struct DrugFold {
  @Prop info: DrugInfo = DrugDB.blank();
  @Prop open: boolean = false;
  @Prop last: boolean = false;
  onTap: () => void = (): void => {
  };

  private isBan(): boolean {
    return this.info.avoidLevel >= 3;
  }

  private brief(): string {
    const b: string = DrugDB.avoidBrief(this.info, 3);
    if (this.info.avoidLevel >= 3) {
      return `严禁:${b}`;
    }
    return b.length > 0 ? `忌:${b}` : '没有特别的忌口记录';
  }

  build() {
    Column() {
      Row({ space: sr(10, 10) }) {
        Column({ space: sr(2, 2) }) {
          Text(this.info.name)
            .fontSize(sr(16, 15))
            .fontWeight(FontWeight.Medium)
            .fontColor(C.TEXT)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Row({ space: sr(6, 6) }) {
            Text(`${this.info.category} · ${this.info.dose}`)
              .fontSize(sr(12, 12))
              .fontColor(C.MUTED)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
            Text(this.brief())
              .fontSize(sr(12, 12))
              .fontWeight(FontWeight.Bold)
              .fontColor(this.isBan() ? C.SOS_TX : (this.info.avoidLevel > 0 ? C.ORANGE_TX : C.MUTED))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .flexShrink(0)
              .constraintSize({ maxWidth: '52%' })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        Ic({ name: this.open ? 'down' : 'right', sz: sr(18, 17), color: C.CHEV, sw: 2.2 })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .constraintSize({ minHeight: sr(60, 56) })
      .padding({ left: sr(16, 16), right: sr(16, 16), top: sr(10, 9), bottom: sr(10, 9) })
      .onClick(() => {
        this.onTap();
      })
      if (this.open) {
        DietList({ info: this.info, padX: sr(16, 16) })
          .padding({ bottom: sr(6, 5) })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .border({ width: { bottom: this.last ? 0 : 0.8 }, color: { bottom: C.LINE } })
  }
}

// "按食物找药"里的一类:一句忌法 + 忌它的药有多少种;点一下把药名摊开,再点药名看那种药的全部忌口
@Component
struct GroupRow {
  @Prop g: ConflictGroup = new ConflictGroup();
  @Prop open: boolean = false;
  @Prop last: boolean = false;
  onToggle: () => void = (): void => {
  };
  onPick: (name: string) => void = (_name: string): void => {
  };

  private tagText(): string {
    if (this.g.kind === 'avoid') {
      return this.g.level >= 3 ? '严禁' : '忌';
    }
    return this.g.kind === 'limit' ? '少吃' : '隔开';
  }

  build() {
    Column() {
      Row({ space: sr(10, 10) }) {
        DietTag({ text: this.tagText(), kind: this.g.kind, level: this.g.level })
          .margin({ top: sr(3, 3) })
        Column({ space: sr(2, 2) }) {
          Text(this.g.food)
            .fontSize(sr(15, 14))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.TEXT)
            .lineHeight(sr(21, 19))
          Text(this.g.reason)
            .fontSize(sr(12, 12))
            .fontColor(C.MUTED)
            .lineHeight(sr(18, 17))
          Text(`${this.g.drugs.length} 种药`)
            .fontSize(sr(12, 12))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.PRIMARY_DK)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        Ic({ name: this.open ? 'down' : 'right', sz: sr(16, 15), color: C.CHEV, sw: 2.2 })
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
      .padding({ left: sr(16, 16), right: sr(16, 16), top: sr(10, 9), bottom: sr(10, 9) })
      .onClick(() => {
        this.onToggle();
      })
      if (this.open) {
        Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
          ForEach(this.g.drugs, (name: string) => {
            Text(name)
              .fontSize(sr(13, 12))
              .fontColor(C.TEXT)
              .backgroundColor(C.GRAY)
              .borderRadius(999)
              .padding({ left: sr(10, 10), right: sr(10, 10), top: sr(5, 5), bottom: sr(5, 5) })
              .margin({ left: sr(6, 6), bottom: sr(8, 8) })
              .onClick(() => {
                this.onPick(name);
              })
          }, (name: string) => `${this.g.key}-${name}`)
        }
        .width('100%')
        .padding({ left: sr(10, 10), right: sr(16, 16), bottom: sr(6, 5) })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .border({ width: { bottom: this.last ? 0 : 0.8 }, color: { bottom: C.LINE } })
  }
}

@Entry
@Component
struct DietPage {
  @StorageLink('meds') meds: Medication[] = [];
  @StorageLink('role') role: string = 'elder';
  // 药库是从本机数据库异步读出来的:读完让列表重画一遍
  @StorageLink('drugDbReady') @Watch('onDb') dbReady: boolean = false;
  @State q: string = '';              // 搜索框里的字
  @State focus: string = '';          // 正在看某一种药的全部忌口(药名;'' = 没在看)
  @State food: string = '';           // 选中的食物:显示的名字('' = 没按食物查)
  @State foodKeys: string[] = [];     // 它拿去查库的几种叫法
  @State cat: string = '';            // 选中的药品类别('' = 没按类别查)
  @State open: string = '';           // 展开着的那种药(药名)
  @State openGroup: string = '';      // 摊开着的那一类忌法
  @State conflicts: FoodConflict[] = [];
  @State cats: CategoryCount[] = [];
  @State gen: number = 0;

  aboutToAppear(): void {
    const raw: DietParams | undefined = router.getParams() as DietParams | undefined;
    if (raw !== null && raw !== undefined) {
      this.focus = raw.name;
      if (raw.food.length > 0) {
        this.setFood(raw.food, [raw.food]);
      }
    }
    Store.init();
    this.loadCats();
    this.gen = this.gen + 1;
  }

  private onDb(): void {
    this.gen = this.gen + 1;
    if (this.foodKeys.length > 0) {
      this.runFood();
    }
    this.loadCats();
  }

  // 药库里每个类别有多少种药(数据库 GROUP BY)
  private loadCats(): void {
    DrugRepo.ensure().then((ok: boolean): void => {
      if (!ok) {
        return;
      }
      DrugRepo.categoryCounts().then((list: CategoryCount[]): void => {
        this.cats = list;
      });
    });
  }

  private setFood(label: string, keys: string[]): void {
    this.food = label;
    this.foodKeys = keys;
    this.openGroup = '';
    this.runFood();
  }

  // 按食物找药(数据库联表查询)
  private runFood(): void {
    if (this.foodKeys.length === 0) {
      this.conflicts = [];
      return;
    }
    const want: string = this.food;
    DrugRepo.drugsAvoiding(this.foodKeys).then((list: FoodConflict[]): void => {
      // 查的过程中又换了食物:丢掉这次的结果
      if (want === this.food) {
        this.conflicts = list;
      }
    });
  }

  private medList(): MedKnown[] {
    return CareCheck.medsOf(this.meds);
  }

  // 搜索框里的字 → 对得上的药(最多 10 种)
  private drugHits(): DrugInfo[] {
    const s: string = this.q.trim();
    if (s.length === 0) {
      return [];
    }
    const byName: DrugInfo[] = DrugDB.suggest(s);
    return byName.length > 0 ? byName : DrugDB.match(s).slice(0, 10);
  }

  private categoryDrugs(): DrugInfo[] {
    const out: DrugInfo[] = [];
    for (const d of DrugDB.all()) {
      if (d.category === this.cat) {
        out.push(d);
      }
    }
    return out;
  }

  // 按食物查出来的结果按说法归类(同一句话的药归成一类)
  private groups(): ConflictGroup[] {
    const out: ConflictGroup[] = [];
    const pos: Map<string, number> = new Map<string, number>();
    for (const c of this.conflicts) {
      const key: string = `${c.kind}|${c.level}|${c.food}|${c.reason}`;
      const at: number | undefined = pos.get(key);
      if (at === undefined) {
        const g: ConflictGroup = {
          key: `${out.length}`, food: c.food, reason: c.reason, kind: c.kind, level: c.level, drugs: [c.name]
        };
        pos.set(key, out.length);
        out.push(g);
      } else if (!out[at].drugs.includes(c.name)) {
        out[at].drugs.push(c.name);
      }
    }
    return out;
  }

  // 一共涉及多少种药(去重)
  private foodDrugCount(gs: ConflictGroup[]): number {
    const seen: string[] = [];
    for (const g of gs) {
      for (const n of g.drugs) {
        if (!seen.includes(n)) {
          seen.push(n);
        }
      }
    }
    return seen.length;
  }

  private onQuery(v: string): void {
    this.q = v;
    this.food = '';
    this.foodKeys = [];
    this.cat = '';
    this.focus = '';
    this.open = '';
    this.openGroup = '';
    const s: string = v.trim();
    // 先看是不是常见食物("酒""盐""茶"这些字药名里也可能带,比如酒石酸美托洛尔,所以食物优先);
    // 不是食物、又对得上药名 → 列药;都对不上 → 还按食物查一遍(查不到页面会说没有)
    const f: FoodKey | null = DietFoods.find(s);
    if (s.length > 0 && f !== null) {
      this.setFood(f.label, f.keys);
    } else if (s.length === 0 || this.drugHits().length > 0) {
      this.conflicts = [];
    } else {
      this.setFood(s, [s]);
    }
  }

  private pickFood(f: FoodKey): void {
    this.q = '';
    this.cat = '';
    this.focus = '';
    this.open = '';
    if (this.food === f.label) {
      this.food = '';
      this.foodKeys = [];
      this.conflicts = [];
    } else {
      this.setFood(f.label, f.keys);
    }
  }

  private pickCat(c: CategoryCount): void {
    this.q = '';
    this.focus = '';
    this.open = '';
    this.cat = this.cat === c.category ? '' : c.category;
  }

  // 选中态的小胶囊(食物 / 类别共用)
  @Builder
  chip(label: string, on: boolean, onTap: () => void) {
    Text(label)
      .fontSize(sr(14, 14))
      .fontWeight(FontWeight.Bold)
      .fontColor(on ? C.WHITE : C.PRIMARY_DK)
      .backgroundColor(on ? C.PRIMARY : C.TINT)
      .borderRadius(999)
      .padding({ left: sr(13, 12), right: sr(13, 12), top: sr(7, 7), bottom: sr(7, 7) })
      .margin({ right: sr(8, 8), bottom: sr(8, 8) })
      .onClick(() => {
        onTap();
      })
  }

  // 搜索框
  @Builder
  searchBox() {
    Row({ space: sr(8, 8) }) {
      Ic({ name: 'search', sz: sr(18, 18), color: C.MUTED, sw: 2.2 })
      TextInput({ placeholder: '输入药名或食物:阿司匹林、酒、西柚', text: this.q })
        .fontSize(sr(15, 15))
        .fontColor(C.TEXT)
        .placeholderColor(C.MUTED)
        .placeholderFont({ size: sr(13, 13) })
        .backgroundColor(Color.Transparent)
        .padding({ left: 0, right: 0 })
        .height(sr(42, 42))
        .layoutWeight(1)
        .onChange((v: string) => {
          this.onQuery(v);
        })
      if (this.q.length > 0) {
        Ic({ name: 'x', sz: sr(16, 16), color: C.MUTED, sw: 2.4 })
          .padding(sr(4, 4))
          .onClick(() => {
            this.onQuery('');
          })
      }
    }
    .width('100%')
    .height(sr(48, 46))
    .padding({ left: sr(16, 16), right: sr(12, 12) })
    .backgroundColor(C.CARD)
    .borderRadius(999)
  }

  // 没在搜索、没选食物和类别时的默认内容
  @Builder
  idleBody() {
    if (this.role === 'elder') {
      Sec({ text: this.medList().length > 0 ? '你在吃的药 · 点一种看忌口' : '你在吃的药' })
      if (this.medList().length === 0) {
        Text('还没有添加药品')
          .fontSize(sr(14, 14))
          .fontColor(C.MUTED)
          .width('100%')
          .padding({ left: sr(6, 6), right: sr(6, 6) })
      } else {
        Column() {
          ForEach(this.medList(), (k: MedKnown, idx: number) => {
            if (k.info !== null) {
              DrugFold({
                info: k.info, open: this.open === k.name, last: idx === this.medList().length - 1, onTap: () => {
                  this.open = this.open === k.name ? '' : k.name;
                }
              })
            } else {
              Row() {
                Text(`${k.name}(药库没有收录,以药盒说明书为准)`)
                  .fontSize(sr(14, 14))
                  .fontColor(C.MUTED)
                  .maxLines(2)
                  .layoutWeight(1)
              }
              .width('100%')
              .padding({ left: sr(16, 16), right: sr(16, 16), top: sr(12, 11), bottom: sr(12, 11) })
              .border({ width: { bottom: idx === this.medList().length - 1 ? 0 : 0.8 }, color: { bottom: C.LINE } })
            }
          }, (k: MedKnown) => `m-${k.name}-${this.open === k.name ? 1 : 0}-${this.gen}`)
        }
        .width('100%')
        .backgroundColor(C.CARD)
        .borderRadius(sr(24, 22))
        .clip(true)
      }
    }

    Sec({ text: '常见食物,谁要忌' })
    Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
      ForEach(DietFoods.all(), (f: FoodKey) => {
        this.chip(f.label, this.food === f.label, (): void => {
          this.pickFood(f);
        })
      }, (f: FoodKey) => `food-${f.label}`)
    }
    .width('100%')

    Sec({ text: '按类别找药' })
    if (this.cats.length === 0) {
      Text('药库还在准备……')
        .fontSize(sr(14, 14))
        .fontColor(C.MUTED)
        .width('100%')
        .padding({ left: sr(6, 6), right: sr(6, 6) })
    }
    Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
      ForEach(this.cats, (c: CategoryCount) => {
        this.chip(`${c.category} ${c.count}`, this.cat === c.category, (): void => {
          this.pickCat(c);
        })
      }, (c: CategoryCount) => `cat-${c.category}`)
    }
    .width('100%')
  }

  @Builder
  pageBody() {
    Stack({ alignContent: Alignment.Top }) {
      Glow()
      Column() {
        DietNavBar({
          title: '忌口', onTap: () => {
            router.back();
          }
        })
          .width('100%')
          .padding({ left: sr(16, 16), right: sr(16, 16), top: sr(10, 10), bottom: sr(6, 6) })

        Scroll() {
          Column({ space: sr(8, 8) }) {
            this.searchBox()

            if (this.focus.length > 0) {
              // 正在看某一种药的全部忌口
              Row({ space: sr(8, 8) }) {
                Text(this.focus)
                  .fontSize(sr(22, 21))
                  .fontWeight(FontWeight.Bold)
                  .fontColor(C.TEXT)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                Text('收起')
                  .fontSize(sr(14, 14))
                  .fontWeight(FontWeight.Bold)
                  .fontColor(C.PRIMARY_DK)
                  .padding(sr(6, 6))
                  .onClick(() => {
                    this.focus = '';
                  })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
              .padding({ left: sr(6, 6), right: sr(6, 6), top: sr(8, 8) })
              if (DrugDB.find(this.focus) !== null) {
                DietList({ info: DrugDB.find(this.focus) })
              } else {
                Text('药库里没有收录这种药。请以药盒里的说明书和医生的嘱咐为准')
                  .fontSize(sr(14, 14))
                  .fontColor(C.MUTED)
                  .lineHeight(sr(21, 20))
                  .width('100%')
                  .padding({ left: sr(6, 6), right: sr(6, 6) })
              }
            } else if (this.food.length > 0) {
              // 按食物找药(搜索框里打的是食物时 q 不为空,所以要先于"按药名"判断)
              Sec({ text: `忌口里提到「${this.food}」的` }) {
                Text(`${this.foodDrugCount(this.groups())} 种药`)
                  .fontSize(sr(13, 12))
                  .fontColor(C.MUTED)
              }
              if (this.conflicts.length === 0) {
                Text('药库里没有忌口里提到它的条目(不代表可以随便吃,以说明书为准)')
                  .fontSize(sr(14, 14))
                  .fontColor(C.MUTED)
                  .lineHeight(sr(21, 20))
                  .width('100%')
                  .padding({ left: sr(6, 6), right: sr(6, 6) })
              } else {
                Column() {
                  ForEach(this.groups(), (g: ConflictGroup, idx: number) => {
                    GroupRow({
                      g: g, open: this.openGroup === g.key, last: idx === this.groups().length - 1, onToggle: () => {
                        this.openGroup = this.openGroup === g.key ? '' : g.key;
                      }, onPick: (name: string): void => {
                        this.focus = name;
                      }
                    })
                  }, (g: ConflictGroup) => `${g.key}-${this.openGroup === g.key ? 1 : 0}-${this.food}`)
                }
                .width('100%')
                .backgroundColor(C.CARD)
                .borderRadius(sr(24, 22))
                .clip(true)
              }
            } else if (this.drugHits().length > 0) {
              // 搜索的是药名
              Sec({ text: `对得上的药 · ${this.drugHits().length} 种` })
              Column() {
                ForEach(this.drugHits(), (d: DrugInfo, idx: number) => {
                  DrugFold({
                    info: d, open: this.open === d.name, last: idx === this.drugHits().length - 1, onTap: () => {
                      this.open = this.open === d.name ? '' : d.name;
                    }
                  })
                }, (d: DrugInfo) => `q-${d.name}-${this.open === d.name ? 1 : 0}`)
              }
              .width('100%')
              .backgroundColor(C.CARD)
              .borderRadius(sr(24, 22))
              .clip(true)
            } else if (this.cat.length > 0) {
              // 按类别找药
              Sec({ text: `${this.cat} · ${this.categoryDrugs().length} 种` })
              Column() {
                ForEach(this.categoryDrugs(), (d: DrugInfo, idx: number) => {
                  DrugFold({
                    info: d, open: this.open === d.name, last: idx === this.categoryDrugs().length - 1, onTap: () => {
                      this.open = this.open === d.name ? '' : d.name;
                    }
                  })
                }, (d: DrugInfo) => `c-${d.name}-${this.open === d.name ? 1 : 0}`)
              }
              .width('100%')
              .backgroundColor(C.CARD)
              .borderRadius(sr(24, 22))
              .clip(true)
            } else {
              this.idleBody()
            }

            // 药库的情况(本机数据库、多少种、多少条)
            Text(DrugRepo.info())
              .fontSize(sr(11, 11))
              .fontColor(C.MUTED)
              .width('100%')
              .padding({ left: sr(6, 6), right: sr(6, 6), top: sr(12, 11) })
            Text('忌口整理自药品说明书、FDA 与 NHS / MedlinePlus 的用药饮食提示、国内指南和国家卫健委食养指南。仅供参考,以药盒说明书和医嘱为准。')
              .fontSize(sr(11, 11))
              .fontColor(C.MUTED)
              .lineHeight(sr(16, 15))
              .width('100%')
              .padding({ left: sr(6, 6), right: sr(6, 6), top: sr(2, 2), bottom: sr(20, 20) })
          }
          .width('100%')
          .padding({ left: sr(16, 16), right: sr(16, 16), top: sr(4, 4) })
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
      // 宽屏(平板 / 电脑):左边是主界面那条侧边导航,这一页的内容居中限宽;手机上就是原来的整页
      FitFrame() {
        SubPage({
          maxW: 900,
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
