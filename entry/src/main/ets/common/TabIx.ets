// 页签下标(老人端 elderTab / 家人端 familyTab):底栏、各处"跳到某一页"都用这里的名字,不要再写数字。
// 2026-12-18 起 App 以养生为主:老人端 首页 / 养生 / 用药 / 健康 / 我的,家人端 总览 / 养生 / 告警 / 报告 / 我的
export class TabIx {
  // 老人端(底栏从左到右:首页·养生·用药·健康·我的;2026-12-18 起中间不再有紧急呼叫红钮,5 格均匀排)
  static readonly E_HOME: number = 0;
  static readonly E_CARE: number = 1;
  static readonly E_MED: number = 2;
  static readonly E_HEALTH: number = 3;
  static readonly E_ME: number = 4;

  // 家人端
  static readonly F_HOME: number = 0;
  static readonly F_CARE: number = 1;
  static readonly F_ALERT: number = 2;
  static readonly F_REPORT: number = 3;
  static readonly F_ME: number = 4;
}
