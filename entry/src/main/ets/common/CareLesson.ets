// "做法讲解"的算的部分(不碰界面,PC 上也能测):每款茶要讲几句、每句屏幕上显示什么、朗读念什么、配哪个图标、停多久。
// 讲解 = 开场 1 句 + 每一步 1 句 + 怎么喝 1 句,内容全部来自 CareDB 里这款茶自己的做法,不另编。
import { Tea } from './CareDB';

export class CareLesson {
  // 一共几句
  static count(t: Tea): number {
    return t.method.length + 2;
  }

  // 屏幕上显示的第 i 句(0 = 开场;1..n = 第几步;最后一句 = 怎么喝)
  static shown(t: Tea, i: number): string {
    if (i <= 0) {
      return `${t.name},一共 ${t.method.length} 步,跟着做就行`;
    }
    if (i <= t.method.length) {
      return t.method[i - 1];
    }
    return t.drink;
  }

  // 每句上面的小标题(字幕卡的地方不大,写短一点)
  static label(t: Tea, i: number): string {
    if (i <= 0) {
      return '做法讲解';
    }
    if (i <= t.method.length) {
      return `第 ${i} / ${t.method.length} 步`;
    }
    return '怎么喝';
  }

  // 朗读的第 i 句:要念出"第几步";"10–15"念成"10 到 15"
  static spoken(t: Tea, i: number): string {
    if (i <= 0) {
      return `${t.name},做法讲解,一共 ${t.method.length} 步。`;
    }
    if (i <= t.method.length) {
      return `第 ${i} 步,${CareLesson.plain(t.method[i - 1])}。`;
    }
    return `好了。${CareLesson.plain(t.drink)}。`;
  }

  // 念得顺口的写法:范围里的短横线换成"到"
  private static plain(s: string): string {
    return s.split('–').join('到');
  }

  // 这一句配哪个图标(图标名字见 common/Ui 的 Icons)
  static iconOf(t: Tea, i: number): string {
    if (i <= 0) {
      return 'cup';
    }
    if (i > t.method.length) {
      return 'checkc';
    }
    return CareLesson.stepIcon(t.method[i - 1]);
  }

  // 一步做法说的是哪个动作:先泡 → 煮 → 焖泡 → 切 → 洗茶倒掉 → 冲水 → 加。一步里有几个动作时按这个先后取第一个对上的
  // ("提前泡"排在"煮"前面:薏苡仁那一步说的是泡,括号里的"煮不烂"只是解释)
  static stepIcon(step: string): string {
    if (CareLesson.has(step, ['提前泡', '先泡', '浸泡'])) {
      return 'clock';
    }
    if (CareLesson.has(step, ['煮', '熬', '蒸'])) {
      return 'flame';
    }
    if (CareLesson.has(step, ['焖', '泡 '])) {
      return 'clock';
    }
    if (CareLesson.has(step, ['掰', '切', '拍碎', '去核', '撕', '去壳', '淘洗', '去心'])) {
      return 'edit';
    }
    if (CareLesson.has(step, ['倒掉', '去渣', '滤'])) {
      return 'refresh';
    }
    if (CareLesson.has(step, ['冲入', '冲泡', '加水', '开水', '温水', '水 '])) {
      return 'drop';
    }
    if (CareLesson.has(step, ['加', '搅匀'])) {
      return 'plus';
    }
    return 'cup';
  }

  private static has(s: string, words: string[]): boolean {
    for (const w of words) {
      if (s.indexOf(w) >= 0) {
        return true;
      }
    }
    return false;
  }

  // 朗读着念:一句大约念多久(毫秒)。系统语音没出声、或者用户关了声音时,讲解按这个时长自己往下走
  static holdMs(text: string): number {
    return Math.min(9000, 1600 + text.length * 240);
  }

  // 整段大概多少秒(封面上的"约 xx 秒")
  static seconds(t: Tea): number {
    let ms: number = 0;
    for (let i: number = 0; i < CareLesson.count(t); i++) {
      ms += CareLesson.holdMs(CareLesson.spoken(t, i));
    }
    return Math.round(ms / 1000);
  }
}
