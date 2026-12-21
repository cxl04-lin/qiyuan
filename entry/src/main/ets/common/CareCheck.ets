// 养生页的"算"的部分(不碰界面,PC 上也能测):
//   · 把用药计划里的药对到药库里的那种药
//   · 一款茶和"在吃的药"有没有要留意的地方
//   · 今天推荐哪一杯(当季、适合这个人群、和药没有大冲突,按日期轮换)
//   · 时令提示
import { CareDB, MedCaution, Tea } from './CareDB';
import { DrugDB, DrugInfo } from './DrugDB';
import { Medication } from './Model';

// 用药计划里的一种药 + 它在药库里的记录(药库没收录时 info 为 null)
export interface MedKnown {
  name: string;
  info: DrugInfo | null;
}

export class CareCheck {
  // 用药计划 → 去重后的药(同名算一种),每样带上药库里的记录
  static medsOf(meds: Medication[]): MedKnown[] {
    const out: MedKnown[] = [];
    for (const m of meds) {
      if (out.some((k: MedKnown): boolean => k.name === m.name)) {
        continue;
      }
      const one: MedKnown = { name: m.name, info: DrugDB.find(m.name) };
      out.push(one);
    }
    return out;
  }

  // 一款茶对上"在吃的药"的所有提醒(每种药、每味材料最多一条)
  static cautions(t: Tea, meds: MedKnown[]): MedCaution[] {
    const out: MedCaution[] = [];
    for (const k of meds) {
      if (k.info === null) {
        continue;
      }
      const list: MedCaution[] = CareDB.cautionsForTags(t, k.name, k.info.tags);
      for (const c of list) {
        out.push(c);
      }
    }
    return out;
  }

  static worst(c: MedCaution[]): number {
    let w: number = 0;
    for (const x of c) {
      if (x.level > w) {
        w = x.level;
      }
    }
    return w;
  }

  // 今天推荐哪一杯:当季、适合这个人群、和药没有"先问医生"级别冲突的茶里,按日期轮换;没有合适的返回 null。
  // 算法在 CareDB.pickToday(桌面卡片也用它);这里只负责算出"在吃的药"要避开哪几款
  static today(season: string, audience: string, dayIndex: number, meds: MedKnown[]): Tea | null {
    return CareDB.pickToday(season, audience, dayIndex, CareCheck.askTeas(meds));
  }

  // "在吃的药"里,哪些茶要先问医生(茶饮的编号)。桌面「今日养生茶」卡片的快照里带着这一串:
  // 卡片进程不知道用药计划,只要避开这几款,算出来的就和 App 里是同一杯
  static askTeas(meds: MedKnown[]): string[] {
    const out: string[] = [];
    for (const t of CareDB.teas()) {
      if (CareCheck.worst(CareCheck.cautions(t, meds)) >= 2) {
        out.push(t.id);
      }
    }
    return out;
  }

  // 距离 1970-1-1 有多少天(每天轮换一款用)
  static dayIndex(now: Date): number {
    return Math.floor(now.getTime() / 86400000);
  }

  // 时令提示(养生页顶部那句)。起居那半句出自《中国公民中医养生保健素养》第(十六)(二十五)条,喝茶那半句是按性味给的日常建议
  static seasonTip(season: string): string {
    if (season === '春') {
      return '春天忽冷忽热、容易犯困:喝温热的,偏凉的茶少一点;春天可以稍晚一点睡、早一点起。';
    }
    if (season === '夏') {
      return '天热出汗多,先把水补够;清热解暑的茶别冰着喝,一天一杯就好。';
    }
    if (season === '秋') {
      return '秋天干燥,嗓子、皮肤容易发干,适合温润一点的茶;秋天宜早睡早起。';
    }
    return '天冷了要喝温热的:偏凉的茶(金银花、决明子)少喝,桂圆、生姜这类温热的正合适;冬天宜早睡晚起,体质虚弱的可以适当进补。';
  }

  // "12月18日 · 冬"这种一句话(老黄历、节气先不做,不编)
  static dateLine(now: Date): string {
    return `${now.getMonth() + 1}月${now.getDate()}日 · ${CareDB.seasonNow(now.getMonth() + 1)}`;
  }

  // "在吃的药"里药库没收录的有几样(页面要说实话:这些药的忌口查不到)
  static unknownCount(meds: MedKnown[]): number {
    let n: number = 0;
    for (const k of meds) {
      if (k.info === null) {
        n = n + 1;
      }
    }
    return n;
  }

  // ---------- 问助手的规则回答(不碰界面) ----------
  private static readonly TEA_WORDS: string[] = ['茶', '泡水', '泡点', '煮点', '养生'];
  // 需求和它的几种说法
  private static readonly NEED_WORDS: string[][] = [
    ['qixue', '气血', '气色', '血虚', '补血', '贫血'],
    ['pilao', '累', '疲', '熬夜', '没精神', '乏力', '没劲'],
    ['shuimian', '睡', '失眠', '多梦'],
    ['wei', '胃', '脾', '消化', '胃口', '腹胀', '积食'],
    ['yanmu', '眼'],
    ['hou', '嗓子', '咽', '咳', '哑'],
    ['xinqing', '心情', '烦', '压力', '郁闷', '生气']
  ];

  // 问的是茶饮、养生(交给规则答,不让大模型自己编配方)
  static asksTea(q: string): boolean {
    for (const w of CareCheck.TEA_WORDS) {
      if (q.indexOf(w) >= 0) {
        return true;
      }
    }
    return false;
  }

  // 问题里说到哪类需求(养气血 / 解疲累 …);没说返回 ''
  static needAsked(q: string): string {
    for (const row of CareCheck.NEED_WORDS) {
      for (let i: number = 1; i < row.length; i++) {
        if (q.indexOf(row[i]) >= 0) {
          return row[0];
        }
      }
    }
    return '';
  }

  // 问题里提到的茶饮材料(枸杞、菊花、红枣……)和某种药有没有要留意的地方;有就返回一句提醒,没有返回 ''
  static herbNote(info: DrugInfo, q: string): string {
    for (const h of CareDB.herbs()) {
      let said: boolean = false;
      for (const n of [h.name].concat(h.alias.split('、'))) {
        if (n.length >= 2 && q.indexOf(n) >= 0) {
          said = true;
          break;
        }
      }
      if (!said || h.medTags.length === 0) {
        continue;
      }
      let lv: number = 0;
      for (let i: number = 0; i < h.medTags.length; i++) {
        if (info.tags.indexOf(h.medTags[i]) >= 0) {
          lv = Math.max(lv, i < h.medLv.length ? h.medLv[i] : 1);
        }
      }
      if (lv > 0) {
        return `另外，「${h.name}」和这种药有关系（${lv >= 2 ? '喝之前先问医生' : '留意'}）：${h.medNote}。`;
      }
    }
    return '';
  }

  // "喝什么茶""熬夜累了泡点什么":从养生页的茶饮里挑 3 款、和"在吃的药"没有"先问医生"级别冲突的;按日期换着推荐。
  // 没说需求时:今日一杯 + 再给两款不同需求的
  static answerTea(q: string, meds: MedKnown[]): string {
    const need: string = CareCheck.needAsked(q);
    const pool: Tea[] = [];
    for (const t of CareDB.teas()) {
      if (CareDB.forAudience(t, 'elder') && CareCheck.worst(CareCheck.cautions(t, meds)) < 2) {
        pool.push(t);
      }
    }
    if (pool.length === 0) {
      return '您在吃的药比较多，喝茶之前请先问一下医生；想喝的话，温开水最稳妥。';
    }
    const picks: Tea[] = [];
    if (need.length > 0) {
      const fit: Tea[] = pool.filter((t: Tea): boolean => CareDB.matchesNeed(t, need));
      const from: number = fit.length > 0 ? CareCheck.dayIndex(new Date()) % fit.length : 0;
      for (let i: number = 0; i < fit.length && picks.length < 3; i++) {
        picks.push(fit[(from + i) % fit.length]);
      }
    }
    if (picks.length === 0) {
      const today: Tea | null = CareCheck.today(CareDB.seasonNow(new Date().getMonth() + 1), 'elder', CareCheck.dayIndex(new Date()),
        meds);
      if (today !== null) {
        picks.push(today);
      }
      const seenNeeds: string[] = picks.length > 0 ? [picks[0].need] : [];
      for (const t of pool) {
        if (picks.length >= 3) {
          break;
        }
        if (picks.indexOf(t) < 0 && !seenNeeds.includes(t.need)) {
          picks.push(t);
          seenNeeds.push(t.need);
        }
      }
    }
    if (picks.length === 0) {
      return '今天可以喝一杯温开水;想喝茶的话,到“养生”页看看当季的茶饮。';
    }
    const names: string[] = [];
    for (const t of picks) {
      names.push(`${t.name}（${t.effect}）`);
    }
    let ans: string = need.length > 0
      ? `想${CareDB.needName(need)}，可以试试：${names.join('、')}。`
      : `今天可以喝一杯${names.join('、')}。`;
    let careful: boolean = false;
    for (const t of picks) {
      if (CareCheck.worst(CareCheck.cautions(t, meds)) === 1) {
        careful = true;
      }
    }
    if (careful) {
      ans += '其中有和您在吃的药要留意的成分，喝之前在“养生”页点进去看一眼“和药的关系”。';
    }
    return ans + '做法和用量在“养生”页点进去就能看;茶饮是日常调理，不能代替药。';
  }
}
