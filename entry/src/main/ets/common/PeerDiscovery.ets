// 两台手机自动找到对方(mDNS 局域网服务发现),不用手填 IP
// 默认每台手机自己当中转(broker),两台互相看不见。这里的分工:
//   · 老人手机:本机中转开起来后,在局域网里登记一个服务 _yian._tcp(端口 1883)—— "设备可见";
//   · 家人手机:搜这个服务,搜到老人手机就改连它的中转(只管这一次运行,不落盘,见 ServerConfig.setSessionHost);
//     老人手机不见了(关机 / 换了网络)就回到自己的本机中转。
// 手填过中转地址的(联调弹层里)不做自动发现,按填的来。
// 只在同一个局域网里有效(同一个 Wi-Fi,或家人手机连着老人手机的热点)。
import { mdns } from '@kit.NetworkKit';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { ServerConfig } from './ServerConfig';

const DOMAIN: number = 0x0000;
const TAG: string = 'YianDiscover';

export class PeerDiscovery {
  static readonly TYPE: string = '_yian._tcp';
  static readonly PORT: number = 1883;

  private static ctx: common.Context | null = null;
  private static local: mdns.LocalServiceInfo | null = null;       // 已经登记出去的本机服务
  private static browser: mdns.DiscoveryService | null = null;     // 正在用的搜索器
  private static hosts: Map<string, string> = new Map<string, string>();   // 搜到的服务名 → 地址
  // 连续几次连不上:搜到的那台已经不在了,却没收到"服务消失"的通知时,靠它回到本机中转
  private static fails: number = 0;
  // 由 SyncService 登记(避免这里反向依赖它):中转地址变了要重连
  private static reconnect: (() => void) | null = null;

  static setContext(ctx: common.Context): void {
    PeerDiscovery.ctx = ctx;
  }

  static setReconnect(fn: (() => void) | null): void {
    PeerDiscovery.reconnect = fn;
  }

  private static chosen(): boolean {
    return (AppStorage.get('roleChosen') as boolean) === true;
  }

  private static myRole(): string {
    return (AppStorage.get('role') as string) ?? 'elder';
  }

  // 启动、选好身份、换身份之后调用:该登记的登记,该搜索的搜索
  static refresh(): void {
    try {
      if (!PeerDiscovery.chosen()) {
        // 还停在角色选择页:两边都先不动,免得还没选身份就把自己登记成"老人手机"
        return;
      }
      if (PeerDiscovery.myRole() === 'elder') {
        PeerDiscovery.stopBrowse();
        // 之前当家人端时连的是别人的中转:现在自己当老人端,回到本机
        ServerConfig.setSessionHost('');
        if (ServerConfig.isManualHost()) {
          PeerDiscovery.withdraw();
        } else {
          PeerDiscovery.advertise();
        }
        return;
      }
      PeerDiscovery.withdraw();
      if (ServerConfig.isManualHost()) {
        PeerDiscovery.stopBrowse();
      } else {
        PeerDiscovery.browse();
      }
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'refresh failed');
    }
  }

  // 和中转的连接变化(由 SyncService 调用)
  static onLink(connected: boolean): void {
    if (connected) {
      PeerDiscovery.fails = 0;
      return;
    }
    if (ServerConfig.getSessionHost().length === 0) {
      return;
    }
    PeerDiscovery.fails = PeerDiscovery.fails + 1;
    // 约 30 秒连不上(每 5 秒重试一次):认为搜到的那台已经不在了
    if (PeerDiscovery.fails >= 6) {
      hilog.info(DOMAIN, TAG, 'discovered broker unreachable, back to local');
      PeerDiscovery.hosts.clear();
      ServerConfig.setSessionHost('');
      PeerDiscovery.reconnectAll();
    }
  }

  // ---------- 老人手机:登记本机中转 ----------
  private static advertise(): void {
    const ctx: common.Context | null = PeerDiscovery.ctx;
    if (PeerDiscovery.local !== null || ctx === null || !ServerConfig.isMqttLocal()) {
      return;
    }
    const suffix: string = shortDeviceId();
    const info: mdns.LocalServiceInfo = {
      serviceType: PeerDiscovery.TYPE,
      serviceName: 'yian-elder-' + suffix,
      port: PeerDiscovery.PORT
    };
    PeerDiscovery.local = info;
    mdns.addLocalService(ctx, info).then((): void => {
      hilog.info(DOMAIN, TAG, 'advertised %{public}s', info.serviceName);
    }).catch((e: BusinessError): void => {
      PeerDiscovery.local = null;
      hilog.warn(DOMAIN, TAG, 'advertise failed, code=%{public}d %{public}s', e.code, e.message);
    });
  }

  private static withdraw(): void {
    const ctx: common.Context | null = PeerDiscovery.ctx;
    const info: mdns.LocalServiceInfo | null = PeerDiscovery.local;
    PeerDiscovery.local = null;
    if (info === null || ctx === null) {
      return;
    }
    mdns.removeLocalService(ctx, info).catch((e: BusinessError): void => {
      hilog.info(DOMAIN, TAG, 'withdraw: %{public}s', e.message);
    });
  }

  // ---------- 家人手机:搜老人手机 ----------
  private static browse(): void {
    const ctx: common.Context | null = PeerDiscovery.ctx;
    if (PeerDiscovery.browser !== null || ctx === null) {
      return;
    }
    try {
      const b: mdns.DiscoveryService = mdns.createDiscoveryService(ctx, PeerDiscovery.TYPE);
      PeerDiscovery.browser = b;
      b.on('serviceFound', (info: mdns.LocalServiceInfo): void => {
        PeerDiscovery.resolve(info);
      });
      b.on('serviceLost', (info: mdns.LocalServiceInfo): void => {
        PeerDiscovery.onLost(info.serviceName);
      });
      b.startSearchingMDNS();
      hilog.info(DOMAIN, TAG, 'searching %{public}s', PeerDiscovery.TYPE);
    } catch (e) {
      PeerDiscovery.browser = null;
      hilog.warn(DOMAIN, TAG, 'browse failed');
    }
  }

  private static stopBrowse(): void {
    const b: mdns.DiscoveryService | null = PeerDiscovery.browser;
    PeerDiscovery.browser = null;
    if (b === null) {
      return;
    }
    try {
      b.stopSearchingMDNS();
      b.off('serviceFound');
      b.off('serviceLost');
    } catch (e) {
      // 搜索器已经不在了
    }
  }

  // 搜到一条服务:解析出它的地址
  private static resolve(info: mdns.LocalServiceInfo): void {
    const ctx: common.Context | null = PeerDiscovery.ctx;
    if (ctx === null || PeerDiscovery.browser === null) {
      return;
    }
    mdns.resolveLocalService(ctx, info).then((r: mdns.LocalServiceInfo): void => {
      const host: string = r.host !== undefined && r.host !== null ? r.host.address : '';
      if (host.length > 0) {
        PeerDiscovery.onFound(info.serviceName, host);
      }
    }).catch((e: BusinessError): void => {
      hilog.info(DOMAIN, TAG, 'resolve failed, code=%{public}d', e.code);
    });
  }

  private static onFound(name: string, host: string): void {
    const firstTime: boolean = !PeerDiscovery.hosts.has(name);
    PeerDiscovery.hosts.set(name, host);
    hilog.info(DOMAIN, TAG, 'found %{public}s at %{public}s', name, host);
    if (!firstTime || ServerConfig.getSessionHost().length > 0 || ServerConfig.isManualHost()) {
      return;
    }
    // 第一台搜到的老人手机:这一次运行改连它的中转
    ServerConfig.setSessionHost(host);
    PeerDiscovery.fails = 0;
    PeerDiscovery.reconnectAll();
  }

  private static onLost(name: string): void {
    const host: string = PeerDiscovery.hosts.get(name) ?? '';
    PeerDiscovery.hosts.delete(name);
    if (host.length === 0 || host !== ServerConfig.getSessionHost()) {
      return;
    }
    hilog.info(DOMAIN, TAG, 'lost %{public}s, back to local', host);
    ServerConfig.setSessionHost('');
    PeerDiscovery.reconnectAll();
  }

  private static reconnectAll(): void {
    if (PeerDiscovery.reconnect !== null) {
      PeerDiscovery.reconnect();
    }
  }
}

// 本机标识的最后 4 位:服务名带上它,同一个局域网里有多台老人手机也不会重名
function shortDeviceId(): string {
  const id: string = (AppStorage.get('deviceId') as string) ?? '';
  return id.length > 4 ? id.substring(id.length - 4) : (id.length > 0 ? id : '0000');
}
