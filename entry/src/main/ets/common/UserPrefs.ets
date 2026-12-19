// 本机开关(和账号、老人档案无关,换账号也不变):每个键用 PersistentStorage 落盘,进程里只绑定一次。
// PersistentStorage 的规矩:同一个键反复 persistProp 会用磁盘上的旧值盖掉刚写的新值,所以 ensure() 只绑第一次;
// 之后只改 AppStorage 里的值,系统自动写盘
// 还有一条(2026-12-17 真机上查出来的):绑定只能在页面这一侧做。EntryAbility 的 onCreate / loadContent 回调跑在另一个
// 脚本环境里,在那里调 persistProp 读不到盘上的值,还会把默认值写回盘 —— 每次启动都把用户选的外观冲回"跟随系统"。
// 所以取值的方法不绑定,绑定只由根页面(pages/Index)一出来就调 bind(),而且要赶在任何 @StorageLink 之前
export class UserPrefs {
  private static bound: boolean = false;

  // 颜色模式:跟随系统 / 深色 / 浅色(数值和 ConfigurationConstant.ColorMode 一致)
  static readonly COLOR_FOLLOW: number = -1;
  static readonly COLOR_DARK: number = 0;
  static readonly COLOR_LIGHT: number = 1;

  // 根页面调一次:把盘上的值读进 AppStorage,之后改了自动写盘
  static bind(): void {
    UserPrefs.ensure();
  }

  private static ensure(): void {
    if (UserPrefs.bound) {
      return;
    }
    UserPrefs.bound = true;
    try {
      PersistentStorage.persistProp('voiceOn', true);
    } catch (e) {
      // 单键失败时按默认值用
    }
    try {
      PersistentStorage.persistProp('colorMode', UserPrefs.COLOR_FOLLOW);
    } catch (e) {
      // 同上
    }
  }

  // ---------- 语音提醒 ----------
  // 没绑定过(EntryAbility 的回调里)时 AppStorage 里没有这个键,按默认值回
  static voiceOn(): boolean {
    return (AppStorage.get('voiceOn') as boolean) !== false;
  }

  static setVoiceOn(on: boolean): void {
    UserPrefs.ensure();
    AppStorage.setOrCreate('voiceOn', on);
  }

  // ---------- 外观 ----------
  static colorMode(): number {
    const v: number = (AppStorage.get('colorMode') as number) ?? UserPrefs.COLOR_FOLLOW;
    return v === UserPrefs.COLOR_DARK || v === UserPrefs.COLOR_LIGHT ? v : UserPrefs.COLOR_FOLLOW;
  }

  static setColorMode(mode: number): void {
    UserPrefs.ensure();
    AppStorage.setOrCreate('colorMode', mode);
  }
}
