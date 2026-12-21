// 茶饮详情页(养生页点进来):材料、做法、怎么喝、适合谁、不适合谁、和在吃的药有没有关系、资料依据。
// 没有按钮,只看不操作。"和药的关系":老人端拿用药计划逐种对(有交叉就写出来);另外不管哪种身份,都写出哪味材料和哪类药有关系。
// 2026-12-18 晚用户看过后改了两处:①"视频讲解"只放真人实操拍的视频(CareShow.videoOf 里填了才显示这一块),不再放动画式的做法讲解;
// ②资料依据在页面上只留一个入口,点进去(pages/CareSources)才看每一条。
// 多端(2026-12-20 晚重排;用户说"多端适配还是很难看",原来宽屏也是挤在 860 宽的居中一栏里、两边空着):
//   · ≥ 840vp(平板横屏 / 电脑):内容铺到最宽 1240,左右分栏 —— 上面一行左边是这款茶的大图 + 茶名 / 功效 / 材料,右边是材料表、做法、
//     "适合 / 不适合";下面一行左边"和药的关系"、右边资料依据(每一条来源列一行);两行里两栏的底边各自对齐(见 common/Dash 的 DashCols)
//   · 手机和 600 ~ 839(平板竖屏):原来的单栏版式(居中限宽 860)
// 茶类小标、偏温偏凉小标各有自己的颜色(CareDB.toneOf / warmTone;2026-12-20 晚用户说茶类颜色都一样很怪)
import { router } from '@kit.ArkUI';
import { C, fx, shLg } from '../common/Theme';
import { Store } from '../common/Store';
import { Medication, TeaParams } from '../common/Model';
import { CareDB, CareSource, Herb, MedCaution, Tea } from '../common/CareDB';
import { CareCheck, MedKnown } from '../common/CareCheck';
import { CarePics } from '../common/CarePics';
import { CareShow } from '../common/CareShow';
import { Ic } from '../common/Ui';
import { CircleBtn, Glow, RowItem, WhiteCard } from '../common/Kit';
import { Fit, FitFrame } from '../common/Fit';
import { DashCols, goMainTab, SubPage } from '../common/Dash';
import { TeaLesson } from '../views/TeaLesson';
import { SrcParams } from './CareSources';
import { NAV_ITEMS as ELDER_NAV } from './ElderMain';
import { NAV_ITEMS as FAMILY_NAV } from './FamilyMain';

// 顶部导航:左边白色圆钮(返回),标题居中
@Component
struct TeaNavBar {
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
    }
    .width('100%')
  }
}

@Entry
@Component
struct TeaDetail {
  @StorageLink('meds') meds: Medication[] = [];
  @StorageLink('role') role: string = 'elder';
  @StorageLink('drugDbReady') @Watch('onDb') dbReady: boolean = false;
  @State teaId: string = '';      // 这款茶的编号(不能叫 id:和组件自带的 id 属性重名,编译不过)
  @State gen: number = 0;
  @StorageLink('fitAreaW') areaW: number = 0;    // 页面可用宽度(vp):够宽时头卡里的图通栏(FitFrame 量到尺寸后写进来)

  aboutToAppear(): void {
    const raw: TeaParams | undefined = router.getParams() as TeaParams | undefined;
    if (raw !== null && raw !== undefined) {
      this.teaId = raw.id;
    }
    Store.init();
  }

  // 手机 / 平板竖屏:头卡里的图按宽屏的办法定高(见 heroCard)
  private wide(): boolean {
    return this.areaW >= Fit.BREAK_MD;
  }

  // 宽屏(平板横屏 / 电脑):左右分栏
  private lg(): boolean {
    return Fit.isLg(this.areaW);
  }

  private onDb(): void {
    this.gen = this.gen + 1;
  }

  private tea(): Tea | null {
    return CareDB.tea(this.teaId);
  }

  private medList(): MedKnown[] {
    return CareCheck.medsOf(this.meds);
  }

  private cautions(t: Tea): MedCaution[] {
    return CareCheck.cautions(t, this.medList());
  }

  // 这款茶用到的材料(按方子里的顺序,和 parts 一一对应)
  private herbs(t: Tea): Herb[] {
    const out: Herb[] = [];
    for (const p of t.parts) {
      const h: Herb | null = CareDB.herb(p.herb);
      if (h !== null) {
        out.push(h);
      }
    }
    return out;
  }

  // 一味材料的名字:"枸杞子(枸杞)"
  private herbName(h: Herb): string {
    return h.alias.split('、')[0] !== h.name ? `${h.name}(${h.alias.split('、')[0]})` : h.name;
  }

  // 这味材料在这个方子里的用量
  private amountOf(t: Tea, h: Herb): string {
    for (const p of t.parts) {
      if (p.herb === h.id) {
        return p.amount;
      }
    }
    return '';
  }

  // 这款茶的全部材料(算最后一个用)
  private herbCount(t: Tea): number {
    return this.herbs(t).length;
  }

  private tagNames(h: Herb): string {
    const out: string[] = [];
    for (const t of h.medTags) {
      out.push(CareDB.tagName(t));
    }
    return out.join('、');
  }

  // 小节标题(卡内)
  @Builder
  sec(text: string) {
    Text(text)
      .fontSize(fx(15))
      .fontWeight(FontWeight.Bold)
      .fontColor(C.MUTED)
      .width('100%')
      .padding({ top: fx(2), bottom: fx(6) })
  }

  // 图上那一行小标:茶类(这个茶类自己的颜色)+ 食养指南原方 + 偏温 / 平和 / 偏凉
  @Builder
  pills() {
    Row({ space: fx(6) }) {
      Text(CareDB.needName((this.tea() as Tea).need))
        .fontSize(fx(12))
        .fontWeight(FontWeight.Bold)
        .fontColor(CareDB.toneOf((this.tea() as Tea).need))
        .backgroundColor('rgba(255,255,255,0.94)')
        .borderRadius(999)
        .padding({ left: fx(10), right: fx(10), top: fx(3), bottom: fx(3) })
      if ((this.tea() as Tea).need2.length > 0) {
        Text(CareDB.needName((this.tea() as Tea).need2))
          .fontSize(fx(12))
          .fontWeight(FontWeight.Bold)
          .fontColor(CareDB.toneOf((this.tea() as Tea).need2))
          .backgroundColor('rgba(255,255,255,0.94)')
          .borderRadius(999)
          .padding({ left: fx(10), right: fx(10), top: fx(3), bottom: fx(3) })
      }
      Blank()
      // 国家卫健委食养指南里的原方给个白底小标;自己搭配的如实说不是官方配方
      if ((this.tea() as Tea).off) {
        Text('食养指南原方')
          .fontSize(fx(12))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.CARE_TX)
          .backgroundColor('rgba(255,255,255,0.94)')
          .borderRadius(999)
          .padding({ left: fx(8), right: fx(8), top: fx(2), bottom: fx(2) })
          .margin({ right: fx(6) })
      }
      Text(CareDB.warmText((this.tea() as Tea).warm))
        .fontSize(fx(12))
        .fontWeight(FontWeight.Bold)
        .fontColor(CareDB.warmTone((this.tea() as Tea).warm))
        .backgroundColor('rgba(255,255,255,0.94)')
        .borderRadius(999)
        .padding({ left: fx(8), right: fx(8), top: fx(2), bottom: fx(2) })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding(fx(14))
  }

  // 图下面的字:茶名、功效、材料(图是通栏铺到卡边的,所以内边距加在这一块上)
  @Builder
  heroText() {
    Column({ space: fx(4) }) {
      Text((this.tea() as Tea).name)
        .fontSize(fx(28))
        .fontWeight(FontWeight.Bold)
        .fontColor(C.TEXT)
        .width('100%')
      Text((this.tea() as Tea).effect)
        .fontSize(fx(16))
        .fontWeight(FontWeight.Bold)
        .fontColor(C.CARE_TX)
        .width('100%')
      Text(CareDB.partsText((this.tea() as Tea), true))
        .fontSize(fx(13))
        .fontColor(C.MUTED)
        .lineHeight(fx(19))
        .width('100%')
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding({ left: fx(20), right: fx(20), top: fx(16), bottom: fx(20) })
  }

  // 这款茶是什么来路:原方照抄指南;自己搭配的说清楚
  @Builder
  srcLine() {
    Row({ space: fx(8) }) {
      Ic({ name: 'info', sz: fx(16), color: C.MUTED, sw: 2.2 })
      Text((this.tea() as Tea).off
        ? `这款出自${(this.tea() as Tea).official},用量照抄原方。`
        : '这款是日常搭配,不是官方食养方:材料都在药食同源目录里,用量参考《中国药典》。')
        .fontSize(fx(13))
        .fontColor(C.MUTED)
        .lineHeight(fx(19))
        .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .padding({ left: fx(6), right: fx(6) })
  }

  // 一条"药 × 材料"的提醒
  @Builder
  cautionRow(c: MedCaution, last: boolean) {
    Row({ space: fx(10) }) {
      Text(c.level >= 2 ? '先问医生' : '留意')
        .fontSize(fx(11))
        .fontWeight(FontWeight.Bold)
        .fontColor(c.level >= 2 ? C.SOS_TX : C.ORANGE_TX)
        .backgroundColor(c.level >= 2 ? C.SOS_T : C.ORANGE_TINT)
        .borderRadius(6)
        .padding({ left: fx(6), right: fx(6), top: fx(2), bottom: fx(2) })
        .flexShrink(0)
        .margin({ top: fx(3) })
      Column({ space: fx(2) }) {
        Text(`${c.medName} × ${c.herbName}`)
          .fontSize(fx(15))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.TEXT)
        Text(c.note)
          .fontSize(fx(13))
          .fontColor(C.MUTED)
          .lineHeight(fx(19))
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .padding({ top: fx(8), bottom: fx(8) })
    .border({ width: { bottom: last ? 0 : 0.8 }, color: { bottom: C.LINE } })
  }

  // 材料(1–2 人份)
  @Builder
  partsCard() {
    WhiteCard() {
      this.sec(`材料(${(this.tea() as Tea).parts.length} 味,一人份)`)
      ForEach(this.herbs(this.tea() as Tea), (h: Herb, idx: number) => {
        Row({ space: fx(10) }) {
          Column({ space: fx(1) }) {
            Text(this.herbName(h))
              .fontSize(fx(16))
              .fontWeight(FontWeight.Bold)
              .fontColor(C.TEXT)
            Text(`${h.nature} · ${h.effect}`)
              .fontSize(fx(12))
              .fontColor(C.MUTED)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          Text(this.amountOf(this.tea() as Tea, h))
            .fontSize(fx(16))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.PRIMARY_DK)
            .flexShrink(0)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .padding({ top: fx(8), bottom: fx(8) })
        .border({ width: { bottom: idx === this.herbCount(this.tea() as Tea) - 1 ? 0 : 0.8 }, color: { bottom: C.LINE } })
      }, (h: Herb) => h.id)
      if ((this.tea() as Tea).extra.length > 0) {
        Text((this.tea() as Tea).extra)
          .fontSize(fx(14))
          .fontColor(C.TEXT)
          .width('100%')
          .padding({ top: fx(8) })
      }
    }
  }

  // 视频讲解:只放真人实操拍的视频(CareShow.videoOf 里填了才显示这一块);没有真视频就不显示,不再放动画式的做法讲解
  @Builder
  videoBlock() {
    if (CareShow.hasVideo(this.teaId)) {
      Column({ space: fx(8) }) {
        Row({ space: fx(6) }) {
          Ic({ name: 'play', sz: fx(16), color: C.MUTED, sw: 2.2 })
          Text('视频讲解')
            .fontSize(fx(15))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.MUTED)
        }
        .width('100%')
        .padding({ left: fx(6), right: fx(6) })
        TeaLesson({ teaId: this.teaId })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }

  // 做法 + 怎么喝
  @Builder
  methodCard() {
    WhiteCard() {
      this.sec('做法')
      ForEach((this.tea() as Tea).method, (step: string, idx: number) => {
        Row({ space: fx(10) }) {
          Text(`${idx + 1}`)
            .fontSize(fx(13))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.CARE_TX)
            .backgroundColor(C.CARE_T)
            .borderRadius(999)
            .width(fx(22))
            .height(fx(22))
            .textAlign(TextAlign.Center)
            .flexShrink(0)
          Text(step)
            .fontSize(fx(15))
            .fontColor(C.TEXT)
            .lineHeight(fx(22))
            .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
        .padding({ top: fx(5), bottom: fx(5) })
      }, (step: string) => step)
      Text('怎么喝')
        .fontSize(fx(15))
        .fontWeight(FontWeight.Bold)
        .fontColor(C.MUTED)
        .width('100%')
        .padding({ top: fx(10), bottom: fx(6) })
      Text((this.tea() as Tea).drink)
        .fontSize(fx(15))
        .fontColor(C.TEXT)
        .lineHeight(fx(22))
        .width('100%')
    }
  }

  // 适合 / 不适合
  @Builder
  fitCard() {
    WhiteCard() {
      Row({ space: fx(6) }) {
        Ic({ name: 'checkc', sz: fx(18), color: C.MED_TX, sw: 2.4 })
        Text('适合')
          .fontSize(fx(15))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.MED_TX)
      }
      .width('100%')
      Text((this.tea() as Tea).forText)
        .fontSize(fx(15))
        .fontColor(C.TEXT)
        .lineHeight(fx(22))
        .width('100%')
        .padding({ top: fx(4), bottom: fx(12) })
      Row({ space: fx(6) }) {
        Ic({ name: 'warn', sz: fx(18), color: C.ORANGE_TX, sw: 2.4 })
        Text('不适合')
          .fontSize(fx(15))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.ORANGE_TX)
      }
      .width('100%')
      .padding({ top: fx(8) })
      .border({ width: { top: 0.8 }, color: { top: C.LINE } })
      Text(CareDB.notForOf(this.tea() as Tea))
        .fontSize(fx(15))
        .fontColor(C.TEXT)
        .lineHeight(fx(22))
        .width('100%')
        .padding({ top: fx(4) })
    }
  }

  // 和药的关系
  @Builder
  medCard() {
    WhiteCard() {
      this.sec('和药的关系')
      if (this.role === 'elder') {
        if (this.medList().length === 0) {
          Text('你还没有添加药品。添加之后,这里会告诉你这款茶要不要留意')
            .fontSize(fx(14))
            .fontColor(C.MUTED)
            .lineHeight(fx(21))
            .width('100%')
        } else if (this.cautions(this.tea() as Tea).length === 0) {
          Row({ space: fx(6) }) {
            Ic({ name: 'checkc', sz: fx(18), color: C.MED_TX, sw: 2.4 })
            Text('和你在吃的药没有发现冲突(按药库目前的记录)')
              .fontSize(fx(14))
              .fontColor(C.MED_TX)
              .layoutWeight(1)
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)
        } else {
          ForEach(this.cautions(this.tea() as Tea), (c: MedCaution, idx: number) => {
            this.cautionRow(c, idx === this.cautions(this.tea() as Tea).length - 1)
          }, (c: MedCaution) => `${c.medName}-${c.herbName}-${this.gen}`)
        }
      }
      // 不管哪种身份,都把这味材料和哪些药有关系写出来
      ForEach(this.herbs(this.tea() as Tea), (h: Herb) => {
        if (h.medTags.length > 0) {
          Row({ space: fx(8) }) {
            Text(`${h.name}:`)
              .fontSize(fx(13))
              .fontWeight(FontWeight.Bold)
              .fontColor(C.TEXT)
              .flexShrink(0)
            Text(`正在吃${this.tagNames(h)}的人要留意`)
              .fontSize(fx(13))
              .fontColor(C.MUTED)
              .lineHeight(fx(19))
              .layoutWeight(1)
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)
          .padding({ top: fx(6), bottom: fx(6) })
        }
      }, (h: Herb) => `g-${h.id}`)
    }
  }

  // 资料依据:一个入口,点进去看每一条
  private openSources(): void {
    const p: SrcParams = { teaId: this.teaId };
    router.pushUrl({ url: 'pages/CareSources', params: p });
  }

  @Builder
  srcCard() {
    WhiteCard({ list: true }) {
      RowItem({
        icon: 'info', title: '资料依据',
        sub: `${CareDB.sourcesOf(this.tea() as Tea).length} 份:药食同源目录、《中国药典》${(this.tea() as Tea).off ? '、国家食养指南' : ''},点开看出处和网址`,
        onTap: () => {
          this.openSources();
        }
      })
    }
  }

  @Builder
  disclaimer() {
    Row({ space: fx(8) }) {
      Ic({ name: 'info', sz: fx(16), color: C.MUTED, sw: 2.2 })
      Text('茶饮是日常调理,不是药,不能代替治疗。有慢性病、正在吃药、怀孕或哺乳,喝之前先问医生;不舒服持续或加重,请及时就医。国家规定:食药物质不得声称保健功能、不得涉及疾病预防治疗。')
        .fontSize(fx(12))
        .fontColor(C.MUTED)
        .lineHeight(fx(18))
        .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .padding({ left: fx(6), right: fx(6) })
  }

  // ---------------- 手机 / 平板竖屏:单栏 ----------------
  // 头卡:上面是这款茶的图(茶类、来路、偏温偏凉的小标压在图上),下面是茶名、功效、材料
  @Builder
  heroCard() {
    Column() {
      Stack({ alignContent: Alignment.TopStart }) {
        // 宽屏(平板 / 电脑)上图通栏、高度写死;手机上按 1.3 的比例、最高 360。
        // (只在比例后面限最高的话,宽屏上会变成"宽度缩到 360×1.3、右边空一大块":2026-12-18 在模拟器上看到的)
        if (this.wide()) {
          Image(CarePics.tea(this.teaId))
            .width('100%')
            .height(fx(320))
            .objectFit(ImageFit.Cover)
            .draggable(false)
        } else {
          Image(CarePics.tea(this.teaId))
            .width('100%')
            .aspectRatio(1.3)
            .constraintSize({ maxHeight: fx(360) })
            .objectFit(ImageFit.Cover)
            .draggable(false)
        }
        this.pills()
      }
      .width('100%')

      this.heroText()
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .backgroundColor(C.CARD)
    .borderRadius(28)
    .shadow(shLg())
    .clip(true)
  }

  @Builder
  pageBody() {
    Stack({ alignContent: Alignment.Top }) {
      Glow()
      Column() {
        TeaNavBar({
          title: '茶饮', onTap: () => {
            router.back();
          }
        })
          .width('100%')
          .padding({ left: fx(16), right: fx(16), top: fx(10), bottom: fx(6) })

        if (this.tea() === null) {
          Text('没有找到这款茶饮')
            .fontSize(fx(16))
            .fontColor(C.MUTED)
            .width('100%')
            .textAlign(TextAlign.Center)
            .padding({ top: fx(60) })
        } else {
          Scroll() {
            Column({ space: fx(14) }) {
              this.heroCard()
              this.srcLine()
              this.partsCard()
              this.videoBlock()
              this.methodCard()
              this.fitCard()
              this.medCard()
              this.srcCard()
              this.disclaimer()
            }
            .width('100%')
            .padding({ left: fx(16), right: fx(16), top: fx(4), bottom: fx(24) })
          }
          .width('100%')
          .layoutWeight(1)
          .scrollBar(BarState.Off)
          .align(Alignment.Top)
        }
      }
      .width('100%')
      .height('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C.BG)
  }

  // ---------------- 宽屏(平板横屏 / 电脑):左右分栏 ----------------
  // 上面一行的左栏:这款茶的大图 + 茶名 / 功效 / 材料 + 来路一句
  @Builder
  wideHero() {
    Column() {
      Stack({ alignContent: Alignment.TopStart }) {
        Image(CarePics.tea(this.teaId))
          .width('100%')
          .height(fx(420))
          .objectFit(ImageFit.Cover)
          .draggable(false)
        this.pills()
      }
      .width('100%')

      this.heroText()
      // 来路那句收进头卡里(单栏版式里它是头卡下面单独的一行)
      Row() {
        this.srcLine()
      }
      .width('100%')
      .padding({ left: fx(14), right: fx(14), bottom: fx(18) })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .backgroundColor(C.CARD)
    .borderRadius(fx(22))
    .shadow(shLg())
    .clip(true)
  }

  // 给 DashCols 的槽要包一层箭头函数,里面只调 @Builder 方法(见 common/Dash 文件头)
  @Builder
  heroSlot() {
    this.wideHero()
  }

  // 右栏(上面一行):材料表 + 做法 + 适合 / 不适合(三张摞起来正好和左边的大图卡差不多高)
  @Builder
  rightSlot() {
    Column({ space: fx(14) }) {
      this.partsCard()
      this.methodCard()
      this.fitCard()
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  // 下面一行左栏:和药的关系(+ 视频讲解)
  @Builder
  medSlot() {
    Column({ space: fx(14) }) {
      this.medCard()
      this.videoBlock()
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  // 下面一行右栏:资料依据,一页宽的时候把每一条来源列出来(单位 + 年份 + 名字),点哪一行都进 pages/CareSources
  // (CareDB.sourcesOf 给的是编号,要用 CareDB.source 换成单位 / 名称 —— 第一版直接拿编号当对象用,卡片里只有标题、一行字都没有,
  //   2026-12-20 晚在模拟器上看出来的)
  @Builder
  srcRow(sid: string, last: boolean) {
    if (CareDB.source(sid) !== null) {
      Row({ space: fx(12) }) {
        Column({ space: fx(2) }) {
          Text((CareDB.source(sid) as CareSource).org)
            .fontSize(fx(13))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.TEXT)
            .maxLines(1)
          Text((CareDB.source(sid) as CareSource).date)
            .fontSize(fx(12))
            .fontColor(C.MUTED)
            .maxLines(1)
        }
        .alignItems(HorizontalAlign.Start)
        .constraintSize({ maxWidth: '34%' })
        .flexShrink(0)
        Text((CareDB.source(sid) as CareSource).title)
          .fontSize(fx(13))
          .fontColor(C.MUTED)
          .lineHeight(fx(19))
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
      .padding({ top: fx(9), bottom: fx(9) })
      .border({ width: { bottom: last ? 0 : 0.8 }, color: { bottom: C.LINE } })
    }
  }

  @Builder
  srcCardWide() {
    // 点整张卡进资料依据页:带尾随内容块的组件后面不能链属性,外面套一层 Column 来挂 onClick
    Column() {
    WhiteCard() {
      this.sec(`资料依据(${CareDB.sourcesOf(this.tea() as Tea).length} 份)`)
      ForEach(CareDB.sourcesOf(this.tea() as Tea), (sid: string, idx: number) => {
        this.srcRow(sid, idx === CareDB.sourcesOf(this.tea() as Tea).length - 1)
      }, (sid: string) => sid)
      // 右下角一句"点开看出处和网址 ›"
      Row() {
        Blank()
        Text('点开看出处和网址 ›')
          .fontSize(fx(13))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.PRIMARY_DK)
      }
      .width('100%')
      .padding({ top: fx(10) })
    }
    }
    .width('100%')
    .onClick(() => {
      this.openSources();
    })
  }

  @Builder
  srcSlot() {
    this.srcCardWide()
  }

  @Builder
  rowSlots() {
    DashCols({
      ratio: 1.3, equal: true,
      left: (): void => {
        this.heroSlot();
      },
      right: (): void => {
        this.rightSlot();
      }
    })
    DashCols({
      ratio: 1, equal: true,
      left: (): void => {
        this.medSlot();
      },
      right: (): void => {
        this.srcSlot();
      }
    })
  }

  @Builder
  wideBody() {
    Stack({ alignContent: Alignment.Top }) {
      Glow()
      Column() {
        TeaNavBar({
          title: '茶饮', onTap: () => {
            router.back();
          }
        })
          .width('100%')
          .padding({ left: fx(6), right: fx(6), top: fx(10), bottom: fx(10) })

        if (this.tea() === null) {
          Text('没有找到这款茶饮')
            .fontSize(fx(16))
            .fontColor(C.MUTED)
            .width('100%')
            .textAlign(TextAlign.Center)
            .padding({ top: fx(60) })
        } else {
          Scroll() {
            Column({ space: fx(14) }) {
              this.rowSlots()
              this.disclaimer()
            }
            .width('100%')
            .padding({ left: fx(6), right: fx(6), top: fx(4), bottom: fx(24) })
          }
          .width('100%')
          .layoutWeight(1)
          .scrollBar(BarState.Off)
          .align(Alignment.Top)
        }
      }
      .width('100%')
      .height('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C.BG)
  }

  @Builder
  body() {
    if (this.lg()) {
      this.wideBody()
    } else {
      this.pageBody()
    }
  }

  build() {
    Column() {
      // 宽屏(平板 / 电脑):左边是主界面那条侧边导航,这一页的内容在右边;手机上就是原来的整页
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
            this.body();
          }
        })
      }
    }
    .width('100%')
    .height('100%')
  }
}
