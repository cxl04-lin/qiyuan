// 从药盒照片上读出来的文字里找出药品名称(文字识别只负责读字,这里负责"认出哪个是药名")。
// 药盒上除了药名,还有批准文号、规格、厂家、"请仔细阅读说明书"这些,所以分三步认:
//   1) 药库里有的名字(规范全名 / 常用简称 / 商品名 / 英文名)直接出现在文字里 —— 最可信,剂量和时间可以一起带出来
//   2) 以"片 / 胶囊 / 颗粒 / 口服液……"结尾的词 —— 盒子上大字印的药名;药库里没有的药也能认出来,只是剂量和时间要自己确认
//   3) 药库里的名字和读出来的词很像(偶尔认错一两个字)—— 只当作"也可能是"的候选,不替使用者做决定
// 同时把盒子上印的规格(如 5mg)读出来:和药库的常见剂量不一样时,以盒子上的为准
import { DrugDB, DrugInfo } from './DrugDB';

export interface NameHit {
  name: string;            // 显示用:照片上读到的名字,或者药库里的规范名
  info: DrugInfo | null;   // 药库里对上的那种药;没对上是 null(剂量、时间要自己确认)
  score: number;           // 0~100,越大越可信
}

// 药库里的一种药在文字里对上了哪个写法
interface DbHit {
  name: string;         // 药库里的规范名
  info: DrugInfo;
  score: number;
  key: string;          // 在文字里对上的那个写法(全名 / 简称 / 商品名 / 英文名)
}

// 照片上一个像药名的词
interface FormCand {
  name: string;
}

export class DrugNameFinder {
  // 剂型结尾:长的在前(先试"缓释片"再试"片")
  private static readonly FORMS: string =
    '缓释胶囊|控释胶囊|肠溶胶囊|缓释片|控释片|肠溶片|分散片|泡腾片|咀嚼片|含片|滴丸|颗粒|胶囊|口服溶液|口服液|糖浆|混悬液|滴眼液|乳膏|软膏|凝胶|喷雾剂|气雾剂|贴片|栓|散剂|散|丸|片|液';
  // 带这些词的句子是说明文字,不是药名
  private static readonly STOP: string[] = ['说明书', '遵医嘱', '药师', '购买', '每次', '每日', '一日', '用法', '用量',
    '注意事项', '禁忌', '贮藏', '批准', '生产', '企业', '公司', '电话', '地址', '适应症', '适应证', '有效期', '请在'];
  // 药名前面的标签("通用名称:xxx片"):认之前去掉
  private static readonly LABELS: string[] = ['通用名称', '通用名', '药品名称', '商品名称', '商品名', '英文名称', '汉语拼音', '名称', '本品'];
  // 成盐的酸根:名字只差这一截(苯磺酸氨氯地平 / 甲磺酸氨氯地平)是两种不同的药,不能当成"认错字"
  private static readonly SALTS: string[] = ['对甲苯磺酸', '苯磺酸', '甲磺酸', '马来酸', '富马酸', '酒石酸', '琥珀酸', '氢溴酸',
    '硫酸氢', '盐酸', '磷酸', '枸橼酸', '门冬氨酸', '樟脑磺酸'];

  // 第 1 步:药库里的名字有没有直接出现在这一行里。分数:全名 > 长简称 > 短简称 / 商品名
  // line = 这一行去掉空格后的样子(对中文名);low = 保留单词间空格的小写(对英文名)
  private static matchDrug(d: DrugInfo, line: string, low: string): DbHit | null {
    const keys: string[] = DrugDB.keys(d);
    for (let i: number = 0; i < keys.length; i++) {
      const key: string = keys[i];
      const isEn: boolean = /[a-z]/i.test(key);
      const found: boolean = isEn ? low.includes(key.toLowerCase()) : line.includes(key);
      if (!found) {
        continue;
      }
      let score: number = 84;
      if (key === d.name) {
        score = 100;
      } else if (isEn) {
        score = key.length >= 6 ? 86 : 80;
      } else if (key.length >= 5) {
        score = 93;
      } else if (key.length === 4) {
        score = 90;
      } else if (key.length === 3) {
        score = 84;
      } else {
        score = 76;
      }
      return { name: d.name, info: d, score: score, key: key };
    }
    return null;
  }

  // 一行里的杂质换成空格(当分段用):批准文号、规格、标点
  private static clean(line: string): string {
    let s: string = line.trim().replace(/\s+/g, '');
    s = s.replace(/国药准字[A-Z]?\d{6,}/gi, ' ');
    s = s.replace(/\d+(?:\.\d+)?(?:-\d+)?(?:mg|g|μg|ug|ml|IU|万单位|万U)/gi, ' ');
    s = s.replace(/[()()[\]{}·:：;；,，。、《》"']/g, ' ');
    return s;
  }

  // 第 2 步:找出"整段就是一个以剂型结尾的词"的段(盒子上大字印的药名通常自己占一行)
  private static formNames(lines: string[]): FormCand[] {
    const out: FormCand[] = [];
    const re: RegExp = new RegExp(`^[\\u4e00-\\u9fa5A-Za-z0-9]{2,14}(?:${DrugNameFinder.FORMS})$`);
    for (const raw of lines) {
      if (DrugNameFinder.STOP.some((w: string): boolean => raw.includes(w))) {
        continue;
      }
      const segs: string[] = DrugNameFinder.clean(raw).split(' ').filter((s: string): boolean => s.length > 0);
      for (const seg of segs) {
        let name: string = seg;
        for (const label of DrugNameFinder.LABELS) {
          if (name.startsWith(label) && name.length - label.length >= 2) {
            name = name.substring(label.length);
          }
        }
        if (re.test(name) && !DrugNameFinder.STOP.some((w: string): boolean => name.includes(w)) &&
          !out.some((c: FormCand): boolean => c.name === name)) {
          const one: FormCand = { name: name };
          out.push(one);
        }
      }
    }
    return out;
  }

  // 去掉剂型结尾:缬沙坦片 / 缬沙坦胶囊 → 缬沙坦
  private static core(name: string): string {
    return name.replace(/(缓释|控释|肠溶)?(片|胶囊|颗粒|丸|散|口服溶液|口服液)$/, '');
  }

  private static saltOf(s: string): string {
    for (const p of DrugNameFinder.SALTS) {
      if (s.startsWith(p)) {
        return p;
      }
    }
    return '';
  }

  // 相似度 0~1:a 的每个字在 b 里顺着往下找,离得近就算对上
  static similarity(a: string, b: string): number {
    const n: number = Math.max(a.length, b.length);
    if (n === 0) {
      return 0;
    }
    let same: number = 0;
    let cursor: number = 0;
    for (let i: number = 0; i < a.length; i++) {
      const at: number = b.indexOf(a.charAt(i), cursor);
      if (at >= 0 && at - cursor <= 2) {
        same++;
        cursor = at + 1;
      }
    }
    return same / n;
  }

  // 两个药名的关系:
  //   3 = 去掉剂型后一样(缬沙坦片 / 缬沙坦胶囊)
  //   2 = 一个包含另一个(二甲双胍片 / 盐酸二甲双胍片)
  //   1 = 很像,可能只是认错了一两个字(笨磺酸… / 苯磺酸…);酸根不同的不算
  //   0 = 不是同一种药
  static relate(a: string, b: string): number {
    const coreA: string = DrugNameFinder.core(a);
    const coreB: string = DrugNameFinder.core(b);
    if (coreA === coreB) {
      return 3;
    }
    if ((coreA.length >= 3 && coreB.includes(coreA)) || (coreB.length >= 3 && coreA.includes(coreB))) {
      return 2;
    }
    const sim: number = Math.max(DrugNameFinder.similarity(a, b), DrugNameFinder.similarity(coreA, coreB));
    const sa: string = DrugNameFinder.saltOf(coreA);
    const sb: string = DrugNameFinder.saltOf(coreB);
    if (sim >= 0.85 && !(sa.length > 0 && sb.length > 0 && sa !== sb)) {
      return 1;
    }
    return 0;
  }

  // 主入口:文字识别读出来的每一行 → 可能的药名,最可信的排第一(可能一个都没有)
  static find(lines: string[]): NameHit[] {
    // 1) 药库里的名字
    const dbHits: DbHit[] = [];
    const seen: string[] = [];
    for (const raw of lines) {
      const flat: string = raw.trim().replace(/[\uFF01-\uFF5E]/g,
        (ch: string): string => String.fromCharCode(ch.charCodeAt(0) - 0xFEE0));
      const low: string = flat.replace(/\s+/g, ' ').toLowerCase();
      const line: string = flat.replace(/\s+/g, '');
      if (line.length === 0) {
        continue;
      }
      for (const d of DrugDB.all()) {
        if (seen.includes(d.name)) {
          continue;
        }
        const one: DbHit | null = DrugNameFinder.matchDrug(d, line, low);
        if (one !== null) {
          seen.push(d.name);
          dbHits.push(one);
        }
      }
    }
    // 分高的在前;分数一样时,对上的写法更长的在前(写法长的更具体)
    dbHits.sort((a: DbHit, b: DbHit): number => (b.score - a.score) || (b.key.length - a.key.length));
    // 去掉被"更具体的药名"包含的:盒子上写的是"苯磺酸左氨氯地平片",就只认左氨氯地平,不再把氨氯地平当成第二种药
    const kept: DbHit[] = [];
    for (const h of dbHits) {
      const dominated: boolean = kept.some((k: DbHit): boolean => k.key.includes(h.key));
      if (!dominated) {
        kept.push(h);
      }
    }

    // 2) 盒子上大字印的药名:以它为准;药库里有同一种药就把剂量、时间带上
    const forms: FormCand[] = DrugNameFinder.formNames(lines);
    const out: NameHit[] = [];
    const used: string[] = [];      // 已经和盒面上的药名对上的药库药名
    if (forms.length > 0) {
      for (let i: number = 0; i < forms.length && i < 3; i++) {
        const f: FormCand = forms[i];
        let best: DbHit | null = null;
        let bestRel: number = 0;
        for (const h of kept) {
          const rel: number = DrugNameFinder.relate(h.info.name, f.name);
          if (rel > bestRel) {
            bestRel = rel;
            best = h;
          }
        }
        let one: NameHit;
        if (best !== null && bestRel === 3) {
          used.push(best.info.name);
          one = { name: f.name, info: best.info, score: best.info.name === f.name ? 100 : 96 };
        } else if (best !== null && bestRel === 2) {
          used.push(best.info.name);
          one = { name: f.name, info: best.info, score: 92 };
        } else if (best !== null && bestRel === 1) {
          // 认错了一两个字:直接改成药库里的规范名
          used.push(best.info.name);
          one = { name: best.info.name, info: best.info, score: 95 };
        } else {
          // 药库里没有,或者名字确实不一样(比如酸根不同):按盒子上印的算,剂量和时间要自己确认
          one = { name: f.name, info: null, score: 68 };
        }
        out.push(one);
      }
      // 只读到了简称 / 商品名、没和盒面上的药名对上的:当候选
      for (const h of kept) {
        if (!used.includes(h.info.name)) {
          const one: NameHit = { name: h.info.name, info: h.info, score: 60 };
          out.push(one);
        }
      }
    } else if (kept.length > 0) {
      // 没读出完整药名,但读到了简称 / 商品名:直接用药库里的规范名
      for (let i: number = 0; i < kept.length; i++) {
        const one: NameHit = { name: kept[i].info.name, info: kept[i].info, score: i === 0 ? kept[i].score : 78 };
        out.push(one);
      }
    }

    // 3) 药库里有名字相近、但上面没能确定的:只当候选,排在后面
    let fuzzy: number = 0;
    for (const o of out) {
      if (o.info !== null || o.name.length < 4 || fuzzy >= 2) {
        continue;
      }
      let best: DrugInfo | null = null;
      let bestSim: number = 0.6;
      for (const d of DrugDB.all()) {
        const sim: number = Math.max(DrugNameFinder.similarity(o.name, d.name),
          DrugNameFinder.similarity(DrugNameFinder.core(o.name), DrugNameFinder.core(d.name)));
        if (sim > bestSim) {
          bestSim = sim;
          best = d;
        }
      }
      if (best !== null) {
        const sug: NameHit = { name: best.name, info: best, score: 55 };
        out.push(sug);
        fuzzy++;
      }
    }

    // 同一个药名只留一个(分高的那个)
    const uniq: NameHit[] = [];
    for (const o of out) {
      const dup: number = uniq.findIndex((u: NameHit): boolean => u.name === o.name);
      if (dup < 0) {
        uniq.push(o);
      } else if (o.score > uniq[dup].score) {
        uniq[dup] = o;
      }
    }
    uniq.sort((a: NameHit, b: NameHit): number => b.score - a.score);
    return uniq.slice(0, 5);
  }

  // 盒子上印的规格(如"5mg×7片""每片0.5g"):有就返回"5mg",没有返回 ''
  static doseOnBox(lines: string[]): string {
    const unit: string = '(mg|g|μg|ug|ml|IU|万单位)';
    const withCount: RegExp = new RegExp(`(\\d+(?:\\.\\d+)?${unit})[×xX*]\\d+`, 'i');
    const perUnit: RegExp = new RegExp(`每(?:片|粒|袋|支|丸|包)?(\\d+(?:\\.\\d+)?${unit})`, 'i');
    for (const raw of lines) {
      const line: string = raw.trim().replace(/\s+/g, '');
      let m: RegExpMatchArray | null = line.match(withCount);
      if (m === null) {
        m = line.match(perUnit);
      }
      if (m !== null) {
        const dose: string = m[1];
        // "100ml"这种整瓶的量不当作单次剂量
        if (!/^\d+(\.\d+)?ml$/i.test(dose)) {
          return dose;
        }
      }
    }
    return '';
  }
}
