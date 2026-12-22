// 常用药品数据库(本机):老人和上班族常用药,添加药品时用来"认药名",用药页和养生页用来查"忌口"。
// 数据不再写死在代码里:放在本机关系型数据库(RDB)里(见 common/DrugRepo:表 drug / drug_diet / meta),
// 数据来源是包里的 rawfile/drug_db.json(371 种药、870 多条忌口,由 yangsheng/gen-drug-db.cjs 生成),
// 第一次启动(或数据版本变新)时导入数据库。启动时 DrugRepo 把整张表读出来交给这里缓存,
// 这里的查询都是同步的,页面和规则问答不用等数据库。
// 认药名靠三样:name(规范全名)、alias / also(常用简称、商品名)、en(盒子上的英文名关键字)。
// 照片上读到的字和这里对上了,就把规范药名、常见剂量和服药时间一起带出来,再由使用者核对。
// 剂量是常见成人用量,具体以医生处方和药盒说明为准。
export interface DietRow {
  kind: string;      // avoid = 忌(不要吃) / limit = 少吃、保持稳定 / take = 宜 / how = 服法 / note = 提醒
  food: string;      // 食物(或"服用时间"这类事)
  reason: string;    // 为什么
  level: number;     // 3 = 严禁、会出事 / 2 = 重要 / 1 = 注意
  src: string;       // 出处类别:label 药品说明书 / fda / nhs / guideline 指南共识 / pharm 药典
}

export interface DrugInfo {
  name: string;        // 通用名(规范全名)
  alias: string;       // 常用简称(用于模糊匹配)
  also?: string;       // 其他叫法:商品名、另一种盐型/剂型的叫法,用顿号分隔
  en?: string;         // 盒子上的英文名关键字,逗号分隔
  category: string;    // 类别
  dose: string;        // 常见剂量
  usage: string;       // 服用方式(饭前/饭后/随餐等)
  defaultTime: string; // 默认服药时间点
  remark: string;      // 注意事项
  id?: number;         // 数据库里的编号(后台药库查来的没有)
  diet: DietRow[];     // 忌口和服法
  avoidLevel: number;  // 最严重的一条"忌"是几级(0 = 没有忌口记录)
  tags: string[];      // 药理类别标签(降压 / 抗凝 / 降糖……),养生页用它做"茶饮 × 在吃的药"检查
}

export class DrugDB {
  private static cache: DrugInfo[] = [];
  private static loaded: boolean = false;

  // DrugRepo 读出整张表后交给这里;也可以直接把包里的数据装进来(数据库打不开时的兜底)
  static replace(list: DrugInfo[]): void {
    DrugDB.cache = list;
    DrugDB.loaded = true;
  }

  static ready(): boolean {
    return DrugDB.loaded;
  }

  // 模糊匹配:输入包含药名/简称/其他叫法,或者药名、简称包含输入(如输入"缬"匹配缬沙坦),也可以按类别找(输入"降压")
  static match(query: string): DrugInfo[] {
    const q: string = query.trim();
    if (q.length === 0) {
      return DrugDB.cache;
    }
    const out: DrugInfo[] = [];
    for (const d of DrugDB.cache) {
      if (DrugDB.keys(d).some((k: string): boolean => k.indexOf(q) >= 0 || q.indexOf(k) >= 0) ||
        d.category.indexOf(q) >= 0) {
        out.push(d);
      }
    }
    return out;
  }

  // 手动输入时的联想("打一两个字就弹出完整药名"):名字开头的排最前,其次是名字里包含的,最后是简称 / 商品名对上的
  static suggest(prefix: string): DrugInfo[] {
    const q: string = prefix.trim();
    if (q.length === 0) {
      return [];
    }
    const head: DrugInfo[] = [];
    const body: DrugInfo[] = [];
    const other: DrugInfo[] = [];
    for (const d of DrugDB.cache) {
      if (d.name.startsWith(q)) {
        head.push(d);
      } else if (d.name.indexOf(q) >= 0) {
        body.push(d);
      } else if (d.alias.indexOf(q) >= 0 || d.also !== undefined && d.also.indexOf(q) >= 0 ||
        d.en !== undefined && d.en.toLowerCase().indexOf(q.toLowerCase()) >= 0) {
        other.push(d);
      }
    }
    return head.concat(body).concat(other).slice(0, 6);
  }

  static size(): number {
    return DrugDB.cache.length;
  }

  // 空白的一种药(组件默认值用)
  static blank(): DrugInfo {
    const d: DrugInfo = {
      name: '', alias: '', category: '', dose: '', usage: '', defaultTime: '', remark: '', diet: [], avoidLevel: 0, tags: []
    };
    return d;
  }

  // 返回全部常用药(认药名、规则问答、联想都用它)
  static all(): DrugInfo[] {
    return DrugDB.cache;
  }

  // 一种药在盒子上可能出现的所有写法:全名、简称、其他叫法(顿号分隔)、英文名关键字(逗号分隔)
  static keys(d: DrugInfo): string[] {
    const out: string[] = [d.name, d.alias];
    if (d.also !== undefined && d.also.length > 0) {
      for (const k of d.also.split('、')) {
        out.push(k.trim());
      }
    }
    if (d.en !== undefined && d.en.length > 0) {
      for (const k of d.en.split(',')) {
        out.push(k.trim());
      }
    }
    return out.filter((k: string): boolean => k.length > 0);
  }

  // ---------- 忌口 ----------

  // 去掉药名里的剂型("缬沙坦胶囊 / 二甲双胍缓释片" → 缬沙坦 / 二甲双胍)
  static core(name: string): string {
    return name.replace(/(缓释|控释|肠溶|分散|咀嚼|泡腾|口崩)?(片|胶囊|颗粒|丸|散|口服溶液|口服液|软胶囊|胶丸|滴丸|气雾剂|喷雾剂|吸入剂|泵吸入剂|胶浆|混悬液|栓|贴|乳膏|软膏|凝胶|滴眼液|含片)$/, '');
  }

  // 用药计划里的一个药名 → 药库里的那种药。先按全名 / 简称 / 商品名 / 英文找,找不到再比"去掉剂型、去掉酸根"以后的名字;
  // 药库里没有这种药返回 null(页面写"药库里没有收录")
  static find(name: string): DrugInfo | null {
    // 先去掉结尾的剂量("缬沙坦胶囊 80mg" → 缬沙坦胶囊):用药计划里的药名后面有时带着剂量
    const raw: string = name.replace(/[0-9.,]+\s*(mg|g|ml|μg|ug|iu|%)/gi, '').trim();
    if (raw.length === 0) {
      return null;
    }
    for (const d of DrugDB.cache) {
      if (d.name === raw || d.alias === raw) {
        return d;
      }
    }
    for (const d of DrugDB.cache) {
      for (const k of DrugDB.keys(d)) {
        if (k.length >= 2 && k === raw) {
          return d;
        }
      }
    }
    const c: string = DrugDB.core(raw);
    if (c.length >= 2) {
      for (const d of DrugDB.cache) {
        if (DrugDB.core(d.name) === c) {
          return d;
        }
      }
      // 去掉酸根再比("盐酸二甲双胍" ↔ "二甲双胍片"):酸根不同的算不同的药,所以只认"一个是另一个的结尾"。
      // indexOf 找不到时返回 -1 —— 2026-12-18 以前没判 >= 0,两个名字的长度正好差 1 时 -1 == 长度差,不相干的药也会配上
      // ("布地奈德鼻喷雾剂" 被配成硝苯地平控释片),用药页就显示出别的药的忌口
      for (const d of DrugDB.cache) {
        const dc: string = DrugDB.core(d.name);
        const tail: number = dc.indexOf(c);
        const head: number = c.indexOf(dc);
        if (dc.length >= 3 && ((tail >= 0 && tail === dc.length - c.length) || (head >= 0 && head === c.length - dc.length))) {
          return d;
        }
      }
    }
    return null;
  }

  static dietOf(d: DrugInfo | null): DietRow[] {
    return d !== null && d.diet !== undefined && d.diet !== null ? d.diet : [];
  }

  // 几条"忌"按严重程度分成三组(3 / 2 / 1),页面按组显示
  static avoidRows(d: DrugInfo | null, level: number): DietRow[] {
    return DrugDB.dietOf(d).filter((r: DietRow): boolean => r.kind === 'avoid' && r.level === level);
  }

  static rowsOfKind(d: DrugInfo | null, kind: string): DietRow[] {
    return DrugDB.dietOf(d).filter((r: DietRow): boolean => r.kind === kind);
  }

  // 一句话的忌口摘要("酒、西柚汁"),用在卡片上的一行小字;没有忌口返回 ''
  static avoidBrief(d: DrugInfo | null, max: number = 3): string {
    const out: string[] = [];
    for (const r of DrugDB.dietOf(d)) {
      if (r.kind !== 'avoid') {
        continue;
      }
      // 食物一栏太长时只取第一样("酒、含酒精的食物和药物" → 酒;"西柚(葡萄柚)及果汁、柚子" → 西柚)
      let one: string = r.food.split('、')[0].split('(')[0].trim();
      if (one.length > 8) {
        one = one.substring(0, 8) + '…';
      }
      if (one.length > 0 && !out.includes(one)) {
        out.push(one);
      }
      if (out.length >= max) {
        break;
      }
    }
    return out.join('、');
  }

  // 最严重的那条"忌"的全句(卡片上点开之前先给人看的一句)
  static worstAvoid(d: DrugInfo | null): DietRow | null {
    let best: DietRow | null = null;
    for (const r of DrugDB.dietOf(d)) {
      if (r.kind === 'avoid' && (best === null || r.level > best.level)) {
        best = r;
      }
    }
    return best;
  }

  // 按食物找药:哪些药的忌口里提到了这样东西("酒" / "西柚" / "牛奶" / "茶")
  static searchDiet(q: string): DrugInfo[] {
    const s: string = q.trim();
    if (s.length === 0) {
      return [];
    }
    const out: DrugInfo[] = [];
    for (const d of DrugDB.cache) {
      let hit: boolean = false;
      for (const r of DrugDB.dietOf(d)) {
        if (r.kind === 'avoid' || r.kind === 'limit' || r.kind === 'how') {
          if (r.food.indexOf(s) >= 0 || r.reason.indexOf(s) >= 0) {
            hit = true;
            break;
          }
        }
      }
      if (hit) {
        out.push(d);
      }
    }
    return out;
  }

  // 药库统计:多少种药、多少条忌口
  static dietCount(): number {
    let n: number = 0;
    for (const d of DrugDB.cache) {
      n = n + DrugDB.dietOf(d).length;
    }
    return n;
  }
}
