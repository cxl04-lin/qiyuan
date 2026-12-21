// 体检报告解析数值结构(血压/心率/体温),0 表示未识别到
export interface Vitals {
  sys: number;   // 收缩压
  dia: number;   // 舒张压
  hr: number;    // 心率
  temp: number;  // 体温
}
