// 忌口的显示组件(忌口页、添加药品页、养生页共用):把药库里一种药的忌口条目(DrugInfo.diet)分组画出来。
// 分组的顺序是给老人看的顺序:千万不要 → 这些要忌 → 少吃一点 → 这样吃 → 可以多吃 → 另外提醒。
// 一行 = 一个类别小标签(忌 / 少吃 / 服法 / 宜 / 提醒)+ 是什么 + 为什么(整句,不截断)。
import { C, sr } from './Theme';
import { DietRow, DrugInfo } from './DrugDB';

interface GroupSpec {
  title: string;
  rows: DietRow[];
}

// 出处类别的大白话
export class DietSrc {
  // (不能叫 name:和函数自带的 Function.name 重名,编译不过)
  static srcName(src: string): string {
    if (src === 'label') { return '药品说明书'; }
    if (src === 'fda') { return 'FDA 药品标签'; }
    if (src === 'nhs') { return 'NHS / MedlinePlus 用药说明'; }
    if (src === 'guideline') { return '国内指南、专家共识、国家卫健委食养指南'; }
    if (src === 'pharm') { return '中国药典临床用药须知'; }
    return '药品说明书';
  }

  // 这种药的忌口都出自哪里(去重后拼成一句)
  static of(d: DrugInfo | null): string {
    if (d === null) {
      return '';
    }
    const out: string[] = [];
    for (const r of d.diet) {
      const n: string = DietSrc.srcName(r.src);
      if (!out.includes(n)) {
        out.push(n);
      }
    }
    return out.join('、');
  }
}

// 一行忌口
@Component
export struct DietLine {
  row: DietRow = { kind: 'note', food: '', reason: '', level: 0, src: '' };
  @Prop last: boolean = false;

  private kindText(): string {
    if (this.row.kind === 'avoid') { return '忌'; }
    if (this.row.kind === 'limit') { return '少吃'; }
    if (this.row.kind === 'take') { return '宜'; }
    if (this.row.kind === 'how') { return '服法'; }
    return '提醒';
  }

  private kindColor(): ResourceColor {
    if (this.row.kind === 'avoid') {
      return this.row.level >= 3 ? C.SOS : C.ORANGE_TX;
    }
    if (this.row.kind === 'limit') {
      return C.ORANGE_TX;
    }
    if (this.row.kind === 'take') {
      return C.MED_TX;
    }
    if (this.row.kind === 'how') {
      return C.PRIMARY_DK;
    }
    return C.MUTED;
  }

  private kindBg(): ResourceColor {
    if (this.row.kind === 'avoid') {
      return this.row.level >= 3 ? C.SOS_T : C.ORANGE_TINT;
    }
    if (this.row.kind === 'limit') {
      return C.ORANGE_TINT;
    }
    if (this.row.kind === 'take') {
      return C.MED_T;
    }
    if (this.row.kind === 'how') {
      return C.TINT;
    }
    return C.GRAY;
  }

  build() {
    Row({ space: sr(10, 8) }) {
      Text(this.kindText())
        .fontSize(sr(11, 10))
        .fontWeight(FontWeight.Bold)
        .fontColor(this.kindColor())
        .backgroundColor(this.kindBg())
        .borderRadius(6)
        .padding({ left: sr(6, 5), right: sr(6, 5), top: sr(2, 2), bottom: sr(2, 2) })
        .flexShrink(0)
        .margin({ top: sr(3, 2) })
      Column({ space: sr(2, 2) }) {
        Text(this.row.food)
          .fontSize(sr(16, 15))
          .fontWeight(FontWeight.Bold)
          .fontColor(this.row.kind === 'note' ? C.TEXT : (this.row.kind === 'avoid' && this.row.level >= 3 ? C.SOS_TX : C.TEXT))
          .lineHeight(sr(22, 20))
        Text(this.row.reason)
          .fontSize(sr(13, 12))
          .fontColor(C.MUTED)
          .lineHeight(sr(19, 18))
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .padding({ top: sr(10, 8), bottom: sr(10, 8) })
    .border({ width: { bottom: this.last ? 0 : 0.8 }, color: { bottom: C.LINE } })
  }
}

// 一种药的全部忌口(分组)。没有记录时如实说。avoidOnly = 只画"忌"和"少吃"这三组(添加药品页用:保存前先扫一眼,别太长)
@Component
export struct DietList {
  info: DrugInfo | null = null;
  @Prop padX: number = 0;      // 左右内边距(放进列表卡里时传 16)
  @Prop avoidOnly: boolean = false;

  private pick(kind: string, level: number): DietRow[] {
    const out: DietRow[] = [];
    if (this.info === null) {
      return out;
    }
    for (const r of this.info.diet) {
      if (r.kind === kind && (kind !== 'avoid' || r.level === level)) {
        out.push(r);
      }
    }
    return out;
  }

  private groups(): GroupSpec[] {
    const out: GroupSpec[] = [];
    const ban: DietRow[] = this.pick('avoid', 3);
    const must: DietRow[] = this.pick('avoid', 2);
    const less: DietRow[] = this.pick('avoid', 1).concat(this.pick('limit', 0));
    const how: DietRow[] = this.pick('how', 0);
    const take: DietRow[] = this.pick('take', 0);
    const note: DietRow[] = this.pick('note', 0);
    if (ban.length > 0) { out.push({ title: '千万不要', rows: ban }); }
    if (must.length > 0) { out.push({ title: '这些要忌', rows: must }); }
    if (less.length > 0) { out.push({ title: '少吃一点、保持稳定', rows: less }); }
    if (this.avoidOnly) {
      return out;
    }
    if (how.length > 0) { out.push({ title: '这样吃', rows: how }); }
    if (take.length > 0) { out.push({ title: '可以多吃', rows: take }); }
    if (note.length > 0) { out.push({ title: '另外提醒', rows: note }); }
    return out;
  }

  build() {
    Column({ space: sr(6, 4) }) {
      if (this.info === null || this.info.diet.length === 0) {
        Text('药库里没有这种药的忌口记录。请以药盒里的说明书和医生的嘱咐为准')
          .fontSize(sr(14, 13))
          .fontColor(C.MUTED)
          .lineHeight(sr(20, 18))
          .width('100%')
          .padding({ top: sr(6, 4), bottom: sr(6, 4) })
      } else {
        ForEach(this.groups(), (g: GroupSpec) => {
          Text(g.title)
            .fontSize(sr(14, 13))
            .fontWeight(FontWeight.Bold)
            .fontColor(g.title === '千万不要' ? C.SOS_TX : (g.title === '这些要忌' ? C.ORANGE_TX : C.MUTED))
            .width('100%')
            .padding({ left: this.padX > 0 ? this.padX : sr(6, 4), top: sr(6, 4) })
          Column() {
            ForEach(g.rows, (r: DietRow, idx: number) => {
              DietLine({ row: r, last: idx === g.rows.length - 1 })
            }, (r: DietRow) => `${g.title}-${r.food}`)
          }
          .width('100%')
          .padding({ left: this.padX, right: this.padX })
          .backgroundColor(C.CARD)
          .borderRadius(sr(18, 16))
        }, (g: GroupSpec) => g.title)
        Text(`整理自:${DietSrc.of(this.info)}。仅供参考,以药盒说明书和医嘱为准`)
          .fontSize(sr(11, 10))
          .fontColor(C.MUTED)
          .lineHeight(sr(16, 15))
          .width('100%')
          .padding({ left: sr(6, 4), right: sr(6, 4), top: sr(2, 2), bottom: sr(4, 3) })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
