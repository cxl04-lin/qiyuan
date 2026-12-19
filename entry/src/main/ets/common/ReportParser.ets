// 体检报告文字解析(纯本地,无网络):把"血压135/82 心率76 体温36.5"这类文字解析成数值。
// 原先属于云端OCR流程的一部分,现改为:用户拍照留档后手动输入/粘贴报告文字,本地解析自动填表。
import { Vitals } from './Vitals';

export class ReportParser {
  // 从报告文字里解析血压/心率/体温;0 表示没识别到
  static parseVitals(rawText: string): Vitals {
    const v: Vitals = { sys: 0, dia: 0, hr: 0, temp: 0 };
    const text: string = rawText;
    const compact: string = text.replace(/\s/g, '');

    // ---- 血压:优先"收缩压...舒张压"分开写,其次"135/82"斜杠写法 ----
    // 血压形态1:收缩压、舒张压各自独立匹配,中间允许隔单位/括号/缩写
    // 防护:两值相等或倒置视为关键词连排误报,转后续形态
    const sysTag: RegExpMatchArray | null = compact.match(/收缩压[^\d]{0,10}(\d{2,3})/);
    const diaTag: RegExpMatchArray | null = compact.match(/舒张压[^\d]{0,10}(\d{2,3})/);
    let form1: boolean = false;
    if (sysTag !== null && sysTag.length >= 2 && diaTag !== null && diaTag.length >= 2) {
      const s: number = parseInt(sysTag[1]);
      const d: number = parseInt(diaTag[1]);
      if (s !== d && d < s) {
        v.sys = s;
        v.dia = d;
        form1 = true;
      }
    }
    if (!form1) {
      // 血压形态2:135/82 斜杠写法(带血压上下文优先,其次带单位,最后通用)
      let slash: RegExpMatchArray | null = compact.match(/血压[:：]?(\d{2,3})[\/／](\d{2,3})/);
      if (slash === null) {
        slash = compact.match(/(\d{2,3})[\/／](\d{2,3})mmHg/);
      }
      if (slash === null) {
        slash = compact.match(/(\d{2,3})[\/／](\d{2,3})/);
      }
      if (slash !== null && slash.length >= 3) {
        const s: number = parseInt(slash[1]);
        const d: number = parseInt(slash[2]);
        if (d < s) {
          v.sys = s;
          v.dia = d;
        }
      }
    }
    // 血压形态3:表格式报告,数值与关键词分离在不同词条(按换行/空格拆词,顺序消费数值)
    if (v.sys === 0 || v.dia === 0) {
      const words: string[] = compact.split(/[，,;；|｜\n]/).filter((t: string) => t.length > 0);
      let kp1: number = -1;
      let kp2: number = -1;
      for (let i = 0; i < words.length; i++) {
        if (kp1 < 0 && words[i].includes('收缩压')) {
          kp1 = i;
        } else if (kp2 < 0 && words[i].includes('舒张压')) {
          kp2 = i;
        }
      }
      if (kp1 >= 0) {
        let sysPos: number = -1;
        for (let i = kp1 + 1; i < words.length; i++) {
          const n: string = ReportParser.legalNumWord(words[i]);
          if (n.length > 0) {
            v.sys = parseInt(n);
            sysPos = i;
            break;
          }
        }
        if (v.dia === 0 && kp2 >= 0) {
          const start: number = Math.max(kp2 + 1, sysPos + 1);
          for (let i = start; i < words.length; i++) {
            const n: string = ReportParser.legalNumWord(words[i]);
            if (n.length > 0) {
              const d: number = parseInt(n);
              if (d < v.sys) {
                v.dia = d;
              }
              break;
            }
          }
        }
      }
    }

    // 血压形态4:表格式 OCR 输出的两个连续 xxxmmHg (如 "135mmHg 82mmHg")
    if (v.sys === 0 || v.dia === 0) {
      const mmMatches: RegExpMatchArray | null = compact.match(/\d{2,3}mmHg/gi);
      if (mmMatches !== null && mmMatches.length >= 2) {
        const s: number = parseInt(mmMatches[0]);
        const d: number = parseInt(mmMatches[1]);
        if (s >= 80 && s <= 260 && d >= 40 && d <= 160 && d < s) {
          v.sys = s;
          v.dia = d;
        }
      }
    }

    // ---- 心率:优先"心率76",其次"76次/分" ----
    const hrTag: RegExpMatchArray | null = compact.match(/心率[:：]?(\d{2,3})/);
    if (hrTag !== null && hrTag.length >= 2) {
      v.hr = parseInt(hrTag[1]);
    } else {
      const hrUnit: RegExpMatchArray | null = compact.match(/(\d{2,3})次[\/／]?分/);
      if (hrUnit !== null && hrUnit.length >= 2) {
        v.hr = parseInt(hrUnit[1]);
      }
    }

    // ---- 体温:"体温36.5" 或 "36.5℃" ----
    const tempTag: RegExpMatchArray | null = compact.match(/体温[:：]?(\d{2}\.\d{1,2})/);
    if (tempTag !== null && tempTag.length >= 2) {
      v.temp = parseFloat(tempTag[1]);
    } else {
      const tempUnit: RegExpMatchArray | null = compact.match(/(\d{2}\.\d{1,2})[℃°]/);
      if (tempUnit !== null && tempUnit.length >= 2) {
        v.temp = parseFloat(tempUnit[1]);
      }
    }

    // 合理性兜底:明显不合理的值清零,避免自动填入离谱数字
    if (v.sys < 60 || v.sys > 260) { v.sys = 0; }
    if (v.dia < 40 || v.dia > 160) { v.dia = 0; }
    if (v.hr < 40 || v.hr > 200) { v.hr = 0; }
    if (v.temp < 35 || v.temp > 43) { v.temp = 0; }
    return v;
  }

  // 词条是否为合法数值词(40-260)。跳过含 -/~ 的参考范围(如90-139)和关键词词条本身。
  private static legalNumWord(t: string): string {
    if (t.includes('-') || t.includes('~') || t.includes('～')) {
      return '';
    }
    if (t.includes('收缩压') || t.includes('舒张压')) {
      return '';
    }
    const m: RegExpMatchArray | null = t.match(/\d{2,3}/);
    if (m !== null) {
      const n: number = parseInt(m[0]);
      if (n >= 40 && n <= 260) {
        return m[0];
      }
    }
    return '';
  }
}
