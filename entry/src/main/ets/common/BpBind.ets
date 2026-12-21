// 米家血压计的绑定信息(设备地址 + 密钥),存本机、换账号也不变:每个键用 PersistentStorage 落盘,进程里只绑一次。
// 规矩同 UserPrefs:同一个键反复 persistProp 会用磁盘上的旧值盖掉刚写的新值,所以 ensure() 只绑第一次;之后只改 AppStorage,系统自动写盘。
// 密钥是使用者自己小米账号里这台设备的 bindkey,只存在这台手机上,不传给任何人(颐养四季的服务器也不传)
export class BpBind {
  private static bound: boolean = false;

  private static ensure(): void {
    if (BpBind.bound) {
      return;
    }
    BpBind.bound = true;
    try {
      PersistentStorage.persistProp('bpMiMac', '');
    } catch (e) {
      // 单键失败时按默认值用
    }
    try {
      PersistentStorage.persistProp('bpMiKey', '');
    } catch (e) {
      // 同上
    }
  }

  // 设备地址,平时的写法(98:17:1A:80:78:52);没存过是 ''
  static mac(): string {
    BpBind.ensure();
    return ((AppStorage.get('bpMiMac') as string) ?? '').trim();
  }

  // 密钥,32 位十六进制;没存过是 ''
  static key(): string {
    BpBind.ensure();
    return ((AppStorage.get('bpMiKey') as string) ?? '').trim();
  }

  static ready(): boolean {
    return BpBind.key().replace(/[^0-9a-fA-F]/g, '').length === 32;
  }

  static set(mac: string, key: string): void {
    BpBind.ensure();
    AppStorage.setOrCreate('bpMiMac', mac.trim());
    AppStorage.setOrCreate('bpMiKey', key.trim());
  }

  // 从血压计的心跳广播里认出了地址:只更新地址,密钥不动
  static setMac(mac: string): void {
    BpBind.ensure();
    AppStorage.setOrCreate('bpMiMac', mac.trim());
  }

  static clear(): void {
    BpBind.set('', '');
  }
}
