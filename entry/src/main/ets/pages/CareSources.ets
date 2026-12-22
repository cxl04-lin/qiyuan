// 资料依据页:养生页底部那一行、茶饮详情页里的"资料依据"点进来(2026-12-18 用户要求:依据不在页面上摊开,点进来才看)。
// 路由参数 SrcParams { teaId }:'' = 列全部;带了茶饮编号 = 只列这款茶用到的,并在最上面写出每味材料各出自哪份文件。
// 每条的网址那一行:点一下用系统浏览器打开官方页面;长按可以复制(打不开浏览器时也提示长按复制)。
import { router } from '@kit.ArkUI';
import { common, Want } from '@kit.AbilityKit';
import { C, fx } from '../common/Theme';
import { Store } from '../common/Store';
import { Notice } from '../common/Notice';
import { CareDB, CareSource, Herb, Tea } from '../common/CareDB';
import { Ic } from '../common/Ui';
import { CircleBtn, Glow, WhiteCard } from '../common/Kit';
import { FitFrame } from '../common/Fit';
import { goMainTab, SubPage } from '../common/Dash';
import { NAV_ITEMS as ELDER_NAV } from './ElderMain';
import { NAV_ITEMS as FAMILY_NAV } from './FamilyMain';

export interface SrcParams {
  teaId: string;      // '' = 全部资料;茶饮编号 = 只列这款茶用到的
}

// 顶部导航:左边白色圆钮(返回),标题居中(和茶饮详情页同一个样子)
@Component
struct SrcNavBar {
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
struct CareSources {
  @StorageLink('role') role: string = 'elder';
  @State teaId: string = '';

  aboutToAppear(): void {
    const raw: SrcParams | undefined = router.getParams() as SrcParams | undefined;
    if (raw !== null && raw !== undefined) {
      this.teaId = raw.teaId;
    }
    Store.init();
  }

  private tea(): Tea | null {
    return this.teaId.length > 0 ? CareDB.tea(this.teaId) : null;
  }

  // 这一页要列的资料:带了茶 = 这款茶用到的;没带 = 全部
  private list(): CareSource[] {
    const out: CareSource[] = [];
    const t: Tea | null = this.tea();
    if (t !== null) {
      for (const sid of CareDB.sourcesOf(t)) {
        const s: CareSource | null = CareDB.source(sid);
        if (s !== null) {
          out.push(s);
        }
      }
    } else {
      for (const s of CareDB.sources()) {
        out.push(s);
      }
    }
    return out;
  }

  // 这款茶的材料(按方子里的顺序)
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

  // 一份资料的简称:书名号里的那一段;没有书名号就用"发布单位 · 名称"的前 24 个字
  private brief(s: CareSource): string {
    const a: number = s.title.indexOf('《');
    const b: number = s.title.indexOf('》');
    if (a >= 0 && b > a) {
      return s.title.substring(a + 1, b);
    }
    const plain: string = `${s.org} ${s.title}`;
    return plain.length > 24 ? `${plain.substring(0, 24)}…` : plain;
  }

  // 用系统浏览器打开官方页面;这台设备上打不开就提示长按复制网址
  private openUrl(s: CareSource): void {
    if (s.url.length === 0) {
      return;
    }
    const ctx = this.getUIContext().getHostContext();
    if (ctx === undefined) {
      return;
    }
    try {
      const want: Want = { action: 'ohos.want.action.viewData', uri: s.url };
      (ctx as common.UIAbilityContext).startAbility(want).catch((): void => {
        Notice.toast(this.getUIContext(), '这台设备上打不开浏览器,长按网址可以复制');
      });
    } catch (e) {
      Notice.toast(this.getUIContext(), '这台设备上打不开浏览器,长按网址可以复制');
    }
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

  // 一味材料出自哪份文件
  @Builder
  herbRow(h: Herb, last: boolean) {
    Row({ space: fx(10) }) {
      Column({ space: fx(2) }) {
        Text(h.name)
          .fontSize(fx(16))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.TEXT)
        Text(`${h.amount} · ${h.effect}`)
          .fontSize(fx(12))
          .fontColor(C.MUTED)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Text(CareDB.source(h.catalog) !== null ? this.brief(CareDB.source(h.catalog) as CareSource) : '按普通食品')
        .fontSize(fx(12))
        .fontWeight(FontWeight.Medium)
        .fontColor(C.CARE_TX)
        .backgroundColor(C.CARE_T)
        .borderRadius(8)
        .padding({ left: fx(8), right: fx(8), top: fx(3), bottom: fx(3) })
        .maxLines(2)
        .flexShrink(0)
        .constraintSize({ maxWidth: '42%' })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding({ top: fx(8), bottom: fx(8) })
    .border({ width: { bottom: last ? 0 : 0.8 }, color: { bottom: C.LINE } })
    .onClick(() => {
      const s: CareSource | null = CareDB.source(h.catalog);
      if (s !== null) {
        this.openUrl(s);
      }
    })
  }

  // 一份资料:名称、发布单位 · 日期、网址(点一下打开,长按复制)
  @Builder
  sourceRow(s: CareSource, last: boolean) {
    Column({ space: fx(3) }) {
      Text(s.org)
        .fontSize(fx(12))
        .fontWeight(FontWeight.Bold)
        .fontColor(C.CARE_TX)
      Text(s.title)
        .fontSize(fx(14))
        .fontWeight(FontWeight.Medium)
        .fontColor(C.TEXT)
        .lineHeight(fx(20))
      if (s.date.length > 0) {
        Text(`发布 ${s.date}`)
          .fontSize(fx(12))
          .fontColor(C.MUTED)
      }
      if (s.url.length > 0) {
        Row({ space: fx(4) }) {
          Ic({ name: 'right', sz: fx(13), color: C.PRIMARY_DK, sw: 2.6 })
          Text('打开官方页面')
            .fontSize(fx(13))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.PRIMARY_DK)
        }
        .margin({ top: fx(2) })
        .onClick(() => {
          this.openUrl(s);
        })
        // 网址本身:长按复制(自己贴到浏览器里核对)
        Text(s.url)
          .fontSize(fx(11))
          .fontColor(C.MUTED)
          .lineHeight(fx(16))
          .copyOption(CopyOptions.LocalDevice)
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding({ top: fx(10), bottom: fx(10) })
    .border({ width: { bottom: last ? 0 : 0.8 }, color: { bottom: C.LINE } })
  }

  @Builder
  pageBody() {
    Stack({ alignContent: Alignment.Top }) {
      Glow()
      Column() {
        SrcNavBar({
          title: '资料依据', onTap: () => {
            router.back();
          }
        })
        .width('100%')
        .padding({ left: fx(16), right: fx(16), top: fx(10), bottom: fx(6) })

        Scroll() {
          Column({ space: fx(14) }) {
            // 带了茶:这款茶是什么来路 + 每味材料出自哪份文件
            if (this.tea() !== null) {
              WhiteCard() {
                this.sec(`「${(this.tea() as Tea).name}」的材料出自哪份文件`)
                ForEach(this.herbs(this.tea() as Tea), (h: Herb, idx: number) => {
                  this.herbRow(h, idx === this.herbs(this.tea() as Tea).length - 1)
                }, (h: Herb) => h.id)
                if ((this.tea() as Tea).extra.length > 0) {
                  Text(`${(this.tea() as Tea).extra}:普通食物,不需要目录依据`)
                    .fontSize(fx(13))
                    .fontColor(C.MUTED)
                    .width('100%')
                    .padding({ top: fx(8) })
                }
                Row({ space: fx(8) }) {
                  Ic({ name: 'info', sz: fx(16), color: C.MUTED, sw: 2.2 })
                  Text((this.tea() as Tea).off
                    ? `这款出自${(this.tea() as Tea).official},用量照抄原方。各味的性味、功效和用量上限参考《中国药典》。`
                    : '这款是日常搭配,不是官方食养方:材料都在药食同源目录里,用量参考《中国药典》。')
                    .fontSize(fx(13))
                    .fontColor(C.MUTED)
                    .lineHeight(fx(19))
                    .layoutWeight(1)
                }
                .width('100%')
                .alignItems(VerticalAlign.Top)
                .padding({ top: fx(10) })
              }
            }

            WhiteCard({ list: true }) {
              this.sec(`一共 ${this.list().length} 份`)
              ForEach(this.list(), (s: CareSource, idx: number) => {
                this.sourceRow(s, idx === this.list().length - 1)
              }, (s: CareSource) => s.id)
            }

            // 配图说明
            Row({ space: fx(8) }) {
              Ic({ name: 'info', sz: fx(16), color: C.MUTED, sw: 2.2 })
              Text('页面上的照片是实拍图,来自免费可商用的图库(Pexels),用来示意,不是每一款茶自己拍的成品照。')
                .fontSize(fx(12))
                .fontColor(C.MUTED)
                .lineHeight(fx(18))
                .layoutWeight(1)
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)
            .padding({ left: fx(6), right: fx(6) })

            Row({ space: fx(8) }) {
              Ic({ name: 'info', sz: fx(16), color: C.MUTED, sw: 2.2 })
              Text('茶饮是日常调理,不是药,不能代替治疗。有慢性病、正在吃药、怀孕或哺乳,喝之前先问医生;不舒服持续或加重,请及时就医。')
                .fontSize(fx(12))
                .fontColor(C.MUTED)
                .lineHeight(fx(18))
                .layoutWeight(1)
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)
            .padding({ left: fx(6), right: fx(6) })
          }
          .width('100%')
          .padding({ left: fx(16), right: fx(16), top: fx(4), bottom: fx(24) })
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
          maxW: 760,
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
