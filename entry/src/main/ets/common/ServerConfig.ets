// ============ 自建局域网服务器配置 ============
// 两件事分开配,互不牵连:
//   · 后台地址 serverHost → 电脑上的数据中心(HTTP 8000:登录、药品识别、语音);
//   · MQTT 中转地址 mqttHost → 告警 / 消警消息走哪个 broker。
// 默认指向开发机局域网 IP;支持在设置页连点5次「关于颐养四季」现场免重编修改并持久化。
export class ServerConfig {
  static readonly DEFAULT_HOST: string = '10.134.10.70';
  static readonly HTTP_PORT: number = 8000;

  // MQTT 放在手机上:broker 内嵌在 App 里(MqttBroker),本机客户端连 127.0.0.1,
  // 开发板连上手机热点后连「网关:1883」就是它。填别的地址 = 不开本机 broker,去连那台机器上的
  // broker(电脑的 mini_broker.py,或另一台用了本机 broker 的手机)
  static readonly LOCAL_BROKER: string = '127.0.0.1';

  static getHost(): string {
    const saved: string = ((AppStorage.get('serverHost') as string) ?? '').trim();
    return saved.length > 0 ? saved : ServerConfig.DEFAULT_HOST;
  }

  static setHost(host: string): void {
    const clean: string = host.trim();
    if (clean.length === 0) {
      return;
    }
    AppStorage.setOrCreate('serverHost', clean);
  }

  static getBaseUrl(): string {
    return `http://${ServerConfig.getHost()}:${ServerConfig.HTTP_PORT}`;
  }

  // 自动发现到的中转地址:家人手机在局域网里搜到老人手机(见 PeerDiscovery)后,这一次运行改连它的中转。
  // 只放内存里、不落盘 —— 老人手机换了地址,下次启动重新搜,不会卡在一个旧地址上
  private static sessionHost: string = '';

  static setSessionHost(host: string): void {
    ServerConfig.sessionHost = host.trim();
  }

  static getSessionHost(): string {
    return ServerConfig.sessionHost;
  }

  static getMqttHost(): string {
    if (ServerConfig.sessionHost.length > 0) {
      return ServerConfig.sessionHost;
    }
    const saved: string = ((AppStorage.get('mqttHost') as string) ?? '').trim();
    return saved.length > 0 ? saved : ServerConfig.LOCAL_BROKER;
  }

  // 用户在联调弹层里填过别的中转地址:这时不去做自动发现,按填的来
  static isManualHost(): boolean {
    const saved: string = ((AppStorage.get('mqttHost') as string) ?? '').trim();
    return saved.length > 0 && saved !== ServerConfig.LOCAL_BROKER;
  }

  static setMqttHost(host: string): void {
    const clean: string = host.trim();
    if (clean.length === 0) {
      return;
    }
    // 手填的地址优先:自动发现的那条让位
    ServerConfig.sessionHost = '';
    AppStorage.setOrCreate('mqttHost', clean);
  }

  // 这台手机自己当 broker(开发板连本机热点);false = 连别处的 broker
  static isMqttLocal(): boolean {
    return ServerConfig.getMqttHost() === ServerConfig.LOCAL_BROKER;
  }
}
