// 忌口页"常见食物,谁要忌"的入口(纯数据和小算法,不碰界面,电脑上也能测):显示的名字 + 拿去数据库里查的几种叫法(任一命中即算)。
// 查库用的是 DrugRepo.drugsAvoiding:忌口对象(-food)里带任一叫法就算;只有"忌"的条目才再看原因里有没有带。
// 下半部分(DietAnswer)是问助手"这种药忌什么、能不能吃某样东西"时的规则回答。
import { DietRow, DrugDB, DrugInfo } from './DrugDB';

export class FoodKey {
  label: string = '';
  keys: string[] = [];

  constructor(label: string, keys: string[]) {
    this.label = label;
    this.keys = keys;
  }
}

const ALL: FoodKey[] = [
  new FoodKey('酒', ['酒']),
  new FoodKey('西柚、柚子', ['西柚', '柚子']),
  new FoodKey('浓茶、咖啡', ['咖啡', '浓茶']),
  new FoodKey('牛奶、钙片', ['牛奶', '奶制品', '钙片']),
  new FoodKey('甘草', ['甘草']),
  new FoodKey('绿叶菜', ['绿叶菜']),
  new FoodKey('高钾食物', ['高钾', '血钾', '补钾', '排钾']),
  new FoodKey('低钠盐', ['低钠盐', '钠盐']),
  new FoodKey('盐、咸食', ['咸食', '限盐', '钠盐', '吃盐']),
  new FoodKey('果汁', ['果汁'])
];

export class DietFoods {
  static all(): FoodKey[] {
    return ALL;
  }

  // 搜索框里输入的算哪一种常见食物。打"酒""盐""茶"这种一两个字的,药名里也可能带(酒石酸美托洛尔),
  // 所以忌口页先来这里对一下:对上了就按食物查,对不上再按药名找
  static find(s: string): FoodKey | null {
    const q: string = s.trim();
    if (q.length === 0) {
      return null;
    }
    for (const f of ALL) {
      if (f.label === q || f.keys.indexOf(q) >= 0 || f.label.indexOf(q) >= 0) {
        return f;
      }
    }
    return null;
  }
}

// 问助手时"这种药忌什么 / 能不能吃某样东西"的规则回答(纯文字,不碰界面,电脑上也能测)
export class DietAnswer {
  // 问题里出现这些词,说明问的是忌口而不是吃法("能吃两片吗"这种问剂量的不在里面)
  private static readonly ASK_WORDS: string[] = ['忌', '禁忌', '不能吃', '不能喝', '饮食', '酒', '茶', '牛奶', '柚', '咖啡', '浓茶', '菠菜',
    '绿叶菜', '蔬菜', '盐'];
  // 一个字也算一样东西的几个
  private static readonly SINGLE: string[] = ['酒', '盐', '茶', '糖', '奶', '烟', '醋'];

  static asks(q: string): boolean {
    for (const w of DietAnswer.ASK_WORDS) {
      if (q.indexOf(w) >= 0) {
        return true;
      }
    }
    return false;
  }

  // 把"忌的对象"拆成一个个词:"西柚(葡萄柚)汁、柚子" → 西柚 / 葡萄柚 / 汁 / 柚子
  static tokens(food: string): string[] {
    const out: string[] = [];
    const parts: string[] = food.replace(/[()（）,，、/""“”]/g, ' ').split(' ');
    for (const p of parts) {
      if (p.trim().length > 0 && !out.includes(p.trim())) {
        out.push(p.trim());
      }
    }
    return out;
  }

  private static usable(tok: string): boolean {
    return tok.length >= 2 || DietAnswer.SINGLE.indexOf(tok) >= 0;
  }

  // 问题里问的那样东西:拿这种药"忌的对象"里的每个词去问题里找,最长的那个算(问"能喝西柚汁吗"对上"西柚")
  static foodAsked(info: DrugInfo, q: string): string {
    let best: string = '';
    for (const r of info.diet) {
      if (r.kind !== 'avoid' && r.kind !== 'limit') {
        continue;
      }
      for (const tok of DietAnswer.tokens(r.food)) {
        if (DietAnswer.usable(tok) && q.indexOf(tok) >= 0 && tok.length > best.length) {
          best = tok;
        }
      }
      // 问题里只说了一个字的("要少盐吗"):这种药的忌口对象里也带这个字就算
      if (best.length < 2) {
        for (const s of DietAnswer.SINGLE) {
          if (q.indexOf(s) >= 0 && r.food.indexOf(s) >= 0) {
            best = s;
          }
        }
      }
    }
    return best;
  }

  // 提到这样东西的那一条忌口(最严重的优先)
  private static rowOf(info: DrugInfo, tok: string): DietRow | null {
    let best: DietRow | null = null;
    for (const r of info.diet) {
      if (r.kind !== 'avoid' && r.kind !== 'limit') {
        continue;
      }
      if (DietAnswer.tokens(r.food).indexOf(tok) >= 0 &&
        (best === null || (best.kind !== 'avoid' && r.kind === 'avoid') || (best.kind === r.kind && r.level > best.level))) {
        best = r;
      }
    }
    return best;
  }

  // 几条忌口的食物名拼一句(最多 max 样,多了加"等")。"活血的中药和保健品(丹参、当归…)"只取括号前面的"活血的中药和保健品"
  private static foods(rows: DietRow[], max: number): string {
    const out: string[] = [];
    for (const r of rows.slice(0, max)) {
      let one: string = r.food.split('、')[0];
      const open: number = one.indexOf('(') >= 0 && one.indexOf(')') < 0 ? one.indexOf('(')
        : (one.indexOf('（') >= 0 && one.indexOf('）') < 0 ? one.indexOf('（') : -1);
      if (open > 0) {
        one = one.substring(0, open);
      }
      if (one.length > 0 && !out.includes(one)) {
        out.push(one);
      }
    }
    return out.join('、') + (rows.length > max ? '等' : '');
  }

  // 问题里"能吃 / 能喝 / 能碰"后面的那样东西("华法林能吃西瓜吗" → 西瓜)。只在药库条目里对不上时用它来说明"没有记到"
  private static thingAsked(q: string): string {
    const m: RegExpMatchArray | null = q.match(/(?:能|可以)(?:吃|喝|碰|同|和)\s*([^吗么呢,，。?？、 ]{1,8})/);
    return m !== null ? m[1] : '';
  }

  // "忌什么"的总览:千万不要 → 要忌 → 少吃一点
  private static summary(info: DrugInfo): string {
    const ban: DietRow[] = DrugDB.avoidRows(info, 3);
    const must: DietRow[] = DrugDB.avoidRows(info, 2);
    const less: DietRow[] = DrugDB.avoidRows(info, 1).concat(DrugDB.rowsOfKind(info, 'limit'));
    if (ban.length + must.length + less.length === 0) {
      return `药库里没有收录「${info.name}」的忌口记录，请以药盒里的说明书和医生的嘱咐为准。`;
    }
    const parts: string[] = [];
    if (ban.length > 0) { parts.push(`千万不要碰${DietAnswer.foods(ban, 3)}`); }
    if (must.length > 0) { parts.push(`要忌${DietAnswer.foods(must, 3)}`); }
    if (less.length > 0) { parts.push(`少吃一点、保持稳定的有${DietAnswer.foods(less, 3)}`); }
    return `「${info.name}」的忌口：${parts.join('；')}。以药盒说明书和医嘱为准，完整的在“养生”页的“查忌口”里。`;
  }

  // name = 问题里写的药名(用药计划里的写法);info = 它在药库里的记录(没收录是 null)
  static answer(name: string, info: DrugInfo | null, q: string): string {
    if (info === null) {
      return `药库里没有收录「${name}」的忌口，请以药盒里的说明书和医生的嘱咐为准。`;
    }
    const asked: string = DietAnswer.foodAsked(info, q);
    if (asked.length === 0) {
      // 问了个具体的东西(西瓜),但药库这种药的条目里没有它:先说忌口总览,再如实说没记到
      const thing: string = DietAnswer.thingAsked(q);
      if (thing.length > 0) {
        return `${DietAnswer.summary(info)} 药库里没有记到它和「${thing}」有冲突，不代表可以随便吃。`;
      }
      return DietAnswer.summary(info);
    }
    const hit: DietRow | null = DietAnswer.rowOf(info, asked);
    if (hit === null) {
      return `${DietAnswer.summary(info)} 药库里没有记到它和「${asked}」有冲突，不代表可以随便吃。`;
    }
    if (hit.kind !== 'avoid') {
      return `「${info.name}」和${asked}：${hit.reason}（属于要少吃、保持稳定，不是一点都不能碰）。以药盒说明书和医嘱为准。`;
    }
    const others: string = DrugDB.avoidBrief(info, 3);
    return `「${info.name}」${hit.level >= 3 ? '千万不要' : '不要'}碰${asked}：${hit.reason}` +
      (others.length > 0 ? ` 其他要忌的：${others}。` : '') + '以药盒说明书和医嘱为准，完整的忌口在“养生”页的“查忌口”里。';
  }
}
