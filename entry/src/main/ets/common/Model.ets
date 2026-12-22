// 数据模型定义(与设计文档§5数据模型对应)
export interface Contact {
  name: string;
  relation: string;
  phone: string;
  primary: boolean;
}

// 药品:times为每日服药时间点,taken与times一一对应(今日打卡状态)
export interface Medication {
  id: number;
  name: string;
  dose: string;
  times: string[];
  taken: boolean[];
  photoUri?: string;   // 药盒照片凭证(可选,自由添加时拍摄/相册选择;旧数据无此字段)
  note?: string;       // 备注(可选,如注意事项)
  takenDay?: string;   // 最近一次打卡的日期(yyyyMMdd)。不是今天的打卡不算"今天吃过"(见 Store.rollMedDay)
}

// 一顿药 = 哪种药的第几个时间点。一种药一天吃几次就有几顿,打卡 / 提醒 / 统计都按顿算(见 Store.dosesOf)
export interface Dose {
  medId: number;
  idx: number;      // 在 Medication.times / taken 里的下标
  time: string;     // 这一顿的时间,如 "早 8:00"
}

// 30天健康日数据(daily)
export interface DayLog {
  day: number;      // 1-30(距离今天的天数序号)
  sys: number;      // 收缩压
  dia: number;      // 舒张压
  hr: number;       // 心率
  temp: number;     // 体温:这一项已下线(2026-12-16 用户去掉),不再录入也不再显示;旧存档和演示数据里还带着,没有代码再读它
}

// 最近手动/自动测量记录(列表展示用)
export interface HealthRecord {
  id: number;
  label: string;    // 展示时间,如"今天 8:30"
  sys: number;
  dia: number;
  hr: number;
  abnormal: boolean;
  temp?: number;    // 体温(℃):已下线,只有旧记录上可能还带着;不再录入也不再显示
}

export interface Alert {
  id: number;
  type: string;     // sos/health/inactivity/medMiss(gas/fire/fall/water 已下线,见 Persist.isRetiredAlert)
  level: string;    // 紧急/关注/提示
  time: string;
  content: string;
  status: string;   // pending/done
  handler: string;
  method: string;
}

export interface SensorState {
  type: string;     // fire/gas
  label: string;
  status: string;   // 正常/滴水/异常/未接入
}

export interface ActivityEvent {
  at: string;
  what: string;
  ts?: number;       // 发生时刻(毫秒时间戳):算"最近 7 天打卡了几次"用;旧数据没有这个字段
  count?: number;    // 这一条里包含几顿药(一次给同一顿的几种药打卡时大于 1);旧记录没有这个字段,按 1 算
}

// 最近 7 天的服药打卡情况(见 Store.medWeek)
export interface MedWeek {
  taken: number;      // 实际打卡次数
  expected: number;   // 应服次数;0 = 还没法算(这段时间一次都没打过,或者还没有用药计划)
}

// 智能体主动开口的消息上附带的待执行按钮(点了即执行,并从消息上移除;区别于 ChatMsg 里"已自动执行"的动作卡)
export interface ChatButton {
  label: string;     // 按钮文案:一键打卡 / 通知家人 / 提醒复测 / 暂不用
  act: string;       // taken(服药打卡) / bpNotify(通知家人) / bpRemind(提醒复测) / dismiss(只是收起)
                     // (以前还有 ack = 远程消警;燃气 / 明火告警下线后一起去掉了)
  target?: string;   // 动作目标:taken=药品id
}

export interface ChatMsg {
  role: string;     // me/bot
  text: string;
  kind?: string;      // chat/call/reminder/sos,旧数据无此字段
  fromRole?: string;  // elder/family
  time?: string;
  read?: boolean;
  id?: string;        // 主动开口的消息用它当去重键(nudge_xxx):同一件事只主动提一次
  actionTitle?: string;   // 智能体已执行的工具动作标题
  actionBadge?: string;   // 状态小标签(如 正常/偏高/已送达/紧急)
  actionKind?: string;    // ok/warn/danger/primary
  actionDetail?: string;  // 执行详情摘要
  elderId?: string;       // 这条对话属于哪位老人:多轮上下文只取当前老人的对话,切换老人后不答串
  proactive?: string;     // 主动开口的消息标记:sec(安防告警) / bp(血压连续偏高) / med(到点未服药)
  buttons?: ChatButton[]; // 主动开口消息附带的待执行按钮,点过即移除
  engine?: string;        // 这条回答是谁答的:llm(端侧大模型) / cloud(云端大模型) / rule(端侧规则问答);工具执行的不标
  topic?: string;         // 这条回答聊的是哪件事(bp / med:药名 / alert …),下一句是追问时按它接着答
}

// 跳到智能体页时带的路由参数:让输入框预填这个问题(添加药品页"问 AI 这药怎么吃"用)
export interface AiAskParams {
  ask: string;
}

// 跳到茶饮详情页(养生页):id = common/CareDB 里茶饮的编号
export interface TeaParams {
  id: string;
}

// 跳到茶类页(养生页点一个茶类进来):need = 茶类的编号(养气血 / 解疲累 ……,见 CareDB.needs);'' = 全部茶饮
export interface TeaListParams {
  need: string;
}

// 跳到忌口页:name = 用药计划里的药名(看这种药的忌口);food = 按食物找药('' = 不按食物找)。两个都为空 = 只进去搜索
export interface DietParams {
  name: string;
  food: string;
}

// 点对点消息(消息中心/来电/提醒):与 AI 问答的 chats 分开存
export interface CmdMessage {
  id: string;         // 全局唯一,去重靠它
  kind: string;       // chat/call/reminder/sos/ai
  fromRole: string;   // elder/family
  toRole: string;     // elder/family
  fromName: string;
  text: string;
  time: string;
  read: boolean;
  status: string;     // call: incoming/answered;其他: sent
  elderId?: string;   // 说的是哪位老人。家人端绑了几位老人时,消息中心只显示当前查看的这一位的(见 Store.msgElderId);旧存档里没有
}

// 家人端绑定的单个老人档案(支持绑定多位老人并一键切换查看实时状态)
export interface ElderProfile {
  id: string;         // 唯一标识:优先老人手机号,否则 'elder_' + 姓名
  name: string;       // 称呼,如 '张奶奶' / '李爷爷'
  age: number;
  phone: string;      // 关联手机号(可选,用于跨设备实时同步)
  liveAlone: boolean; // 是否独居
  hasSensor: boolean; // 是否绑定南向 RK2206 居家传感设备
}

// 单个老人的本地数据快照(切换老人时秒级保存与恢复)
export interface ElderSnapshot {
  elderId: string;
  meds: Medication[];
  records: HealthRecord[];
  logs: DayLog[];
  alerts: Alert[];
  sensors: SensorState[];
  activities: ActivityEvent[];
  contacts: Contact[];
  chats?: ChatMsg[];
  updatedAt: string;
  updatedTs?: number;
}

// 守护设置:设置页里老人手机和家人手机都能改的血压判定标准,两台之间互相同步,ts 大的那份为准
export interface GuardSettings {
  thStd: boolean;      // 血压判定:true 标准(≥140/90) / false 灵敏(≥135/85)
  ts: number;          // 最后一次改动的时间,两台手机比对新旧用
}
