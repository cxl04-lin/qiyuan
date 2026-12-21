// 自建后台服务器客户端:
//   - 药品库模糊匹配 (/api/drugs)
//   - 照片留档上传 (/api/photo)
//   - 药盒 / 体检报告离线 OCR 自动识别 (/api/ocr/drug, /api/ocr/report)
//   - 鉴权登录、角色上报与后台数据同步 (/api/auth/*, /api/sync/state)
//   - 家人周报跨账号分享与拉取 (/api/reports)
import { http } from '@kit.NetworkKit';
import { fileIo } from '@kit.CoreFileKit';
import { ServerConfig } from './ServerConfig';
import { DrugInfo } from './DrugDB';
import { Vitals } from './Vitals';
import { ActivityEvent, Alert, Contact, DayLog, GuardSettings, HealthRecord, Medication, SensorState } from './Model';

interface DrugItem {
  name?: string;
  alias?: string;
  category?: string;
  dose?: string;
  usage?: string;
  defaultTime?: string;
  remark?: string;
}

interface DrugResp {
  ok?: boolean;
  count?: number;
  drugs?: DrugItem[];
  error?: string;
}

export interface AsrResult {
  ok: boolean;
  text: string;
  error: string;
}

interface AsrResp {
  ok?: boolean;
  text?: string;
  error?: string;
}

interface PhotoResp {
  ok?: boolean;
  saved?: string;
  error?: string;
}

interface OcrDrugResp {
  ok?: boolean;
  saved?: string;
  text?: string;
  drug?: DrugItem;
  candidates?: DrugItem[];
  error?: string;
}

interface VitalsItem {
  sys?: number;
  dia?: number;
  hr?: number;
  temp?: number;
}

interface OcrReportResp {
  ok?: boolean;
  saved?: string;
  text?: string;
  vitals?: VitalsItem;
  error?: string;
}

interface AuthCodeResp {
  ok?: boolean;
  code?: string;
  error?: string;
}

interface AuthLoginResp {
  ok?: boolean;
  token?: string;
  familyRelation?: string;
  familyName?: string;
  error?: string;
}

// 后台已登记的家人账号(手机号 + 身份)
export interface FamilyAccount {
  phone: string;
  name: string;
  relation: string;
}

interface FamilyListResp {
  ok?: boolean;
  family?: FamilyAccount[];
}

export interface SharedReport {
  id: string;
  fromPhone: string;
  fromName: string;
  toFamily: string;
  elderName: string;
  summary: string;
  detail: string;
  time: string;
}

export interface ServerElderItem {
  id: string;
  name: string;
  age: number;
  phone: string;
  liveAlone: boolean;
  lastBp: string;
  takenCount: number;
  totalCount: number;
  pendingAlerts: number;
  updatedAt: string;
}

interface ServerElderListResp {
  ok?: boolean;
  elders?: ServerElderItem[];
}

export interface RemoteElderState {
  elderId?: string;
  elderPhone?: string;
  elderName?: string;
  elderAge?: number;
  liveAlone?: boolean;
  lastBp?: string;
  takenCount?: number;
  totalCount?: number;
  pendingAlerts?: number;
  meds?: Medication[];
  records?: HealthRecord[];
  logs?: DayLog[];
  alerts?: Alert[];
  sensors?: SensorState[];
  activities?: ActivityEvent[];
  contacts?: Contact[];
  updatedAt?: string;
  updatedTs?: number;
  deviceId?: string;
  role?: string;       // 上传这份快照时本机的角色 elder/family(两台真机时用来判断通讯录该跟谁走)
  settings?: GuardSettings;   // 守护设置(血压判定标准),两台手机之间同步
}

interface RemoteElderStateResp {
  ok?: boolean;
  found?: boolean;
  state?: RemoteElderState | null;
}

interface ReportListResp {
  ok?: boolean;
  reports?: SharedReport[];
}

export interface ServerSearchResult {
  ok: boolean;
  drugs: DrugInfo[];
  error: string;
}

export interface DrugOcrResult {
  ok: boolean;
  text: string;
  drug: DrugInfo | null;
  candidates: DrugInfo[];
  error: string;
}

export interface ReportOcrResult {
  ok: boolean;
  text: string;
  vitals: Vitals;
  error: string;
}

export interface AuthCodeResult {
  ok: boolean;
  code: string;
  error: string;
}

export interface AuthLoginResult {
  ok: boolean;
  token: string;
  familyRelation: string;
  familyName: string;
  error: string;
}

export class DrugServer {
  private static toDrug(it: DrugItem): DrugInfo {
    return {
      name: it.name ?? '',
      alias: it.alias ?? '',
      category: it.category ?? '',
      dose: it.dose ?? '',
      usage: it.usage ?? '',
      defaultTime: it.defaultTime ?? '',
      remark: it.remark ?? '',
      // 后台药库只带得走药名和吃法;忌口以本机药库为准(同名时 DrugDB.find 查得到)
      diet: [],
      avoidLevel: 0,
      tags: []
    };
  }

  private static readLocalBytes(localPath: string): ArrayBuffer | null {
    try {
      const f = fileIo.openSync(localPath, fileIo.OpenMode.READ_ONLY);
      const stat = fileIo.statSync(f.fd);
      const buf: ArrayBuffer = new ArrayBuffer(stat.size);
      fileIo.readSync(f.fd, buf);
      fileIo.closeSync(f);
      return buf;
    } catch (e) {
      return null;
    }
  }

  // 通用双通路 JSON 请求:插 USB 线优先走 127.0.0.1:8000(免受换 WiFi 影响),不通立即回落局域网 IP
  private static async requestJson(path: string, method: http.RequestMethod, body?: string): Promise<string> {
    const urls: string[] = DrugServer.ocrBaseUrls();
    for (const base of urls) {
      const req = http.createHttp();
      try {
        const opts: http.HttpRequestOptions = {
          method: method,
          header: { 'Content-Type': 'application/json' },
          connectTimeout: base.indexOf('127.0.0.1') >= 0 ? 1500 : 3500,
          readTimeout: 5000
        };
        if (body !== undefined) {
          opts.extraData = body;
        }
        const resp = await req.request(base + path, opts);
        if (resp.responseCode === 200 && typeof resp.result === 'string') {
          return resp.result as string;
        }
      } catch (e) {
        // 尝试下一个候选地址
      } finally {
        req.destroy();
      }
    }
    return '';
  }

  // 药库模糊匹配
  static async search(query: string): Promise<ServerSearchResult> {
    const out: ServerSearchResult = { ok: false, drugs: [], error: '' };
    const raw: string = await DrugServer.requestJson('/api/drugs?q=' + encodeURIComponent(query), http.RequestMethod.GET);
    if (raw.length === 0) {
      out.error = '无法连接服务器,请检查电脑IP和WiFi';
      return out;
    }
    try {
      const obj: DrugResp = JSON.parse(raw) as DrugResp;
      if (obj.ok !== true) {
        out.error = obj.error ?? '服务器处理失败';
        return out;
      }
      for (const it of (obj.drugs ?? [])) {
        out.drugs.push(DrugServer.toDrug(it));
      }
      out.ok = true;
      return out;
    } catch (e) {
      out.error = '服务器返回格式异常';
      return out;
    }
  }

  // 候选服务器地址:插 USB 线且开启 hdc rport 8000 时 127.0.0.1 毫秒级直通(免受不同 WiFi 网段影响),否则立刻回落局域网 IP
  private static ocrBaseUrls(): string[] {
    const lan: string = ServerConfig.getBaseUrl();
    const local: string = 'http://127.0.0.1:8000';
    return lan === local ? [local] : [local, lan];
  }

  // 上传药盒图片并执行后台离线中文 OCR → 直接返回匹配的药品数据
  static async ocrDrug(localPath: string): Promise<DrugOcrResult> {
    const out: DrugOcrResult = { ok: false, text: '', drug: null, candidates: [], error: '' };
    const buf: ArrayBuffer | null = DrugServer.readLocalBytes(localPath);
    if (buf === null) {
      out.error = '无法读取本地照片';
      return out;
    }
    const fileName: string = localPath.split('/').pop() ?? 'drug.jpg';
    const urls: string[] = DrugServer.ocrBaseUrls();
    for (const base of urls) {
      const url: string = base + '/api/ocr/drug?name=' + encodeURIComponent(fileName);
      const req = http.createHttp();
      try {
        const resp = await req.request(url, {
          method: http.RequestMethod.POST,
          header: { 'Content-Type': 'application/octet-stream' },
          extraData: buf,
          connectTimeout: base.indexOf('127.0.0.1') >= 0 ? 1500 : 4000,
          readTimeout: 20000
        });
        if (resp.responseCode === 200 && typeof resp.result === 'string') {
          const obj: OcrDrugResp = JSON.parse(resp.result as string) as OcrDrugResp;
          if (obj.ok === true) {
            out.ok = true;
            out.text = obj.text ?? '';
            if (obj.drug !== undefined && obj.drug !== null) {
              out.drug = DrugServer.toDrug(obj.drug);
            }
            for (const it of (obj.candidates ?? [])) {
              out.candidates.push(DrugServer.toDrug(it));
            }
            return out;
          }
          out.error = obj.error ?? 'OCR识别失败';
        }
      } catch (e) {
        out.error = '未连上后台识别服务器';
      } finally {
        req.destroy();
      }
    }
    return out;
  }

  // 上传体检报告图片并执行后台离线中文 OCR → 直接返回血压/心率/体温数值
  static async ocrReport(localPath: string): Promise<ReportOcrResult> {
    const out: ReportOcrResult = { ok: false, text: '', vitals: { sys: 0, dia: 0, hr: 0, temp: 0 }, error: '' };
    const buf: ArrayBuffer | null = DrugServer.readLocalBytes(localPath);
    if (buf === null) {
      out.error = '无法读取本地报告图片';
      return out;
    }
    const fileName: string = localPath.split('/').pop() ?? 'report.jpg';
    const urls: string[] = DrugServer.ocrBaseUrls();
    for (const base of urls) {
      const url: string = base + '/api/ocr/report?name=' + encodeURIComponent(fileName);
      const req = http.createHttp();
      try {
        const resp = await req.request(url, {
          method: http.RequestMethod.POST,
          header: { 'Content-Type': 'application/octet-stream' },
          extraData: buf,
          connectTimeout: base.indexOf('127.0.0.1') >= 0 ? 1500 : 4000,
          readTimeout: 20000
        });
        if (resp.responseCode === 200 && typeof resp.result === 'string') {
          const obj: OcrReportResp = JSON.parse(resp.result as string) as OcrReportResp;
          if (obj.ok === true) {
            out.ok = true;
            out.text = obj.text ?? '';
            if (obj.vitals !== undefined && obj.vitals !== null) {
              out.vitals = {
                sys: obj.vitals.sys ?? 0,
                dia: obj.vitals.dia ?? 0,
                hr: obj.vitals.hr ?? 0,
                temp: obj.vitals.temp ?? 0
              };
            }
            return out;
          }
          out.error = obj.error ?? 'OCR识别失败';
        }
      } catch (e) {
        out.error = '未连上后台识别服务器';
      } finally {
        req.destroy();
      }
    }
    return out;
  }

  // 照片留档上传(不执行 OCR 时备用)
  static async uploadPhoto(localPath: string): Promise<boolean> {
    const buf: ArrayBuffer | null = DrugServer.readLocalBytes(localPath);
    if (buf === null) {
      return false;
    }
    const fileName: string = localPath.split('/').pop() ?? 'photo.jpg';
    const urls: string[] = DrugServer.ocrBaseUrls();
    for (const base of urls) {
      const req = http.createHttp();
      try {
        const resp = await req.request(base + '/api/photo?name=' + encodeURIComponent(fileName), {
          method: http.RequestMethod.POST,
          header: { 'Content-Type': 'application/octet-stream' },
          extraData: buf,
          connectTimeout: base.indexOf('127.0.0.1') >= 0 ? 1500 : 4000,
          readTimeout: 15000
        });
        if (resp.responseCode === 200 && typeof resp.result === 'string') {
          const obj: PhotoResp = JSON.parse(resp.result as string) as PhotoResp;
          if (obj.ok === true) {
            return true;
          }
        }
      } catch (e) {
        // 尝试下一个地址
      } finally {
        req.destroy();
      }
    }
    return false;
  }

  // 后台鉴权:申请验证码(优先 USB 127.0.0.1,不通自动回落局域网 IP,彻底离线时降级本地随机码)
  static async sendCode(phone: string): Promise<AuthCodeResult> {
    const out: AuthCodeResult = { ok: false, code: '', error: '' };
    const raw: string = await DrugServer.requestJson('/api/auth/send_code', http.RequestMethod.POST,
      JSON.stringify({ phone: phone }));
    if (raw.length === 0) {
      out.error = 'offline';
      return out;
    }
    try {
      const obj: AuthCodeResp = JSON.parse(raw) as AuthCodeResp;
      if (obj.ok === true && obj.code !== undefined) {
        out.ok = true;
        out.code = obj.code;
        return out;
      }
      out.error = obj.error ?? '';
    } catch (e) {
      out.error = 'offline';
    }
    return out;
  }

  // 后台鉴权:登录并登记老人信息与登录人(家人)身份;同时带回该手机号已登记的家人身份
  static async login(phone: string, code: string, elderName: string, elderAge: number,
    familyRelation: string = '', familyName: string = ''): Promise<AuthLoginResult> {
    const out: AuthLoginResult = { ok: false, token: '', familyRelation: '', familyName: '', error: '' };
    const raw: string = await DrugServer.requestJson('/api/auth/login', http.RequestMethod.POST,
      JSON.stringify({
        phone: phone, code: code, elderName: elderName, elderAge: elderAge,
        familyRelation: familyRelation, familyName: familyName
      }));
    if (raw.length === 0) {
      out.error = 'offline';
      return out;
    }
    try {
      const obj: AuthLoginResp = JSON.parse(raw) as AuthLoginResp;
      if (obj.ok === true) {
        out.ok = true;
        out.token = obj.token ?? '';
        out.familyRelation = obj.familyRelation ?? '';
        out.familyName = obj.familyName ?? '';
        return out;
      }
      out.error = obj.error ?? '登录校验失败';
    } catch (e) {
      out.error = 'offline';
    }
    return out;
  }

  // 上报用户选择进入老人端或家人端;进入家人端时一并登记登录家人的身份(与手机号绑定)
  static async reportRole(phone: string, role: string, familyRelation: string = '', familyName: string = ''): Promise<void> {
    await DrugServer.requestJson('/api/auth/role', http.RequestMethod.POST,
      JSON.stringify({ phone: phone, role: role, familyRelation: familyRelation, familyName: familyName }));
  }

  // 拉取后台已登记身份的家人账号(按当前守护老人过滤,避免不同老人的家人混入)
  static async fetchFamily(elderName: string = ''): Promise<FamilyAccount[]> {
    const q: string = elderName.trim().length > 0 ? ('?elder=' + encodeURIComponent(elderName.trim())) : '';
    const raw: string = await DrugServer.requestJson('/api/family' + q, http.RequestMethod.GET);
    if (raw.length === 0) {
      return [];
    }
    try {
      const obj: FamilyListResp = JSON.parse(raw) as FamilyListResp;
      const out: FamilyAccount[] = [];
      for (const f of (obj.family ?? [])) {
        const item: FamilyAccount = { phone: f.phone ?? '', name: f.name ?? '', relation: f.relation ?? '' };
        out.push(item);
      }
      return out;
    } catch (e) {
      return [];
    }
  }

  // 同步序号:每次 syncToServer 递增。失败重试只允许"最新一次"继续,旧请求的迟到重试直接放弃,
  // 避免旧快照晚到覆盖后台里的新数据。
  private static syncSeq: number = 0;
  // 同步失败(后台重启/USB 抖动/WiFi 切换)后的重试间隔,合计约 10 秒内补上,不再"发完就丢"
  private static readonly SYNC_RETRY_DELAYS: number[] = [1500, 3000, 6000];

  private static delay(ms: number): Promise<void> {
    return new Promise<void>((resolve: () => void) => {
      setTimeout((): void => {
        resolve();
      }, ms);
    });
  }

  // 同步当前老人完整状态快照到后台(按老人分户存储,支持家人端绑定多老人后实时拉取)
  static async syncState(elderName: string, lastBp: string, takenCount: number, totalCount: number,
    pendingAlerts: number, extra?: RemoteElderState): Promise<void> {
    const payload: RemoteElderState = {
      elderId: extra?.elderId ?? '',
      elderPhone: extra?.elderPhone ?? '',
      elderName: elderName,
      elderAge: extra?.elderAge ?? 72,
      liveAlone: extra?.liveAlone ?? true,
      lastBp: lastBp,
      takenCount: takenCount,
      totalCount: totalCount,
      pendingAlerts: pendingAlerts,
      meds: extra?.meds,
      records: extra?.records,
      logs: extra?.logs,
      alerts: extra?.alerts,
      sensors: extra?.sensors,
      activities: extra?.activities,
      contacts: extra?.contacts,
      settings: extra?.settings,
      updatedTs: extra?.updatedTs ?? Date.now(),
      deviceId: (AppStorage.get('deviceId') as string) ?? '',
      role: (AppStorage.get('role') as string) ?? ''
    };
    DrugServer.syncSeq++;
    const seq: number = DrugServer.syncSeq;
    const body: string = JSON.stringify(payload);
    let sent: boolean = false;
    let attempt: number = 0;
    while (!sent && seq === DrugServer.syncSeq && attempt <= DrugServer.SYNC_RETRY_DELAYS.length) {
      if (attempt > 0) {
        await DrugServer.delay(DrugServer.SYNC_RETRY_DELAYS[attempt - 1]);
        if (seq !== DrugServer.syncSeq) {
          return;   // 期间已有更新的本地变更在负责同步
        }
      }
      sent = (await DrugServer.requestJson('/api/sync/state', http.RequestMethod.POST, body)).length > 0;
      attempt++;
    }
  }

  // 拉取后台已建档的所有老人列表(供家人端设置页「添加老人」一键关联)
  static async fetchServerElders(): Promise<ServerElderItem[]> {
    const raw: string = await DrugServer.requestJson('/api/elders', http.RequestMethod.GET);
    if (raw.length === 0) {
      return [];
    }
    try {
      const obj: ServerElderListResp = JSON.parse(raw) as ServerElderListResp;
      return obj.elders ?? [];
    } catch (e) {
      return [];
    }
  }

  // 拉取指定老人的最新实时状态快照(家人端切换老人或定时刷新时调用)
  static async fetchElderState(elderId: string, elderName: string, phone: string): Promise<RemoteElderState | null> {
    const qs: string = `?id=${encodeURIComponent(elderId)}&elder=${encodeURIComponent(elderName)}&phone=${encodeURIComponent(phone)}`;
    const raw: string = await DrugServer.requestJson('/api/elder/state' + qs, http.RequestMethod.GET);
    if (raw.length === 0) {
      return null;
    }
    try {
      const obj: RemoteElderStateResp = JSON.parse(raw) as RemoteElderStateResp;
      if (obj.ok && obj.found && obj.state !== null && obj.state !== undefined) {
        return obj.state;
      }
      return null;
    } catch (e) {
      return null;
    }
  }

  // 分享周报到后台(支持另一位家人账号拉取接收)
  static async shareReport(rep: SharedReport): Promise<boolean> {
    const raw: string = await DrugServer.requestJson('/api/reports', http.RequestMethod.POST, JSON.stringify(rep));
    return raw.length > 0;
  }

  // 拉取后台已分享的周报列表(可按守护老人筛选)
  static async fetchReports(elderName: string = ''): Promise<SharedReport[]> {
    const q: string = elderName.trim().length > 0 ? ('?elder=' + encodeURIComponent(elderName.trim())) : '';
    const raw: string = await DrugServer.requestJson('/api/reports' + q, http.RequestMethod.GET);
    if (raw.length === 0) {
      return [];
    }
    try {
      const obj: ReportListResp = JSON.parse(raw) as ReportListResp;
      return obj.reports ?? [];
    } catch (e) {
      return [];
    }
  }
}
