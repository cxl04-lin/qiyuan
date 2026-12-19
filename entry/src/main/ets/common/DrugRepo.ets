// 药品关系型数据库(鸿蒙 RDB,ArkData relationalStore)。
// 三张表:
//   meta       版本信息(表结构版本、数据版本、导入时间)
//   drug       药品:通用名、简称、其他叫法、英文关键字、类别、常见剂量、吃法、默认时间、注意事项、忌口等级、药理标签
//   drug_diet  忌口:每种药若干条(忌 / 少吃 / 宜 / 服法 / 提醒 + 为什么 + 严重程度 + 出处类别)
// 数据来源是包里的 rawfile/drug_db.json(371 种药、870 多条忌口)。第一次启动、或包里的数据版本比库里的新时,
// 在一个事务里整批导入;之后每次启动把 drug 表读出来交给 DrugDB 缓存(页面和规则问答用的是同步缓存)。
// 这里还留了几条真正的 SQL 查询(联表、分组),给"按食物找药""药库统计"用。
// 兜底:数据库打不开、导入失败(比如系统升级后库文件损坏)时,直接把包里的数据读进内存,功能照常,只是不走数据库。
// 进程:卡片进程、小艺智能体进程也可能会用到药库,它们不经手数据库(多进程同时写会出问题),只读内存(见 setContext)。
import { relationalStore } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { DietRow, DrugDB, DrugInfo } from './DrugDB';

const DOMAIN: number = 0x0000;
const TAG: string = 'YianDrugRepo';

// 包里 drug_db.json 的样子(字段名和表一一对应)
interface SeedDiet {
  kind: string;
  food: string;
  reason: string;
  level: number;
  src: string;
}

interface SeedDrug {
  name: string;
  alias: string;
  also: string;
  en: string;
  category: string;
  dose: string;
  usage: string;
  defaultTime: string;
  remark: string;
  avoidLevel: number;
  tags: string[];
  diet: SeedDiet[];
}

interface SeedFile {
  version: number;
  built: string;
  note: string;
  drugs: SeedDrug[];
}

// "哪些药要忌这样东西"的一条结果(一种药的一条忌口)。kind:avoid = 忌(level 3 严禁 / 2 重要 / 1 注意),limit = 少吃
export interface FoodConflict {
  name: string;
  category: string;
  kind: string;
  level: number;
  food: string;
  reason: string;
}

// 药库里每个类别有多少种药
export interface CategoryCount {
  category: string;
  count: number;
}

export class DrugRepo {
  private static readonly DB_NAME: string = 'yian_drug.db';
  private static readonly SEED_FILE: string = 'drug_db.json';
  private static readonly SCHEMA_VER: number = 1;
  private static readonly DDL: string[] = [
    'CREATE TABLE IF NOT EXISTS meta (k TEXT PRIMARY KEY, v TEXT NOT NULL)',
    'CREATE TABLE IF NOT EXISTS drug (' +
      'id INTEGER PRIMARY KEY AUTOINCREMENT, ' +
      'name TEXT NOT NULL UNIQUE, ' +
      'alias TEXT NOT NULL, ' +
      'also TEXT NOT NULL DEFAULT \'\', ' +
      'en TEXT NOT NULL DEFAULT \'\', ' +
      'category TEXT NOT NULL, ' +
      'dose TEXT NOT NULL DEFAULT \'\', ' +
      'usage TEXT NOT NULL DEFAULT \'\', ' +
      'default_time TEXT NOT NULL DEFAULT \'\', ' +
      'remark TEXT NOT NULL DEFAULT \'\', ' +
      'avoid_level INTEGER NOT NULL DEFAULT 0, ' +
      'tags TEXT NOT NULL DEFAULT \'\')',
    'CREATE TABLE IF NOT EXISTS drug_diet (' +
      'id INTEGER PRIMARY KEY AUTOINCREMENT, ' +
      'drug_id INTEGER NOT NULL, ' +
      'kind TEXT NOT NULL, ' +
      'food TEXT NOT NULL, ' +
      'reason TEXT NOT NULL DEFAULT \'\', ' +
      'level INTEGER NOT NULL DEFAULT 1, ' +
      'src TEXT NOT NULL DEFAULT \'\', ' +
      'FOREIGN KEY (drug_id) REFERENCES drug(id))',
    'CREATE INDEX IF NOT EXISTS idx_drug_diet_drug ON drug_diet(drug_id)',
    'CREATE INDEX IF NOT EXISTS idx_drug_diet_food ON drug_diet(food)',
    'CREATE INDEX IF NOT EXISTS idx_drug_category ON drug(category)'
  ];

  private static ctx: common.Context | null = null;
  private static useDb: boolean = false;      // 主进程才走数据库;卡片、智能体进程只读内存
  private static db: relationalStore.RdbStore | null = null;
  private static loading: Promise<boolean> | null = null;
  private static ready: boolean = false;
  private static fromDb: boolean = false;     // 数据是从数据库里读出来的(否则是直接读包里的数据)
  private static seedFile: SeedFile | null = null;
  private static dataVersion: number = 0;
  private static seededAt: string = '';
  private static lastError: string = '';

  // EntryAbility.onCreate 里登记主进程的上下文(useDb = true);扩展进程登记时传 false
  static setContext(ctx: common.Context, useDb: boolean): void {
    DrugRepo.ctx = ctx;
    DrugRepo.useDb = useDb;
  }

  // 把药库准备好(幂等,可以反复调;几个页面同时调也只加载一次)。准备好了返回 true
  static ensure(): Promise<boolean> {
    if (DrugRepo.ready) {
      return Promise.resolve(true);
    }
    if (DrugRepo.loading === null) {
      DrugRepo.loading = DrugRepo.load().then((ok: boolean): boolean => {
        DrugRepo.loading = null;
        return ok;
      });
    }
    return DrugRepo.loading;
  }

  static isReady(): boolean {
    return DrugRepo.ready;
  }

  static isFromDb(): boolean {
    return DrugRepo.fromDb;
  }

  static version(): number {
    return DrugRepo.dataVersion;
  }

  static seededTime(): string {
    return DrugRepo.seededAt;
  }

  // 最近一次数据库出错的原因('' = 没出过错),给"关于"页看
  static error(): string {
    return DrugRepo.lastError;
  }

  // "关于"页用的一行字:数据在哪、多少种、多少条
  static info(): string {
    const where: string = DrugRepo.fromDb ? '本机数据库 yian_drug.db' : '内存(数据库不可用时的兜底)';
    return `${where} · ${DrugDB.size()} 种药 · ${DrugDB.dietCount()} 条忌口 · 数据版本 ${DrugRepo.dataVersion}`;
  }

  // 设置页那一行用的一短句:"371 种药 · 874 条忌口 · 本机数据库"
  static infoShort(): string {
    const where: string = DrugRepo.fromDb ? '本机数据库' : '内存';
    return `${DrugDB.size()} 种药 · ${DrugDB.dietCount()} 条忌口 · ${where}`;
  }

  // ---------- 加载 ----------
  private static async load(): Promise<boolean> {
    if (DrugRepo.ctx === null) {
      return false;
    }
    if (DrugRepo.useDb) {
      try {
        await DrugRepo.openAndSeed();
        await DrugRepo.readIntoMemory();
        DrugRepo.fromDb = true;
        DrugRepo.ready = true;
        hilog.info(DOMAIN, TAG, 'drug db ready: %{public}d drugs from rdb', DrugDB.size());
        return true;
      } catch (e) {
        DrugRepo.lastError = `${e}`;
        hilog.warn(DOMAIN, TAG, 'rdb failed, fall back to memory: %{public}s', DrugRepo.lastError);
        DrugRepo.db = null;
      }
    }
    try {
      const file: SeedFile = await DrugRepo.readSeed();
      DrugDB.replace(DrugRepo.toInfo(file.drugs));
      DrugRepo.dataVersion = file.version;
      DrugRepo.fromDb = false;
      DrugRepo.ready = true;
      hilog.info(DOMAIN, TAG, 'drug db ready: %{public}d drugs in memory', DrugDB.size());
      return true;
    } catch (e) {
      DrugRepo.lastError = `${e}`;
      hilog.error(DOMAIN, TAG, 'seed file unreadable: %{public}s', DrugRepo.lastError);
      return false;
    }
  }

  private static async openAndSeed(): Promise<void> {
    const config: relationalStore.StoreConfig = {
      name: DrugRepo.DB_NAME,
      securityLevel: relationalStore.SecurityLevel.S1
    };
    const ctx: common.Context = DrugRepo.ctx as common.Context;
    DrugRepo.db = await relationalStore.getRdbStore(ctx, config);
    const db: relationalStore.RdbStore = DrugRepo.db;
    const schema: string = await DrugRepo.metaGet('schema_ver');
    if (schema.length > 0 && schema !== `${DrugRepo.SCHEMA_VER}`) {
      // 表结构变了:旧表整张重建(数据都在包里,重新导一遍就行)
      await db.executeSql('DROP TABLE IF EXISTS drug_diet');
      await db.executeSql('DROP TABLE IF EXISTS drug');
      await db.executeSql('DROP TABLE IF EXISTS meta');
    }
    for (const sql of DrugRepo.DDL) {
      await db.executeSql(sql);
    }
    await DrugRepo.metaSet('schema_ver', `${DrugRepo.SCHEMA_VER}`);
    const file: SeedFile = await DrugRepo.readSeed();
    DrugRepo.seedFile = file;
    const have: string = await DrugRepo.metaGet('data_ver');
    DrugRepo.seededAt = await DrugRepo.metaGet('seeded_at');
    if (have !== `${file.version}`) {
      await DrugRepo.seed(db, file);
      DrugRepo.seededAt = await DrugRepo.metaGet('seeded_at');
      hilog.info(DOMAIN, TAG, 'seeded %{public}d drugs / %{public}d diet rows (v%{public}d, had "%{public}s")',
        file.drugs.length, DrugRepo.countDiet(file), file.version, have);
    }
    DrugRepo.dataVersion = file.version;
  }

  private static countDiet(file: SeedFile): number {
    let n: number = 0;
    for (const d of file.drugs) {
      n = n + d.diet.length;
    }
    return n;
  }

  // 整批导入:先清空两张表,drug 表写完后查出每种药的编号,再写 drug_diet,最后记下数据版本
  private static async seed(db: relationalStore.RdbStore, file: SeedFile): Promise<void> {
    await db.executeSql('DELETE FROM drug_diet');
    await db.executeSql('DELETE FROM drug');
    const rows: relationalStore.ValuesBucket[] = [];
    for (const d of file.drugs) {
      const b: relationalStore.ValuesBucket = {
        'name': d.name,
        'alias': d.alias,
        'also': d.also,
        'en': d.en,
        'category': d.category,
        'dose': d.dose,
        'usage': d.usage,
        'default_time': d.defaultTime,
        'remark': d.remark,
        'avoid_level': d.avoidLevel,
        'tags': d.tags.join(',')
      };
      rows.push(b);
    }
    const n: number = await db.batchInsert('drug', rows);
    if (n !== rows.length) {
      throw new Error(`drug 表只写进去 ${n}/${rows.length} 行`);
    }
    const ids: Map<string, number> = new Map<string, number>();
    const rs = await db.querySql('SELECT id, name FROM drug');
    while (rs.goToNextRow()) {
      ids.set(rs.getString(1), rs.getLong(0));
    }
    rs.close();
    const diets: relationalStore.ValuesBucket[] = [];
    for (const d of file.drugs) {
      const id: number | undefined = ids.get(d.name);
      if (id === undefined) {
        continue;
      }
      for (const r of d.diet) {
        const b: relationalStore.ValuesBucket = {
          'drug_id': id,
          'kind': r.kind,
          'food': r.food,
          'reason': r.reason,
          'level': r.level,
          'src': r.src
        };
        diets.push(b);
      }
    }
    const m: number = await db.batchInsert('drug_diet', diets);
    if (m !== diets.length) {
      throw new Error(`drug_diet 表只写进去 ${m}/${diets.length} 行`);
    }
    await DrugRepo.metaSet('data_ver', `${file.version}`);
    await DrugRepo.metaSet('seeded_at', new Date().toISOString());
    await DrugRepo.metaSet('drug_count', `${n}`);
    await DrugRepo.metaSet('diet_count', `${m}`);
  }

  // 把 drug 表整张读出来交给 DrugDB 缓存(忌口按药品编号挂回去)
  private static async readIntoMemory(): Promise<void> {
    const db: relationalStore.RdbStore = DrugRepo.db as relationalStore.RdbStore;
    const diets: Map<number, DietRow[]> = new Map<number, DietRow[]>();
    const rd = await db.querySql('SELECT drug_id, kind, food, reason, level, src FROM drug_diet ORDER BY id');
    while (rd.goToNextRow()) {
      const gid: number = rd.getLong(0);
      const row: DietRow = {
        kind: rd.getString(1), food: rd.getString(2), reason: rd.getString(3), level: rd.getLong(4), src: rd.getString(5)
      };
      const list: DietRow[] | undefined = diets.get(gid);
      if (list === undefined) {
        const fresh: DietRow[] = [row];
        diets.set(gid, fresh);
      } else {
        list.push(row);
      }
    }
    rd.close();
    const list: DrugInfo[] = [];
    const rs = await db.querySql(
      'SELECT id, name, alias, also, en, category, dose, usage, default_time, remark, avoid_level, tags FROM drug ORDER BY id');
    while (rs.goToNextRow()) {
      const id: number = rs.getLong(0);
      const tags: string = rs.getString(11);
      const info: DrugInfo = {
        id: id,
        name: rs.getString(1),
        alias: rs.getString(2),
        also: rs.getString(3),
        en: rs.getString(4),
        category: rs.getString(5),
        dose: rs.getString(6),
        usage: rs.getString(7),
        defaultTime: rs.getString(8),
        remark: rs.getString(9),
        diet: diets.get(id) ?? [],
        avoidLevel: rs.getLong(10),
        tags: tags.length === 0 ? [] : tags.split(',')
      };
      list.push(info);
    }
    rs.close();
    DrugDB.replace(list);
  }

  private static async metaGet(key: string): Promise<string> {
    const db: relationalStore.RdbStore | null = DrugRepo.db;
    if (db === null) {
      return '';
    }
    const pred: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('meta');
    pred.equalTo('k', key);
    const rs = await db.query(pred, ['v']);
    let v: string = '';
    if (rs.rowCount > 0 && rs.goToFirstRow()) {
      v = rs.getString(0);
    }
    rs.close();
    return v;
  }

  private static async metaSet(key: string, value: string): Promise<void> {
    const db: relationalStore.RdbStore | null = DrugRepo.db;
    if (db === null) {
      return;
    }
    const b: relationalStore.ValuesBucket = { 'k': key, 'v': value };
    await db.insert('meta', b, relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
  }

  // 读包里的 drug_db.json(rawfile → 字节 → 文本 → JSON)
  private static async readSeed(): Promise<SeedFile> {
    if (DrugRepo.seedFile !== null) {
      return DrugRepo.seedFile;
    }
    const ctx: common.Context = DrugRepo.ctx as common.Context;
    const bytes: Uint8Array = await ctx.resourceManager.getRawFileContent(DrugRepo.SEED_FILE);
    const text: string = util.TextDecoder.create('utf-8', { ignoreBOM: true }).decodeToString(bytes);
    const file: SeedFile = JSON.parse(text) as SeedFile;
    if (!file.drugs || file.drugs.length === 0) {
      throw new Error('drug_db.json 里没有药品');
    }
    DrugRepo.seedFile = file;
    return file;
  }

  // 包里的数据 → DrugInfo(不经过数据库时的兜底)
  private static toInfo(drugs: SeedDrug[]): DrugInfo[] {
    const list: DrugInfo[] = [];
    for (const d of drugs) {
      const diet: DietRow[] = [];
      for (const r of d.diet) {
        const row: DietRow = { kind: r.kind, food: r.food, reason: r.reason, level: r.level, src: r.src };
        diet.push(row);
      }
      const info: DrugInfo = {
        name: d.name, alias: d.alias, also: d.also, en: d.en, category: d.category, dose: d.dose, usage: d.usage,
        defaultTime: d.defaultTime, remark: d.remark, diet: diet, avoidLevel: d.avoidLevel, tags: d.tags
      };
      list.push(info);
    }
    return list;
  }

  // ---------- 联表 / 分组查询(给"按食物找药"和"药库统计"用) ----------
  // 一条忌口算不算"提到了这样东西":忌的对象(-food)里带关键字就算("忌""少吃""服法"三类都看);
  // 只有"忌"的条目才再看原因里有没有带(不然"盐不超过 5 克,约一啤酒瓶盖"会被算成和酒有关)
  private static hits(r: DietRow, keys: string[]): boolean {
    if (r.kind !== 'avoid' && r.kind !== 'limit' && r.kind !== 'how') {
      return false;
    }
    for (const k of keys) {
      if (r.food.indexOf(k) >= 0 || (r.kind === 'avoid' && r.reason.indexOf(k) >= 0)) {
        return true;
      }
    }
    return false;
  }

  // 哪些药的忌口里提到了这样东西(酒、西柚、浓茶咖啡……)。keys 是它的几种叫法,任一命中即算。
  // 结果按"先'忌'、再'少吃'、最后'服法',严重的在前"排好;一种药一条。
  // 没有走数据库(扩展进程、或数据库兜底了)时,直接在内存里算,结果一样
  static async drugsAvoiding(keys: string[]): Promise<FoodConflict[]> {
    const ks: string[] = [];
    for (const k of keys) {
      if (k.trim().length > 0) {
        ks.push(k.trim());
      }
    }
    const out: FoodConflict[] = [];
    if (ks.length === 0) {
      return out;
    }
    const db: relationalStore.RdbStore | null = DrugRepo.db;
    if (db === null || !DrugRepo.fromDb) {
      for (const d of DrugDB.all()) {
        const rows: DietRow[] = [];
        for (const r of DrugDB.dietOf(d)) {
          if (DrugRepo.hits(r, ks)) {
            rows.push(r);
          }
        }
        rows.sort((a: DietRow, b: DietRow): number => DrugRepo.rank(a) - DrugRepo.rank(b));
        for (const r of rows) {
          out.push({ name: d.name, category: d.category, kind: r.kind, level: r.level, food: r.food, reason: r.reason });
        }
      }
      return out;
    }
    // food LIKE ? OR food LIKE ? …;reason 同理(只看"忌"的条目)。参数个数跟着关键字个数走,没有拼接用户输入
    const foodLikes: string = ks.map((): string => 't.food LIKE ?').join(' OR ');
    const reasonLikes: string = ks.map((): string => 't.reason LIKE ?').join(' OR ');
    const likes: string[] = ks.map((k: string): string => `%${k}%`);
    const rs = await db.querySql(
      'SELECT g.name, g.category, t.kind, t.level, t.food, t.reason FROM drug_diet t JOIN drug g ON g.id = t.drug_id ' +
      `WHERE t.kind IN ('avoid', 'limit', 'how') AND ((${foodLikes}) OR (t.kind = 'avoid' AND (${reasonLikes}))) ` +
      'ORDER BY CASE t.kind WHEN \'avoid\' THEN 0 WHEN \'limit\' THEN 1 ELSE 2 END, t.level DESC, g.id, t.id', likes.concat(likes));
    while (rs.goToNextRow()) {
      const one: FoodConflict = {
        name: rs.getString(0), category: rs.getString(1), kind: rs.getString(2), level: rs.getLong(3), food: rs.getString(4),
        reason: rs.getString(5)
      };
      out.push(one);
    }
    rs.close();
    return out;
  }

  // 内存里排序用的先后:忌 → 少吃 → 服法,同类的严重的在前
  private static rank(r: DietRow): number {
    const base: number = r.kind === 'avoid' ? 0 : (r.kind === 'limit' ? 100 : 200);
    return base + (3 - r.level);
  }

  static async categoryCounts(): Promise<CategoryCount[]> {
    const out: CategoryCount[] = [];
    const db: relationalStore.RdbStore | null = DrugRepo.db;
    if (db === null || !DrugRepo.fromDb) {
      const seen: Map<string, number> = new Map<string, number>();
      for (const d of DrugDB.all()) {
        seen.set(d.category, (seen.get(d.category) ?? 0) + 1);
      }
      seen.forEach((count: number, category: string): void => {
        out.push({ category: category, count: count });
      });
      return out;
    }
    const rs = await db.querySql('SELECT category, COUNT(*) AS n FROM drug GROUP BY category ORDER BY n DESC');
    while (rs.goToNextRow()) {
      const one: CategoryCount = { category: rs.getString(0), count: rs.getLong(1) };
      out.push(one);
    }
    rs.close();
    return out;
  }

  // 某种药在数据库里的忌口(按药名精确查;库从内存来时直接取缓存)
  static async dietOfDrug(name: string): Promise<DietRow[]> {
    const db: relationalStore.RdbStore | null = DrugRepo.db;
    if (db === null || !DrugRepo.fromDb) {
      return DrugDB.dietOf(DrugDB.find(name));
    }
    const out: DietRow[] = [];
    const rs = await db.querySql(
      'SELECT t.kind, t.food, t.reason, t.level, t.src FROM drug_diet t JOIN drug g ON g.id = t.drug_id ' +
      'WHERE g.name = ? ORDER BY t.id', [name]);
    while (rs.goToNextRow()) {
      const row: DietRow = {
        kind: rs.getString(0), food: rs.getString(1), reason: rs.getString(2), level: rs.getLong(3), src: rs.getString(4)
      };
      out.push(row);
    }
    rs.close();
    return out;
  }
}
