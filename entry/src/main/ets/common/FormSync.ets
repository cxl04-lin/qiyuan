// 桌面服务卡片数据桥接层:基于 @kit.ArkData preferences + @kit.FormKit formProvider
// App 内打卡/录入血压/传感器告警状态变化时,同步写盘并实时刷新所有已添加的桌面服务卡片。
// 一份快照喂给全部 5 张卡片(用药打卡 / 紧急呼救 / 亲情呼叫 / 健康速览 / 今日养生茶),各卡只取自己用得到的字段
import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { formBindingData, formProvider } from '@kit.FormKit';
import { Contact, HealthRecord, Medication, SensorState } from './Model';
import { Phone } from './Phone';

export interface CardSnapshot {
  elderName: string;
  dueMedName: string;
  dueMedTime: string;
  takenCount: number;
  totalCount: number;
  lastBp: string;
  bpAbnormal: boolean;
  envNormal: boolean;
  allTaken: boolean;
  dueNow: boolean;        // 现在这一顿到点了没有(false = 还没到点,卡片按钮写"提前吃药");旧版本存下的快照没有这个字段
  lastHr: number;         // 最近一次心率;0 = 还没有记录
  contactName: string;    // 紧急呼叫会打给的那位的称呼,如 "女儿 张林"(填了号码的联系人里排第一的);都没填号码时是当前登录的家人;都没有为空
  contactInitial: string; // 联系人姓氏(卡片头像)
  contactPhone: string;   // 联系人号码(打码显示);没有可拨打的号码时为空
  contactReady: boolean;  // 是否有可以拨打的号码
  updatedAt: string;      // 快照生成时间 "HH:mm"
  bpTrend: number[];      // 最近几次收缩压,由早到晚,最多 6 个(健康卡的趋势线);旧版本存下的快照没有这个字段
  teaAsk: string[];       // 「今日养生茶」卡:和"在吃的药"要"先问医生"的茶的编号(卡片按同一算法自己算今天喝哪款,避开这几款);
                          // 旧版本存下的快照没有这个字段
}

const PREF_NAME: string = 'yian_form_store';
const KEY_FORM_IDS: string = 'formIds';
const KEY_SNAPSHOT: string = 'snapshot';

// 号码打码显示:11 位手机号保留前 3 后 4(同 Store.maskNumber;卡片进程里不引 Store,避免循环引用)
function maskPhone(num: string): string {
  const p: string = num.startsWith('+') ? num.substring(1) : num;
  return p.length === 11 && p.startsWith('1') ? `${p.slice(0, 3)}****${p.slice(7)}` : num;
}

function pad2(n: number): string {
  return n < 10 ? `0${n}` : `${n}`;
}

// 今天的日期串(yyyyMMdd),同 Store.todayKey
function medToday(): string {
  const now: Date = new Date();
  const p = (n: number): string => n < 10 ? `0${n}` : `${n}`;
  return `${now.getFullYear()}${p(now.getMonth() + 1)}${p(now.getDate())}`;
}

// 同 Store.timeMinutes:服药时间换成"当天的第几分钟"(早 8:00 → 480);写得不认识的返回 -1
function timeMinutes(time: string): number {
  const at: RegExpMatchArray | null = time.match(/(\d{1,2}):(\d{2})/);
  if (at === null) { return -1; }
  return Number(at[1]) * 60 + Number(at[2]);
}

// 同 Store.pendingDoses:今天还没吃的"顿"(一顿 = 某种药的第几个时间点),按时间从早到晚,时间不认识的排在最后。
// 每一项是 [第几种药在 meds 里的位置, 第几个时间点, 当天的第几分钟];只有今天打的卡才算"吃过"
function pendingDoses(meds: Medication[], today: string): number[][] {
  const out: number[][] = [];
  for (let i: number = 0; i < meds.length; i++) {
    const m: Medication = meds[i];
    for (let k: number = 0; k < m.times.length; k++) {
      const eaten: boolean = m.takenDay === today && k < m.taken.length && m.taken[k];
      if (!eaten) {
        out.push([i, k, timeMinutes(m.times[k])]);
      }
    }
  }
  out.sort((a: number[], b: number[]): number => {
    if (a[2] < 0 && b[2] >= 0) { return 1; }
    if (b[2] < 0 && a[2] >= 0) { return -1; }
    return a[2] - b[2];
  });
  return out;
}

export class FormSync {
  private static ctx: common.Context | null = null;
  // 「今日养生茶」卡要避开的茶(和"在吃的药"要"先问医生"的):由 Store 在初始化时登记的函数给。
  // 这里不直接引 CareCheck / 药库:这个文件在电脑上的用例里是单独转成 JS 跑的(dose-logic-test.cjs),引了就跑不起来;
  // 没登记时(用例、还没初始化)按"没有要避开的"算
  private static teaAskOf: (() => string[]) | null = null;

  static setContext(context: common.Context): void {
    FormSync.ctx = context;
  }

  static setTeaAskProvider(fn: () => string[]): void {
    FormSync.teaAskOf = fn;
  }

  static buildSnapshotFromApp(): CardSnapshot {
    const elderName: string = (AppStorage.get('elderName') as string) ?? '张奶奶';
    const meds: Medication[] = (AppStorage.get('meds') as Medication[]) ?? [];
    const records: HealthRecord[] = (AppStorage.get('records') as HealthRecord[]) ?? [];
    const sensors: SensorState[] = (AppStorage.get('sensors') as SensorState[]) ?? [];
    const askOf = FormSync.teaAskOf;
    const teaAsk: string[] = askOf !== null ? askOf() : [];

    // 用药口径和 App 里一致(同 Store.takenCountOf / totalCountOf / pendingDoses):按"顿"数,只有今天打的卡才算;
    // 现在这一顿 = 今天还没吃、按时间排最先的那一顿(同一时间几种药时药名一起写)。卡片进程里不引 Store,这里自己按同样的规则算
    const today: string = medToday();
    const nowMin: number = new Date().getHours() * 60 + new Date().getMinutes();
    const pending: number[][] = pendingDoses(meds, today);
    let taken: number = 0;
    let total: number = 0;
    for (const m of meds) {
      total += m.times.length;
      if (m.takenDay === today) {
        for (let k: number = 0; k < m.taken.length && k < m.times.length; k++) {
          if (m.taken[k]) { taken++; }
        }
      }
    }
    const allDone: boolean = meds.length > 0 && pending.length === 0;
    let dueName: string = '今日药品已服完';
    let dueTime: string = '全部完成';
    let dueNow: boolean = false;
    if (meds.length === 0) {
      dueName = '暂未添加用药计划';
      dueTime = '点击进入添加';
    } else if (pending.length > 0) {
      // 卡片地方小,药名还是只写第一种 + 剂量(和以前一样);时间用这一顿自己的
      const first: number[] = pending[0];
      const one: Medication = meds[first[0]];
      dueName = `${one.name} ${one.dose}`;
      dueNow = first[2] < 0 || nowMin >= first[2];
      dueTime = `${dueNow ? '当前该吃' : '下一次'} · ${one.times[first[1]]}`;
    }
    const lastBp: string = records.length > 0 ? `${records[0].sys}/${records[0].dia}` : '--/--';
    const bpAbn: boolean = records.length > 0 ? records[0].abnormal : false;
    // 趋势线:记录是新的排在前面,这里倒着取,排成由早到晚
    const bpTrend: number[] = [];
    for (let i = Math.min(records.length, 6) - 1; i >= 0; i--) {
      bpTrend.push(records[i].sys);
    }
    const envNormal: boolean = sensors.length === 0 || sensors.every((s: SensorState): boolean => s.status === '正常');

    // 紧急呼叫会打给谁(亲情呼叫卡 / 呼救卡):填了号码的联系人里排第一的(同 Store.callContact 的选法;
    // 卡片进程里不引 Store,这里自己按同样的规则找)
    const contacts: Contact[] = (AppStorage.get('contacts') as Contact[]) ?? [];
    let picked: Contact | null = null;
    for (const c of contacts) {
      if (Phone.canDial(c.phone)) {
        picked = c;
        break;
      }
    }
    // 都没填号码:卡片上显示当前登录的家人(呼救告警会通知到家人端),而不是某位没号码的联系人
    const famRel: string = ((AppStorage.get('familyRelation') as string) ?? '').trim();
    const famName: string = ((AppStorage.get('familyName') as string) ?? '').trim();
    const famLabel: string = famName.length > 0 ? `${famRel} ${famName}`.trim() : '';
    const now: Date = new Date();

    return {
      elderName: elderName,
      dueMedName: dueName,
      dueMedTime: dueTime,
      takenCount: taken,
      totalCount: total,
      lastBp: lastBp,
      bpAbnormal: bpAbn,
      envNormal: envNormal,
      allTaken: allDone,
      dueNow: dueNow,
      lastHr: records.length > 0 ? records[0].hr : 0,
      contactName: picked !== null ? `${picked.relation} ${picked.name}`.trim() : famLabel,
      contactInitial: picked !== null ? picked.name.substring(0, 1)
        : (famName.length > 0 ? famName.substring(0, 1) : ''),
      contactPhone: picked === null ? '' : maskPhone(picked.phone),
      contactReady: picked !== null,
      updatedAt: `${pad2(now.getHours())}:${pad2(now.getMinutes())}`,
      bpTrend: bpTrend,
      teaAsk: teaAsk
    };
  }

  static defaultSnapshot(): CardSnapshot {
    return {
      elderName: '张奶奶',
      dueMedName: '缬沙坦 80mg',
      dueMedTime: '当前该吃 · 午 12:00',
      takenCount: 1,
      totalCount: 3,
      lastBp: '142/95',
      bpAbnormal: true,
      envNormal: true,
      allTaken: false,
      dueNow: true,
      lastHr: 76,
      contactName: '女儿 张小雅',
      contactInitial: '张',
      contactPhone: '138****5520',
      contactReady: true,
      updatedAt: '08:00',
      bpTrend: [128, 142, 136, 146, 139, 142],
      teaAsk: []
    };
  }

  static saveSnapshot(context: common.Context, snap: CardSnapshot): void {
    try {
      const pref: preferences.Preferences = preferences.getPreferencesSync(context, { name: PREF_NAME });
      pref.putSync(KEY_SNAPSHOT, JSON.stringify(snap));
      pref.flushSync();
    } catch (e) {
      // 静默兜底
    }
  }

  static loadSnapshot(context: common.Context): CardSnapshot {
    try {
      const pref: preferences.Preferences = preferences.getPreferencesSync(context, { name: PREF_NAME });
      const raw: string = pref.getSync(KEY_SNAPSHOT, '') as string;
      if (raw.length > 0) {
        return JSON.parse(raw) as CardSnapshot;
      }
    } catch (e) {
      // 降级默认快照
    }
    return FormSync.defaultSnapshot();
  }

  static addFormId(context: common.Context, formId: string): void {
    try {
      const pref: preferences.Preferences = preferences.getPreferencesSync(context, { name: PREF_NAME });
      const raw: string = pref.getSync(KEY_FORM_IDS, '[]') as string;
      const list: string[] = JSON.parse(raw) as string[];
      if (!list.includes(formId)) {
        list.push(formId);
        pref.putSync(KEY_FORM_IDS, JSON.stringify(list));
        pref.flushSync();
      }
    } catch (e) {
      // 忽略异常
    }
  }

  static removeFormId(context: common.Context, formId: string): void {
    try {
      const pref: preferences.Preferences = preferences.getPreferencesSync(context, { name: PREF_NAME });
      const raw: string = pref.getSync(KEY_FORM_IDS, '[]') as string;
      const list: string[] = (JSON.parse(raw) as string[]).filter((id: string): boolean => id !== formId);
      pref.putSync(KEY_FORM_IDS, JSON.stringify(list));
      pref.flushSync();
    } catch (e) {
      // 忽略异常
    }
  }

  // 主应用数据变化后调用:落盘最新快照并刷新桌面上全部颐养四季服务卡片
  static pushAll(): void {
    if (FormSync.ctx === null) {
      return;
    }
    const snap: CardSnapshot = FormSync.buildSnapshotFromApp();
    FormSync.saveSnapshot(FormSync.ctx, snap);
    try {
      const pref: preferences.Preferences = preferences.getPreferencesSync(FormSync.ctx, { name: PREF_NAME });
      const raw: string = pref.getSync(KEY_FORM_IDS, '[]') as string;
      const ids: string[] = JSON.parse(raw) as string[];
      const bindData = formBindingData.createFormBindingData(snap);
      for (const id of ids) {
        formProvider.updateForm(id, bindData).catch(() => {});
      }
    } catch (e) {
      // 无卡片或系统限制时静默
    }
  }
}
