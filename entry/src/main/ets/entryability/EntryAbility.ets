import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { Store } from '../common/Store';
import { FormSync } from '../common/FormSync';
import { Notice } from '../common/Notice';
import { Fit } from '../common/FitScale';
import { AgentBridge } from '../common/AgentBridge';
import { PeerDiscovery } from '../common/PeerDiscovery';
import { SpeechPlayer } from '../common/SpeechPlayer';
import { DrugRepo } from '../common/DrugRepo';
import { TabIx } from '../common/TabIx';

const DOMAIN = 0x0000;
const TAG = 'EntryAbility';

export default class EntryAbility extends UIAbility {
  // 首页是否已加载完成(本地用药数据已就绪):决定桌面卡片「吃药提醒」是立刻播报,还是等加载完再播
  private static uiReady: boolean = false;

  private applyCardTarget(want: Want): void {
    const params = want.parameters;
    if (!params) {
      return;
    }
    const target: string = `${params['targetTab'] ?? ''}`;
    // 冷启动时登录页之后默认停在角色选择页;从桌面卡片点进来的,直接进老人端对应的页(见 pages/Index)
    if (target.length > 0) {
      AppStorage.setOrCreate('cardEnter', true);
    }
    if (target === 'help' || target === 'home') {
      // 老版本的呼救卡传 help:底栏中间的红钮 2026-12-18 去掉了,现在停在首页(新卡会另外带 cardAction = sos,见下面)
      AppStorage.setOrCreate('elderTab', TabIx.E_HOME);
    } else if (target === 'care') {
      // 桌面「今日养生茶」卡:进养生页;带了 teaId 的话再打开这款茶的详情(由养生页打开,见 views/CareView)
      AppStorage.setOrCreate('elderTab', TabIx.E_CARE);
      AppStorage.setOrCreate('cardTeaId', `${params['teaId'] ?? ''}`);
    } else if (target === 'health') {
      AppStorage.setOrCreate('elderTab', TabIx.E_HEALTH);
    } else if (target === 'med') {
      AppStorage.setOrCreate('elderTab', TabIx.E_MED);
    } else if (target === 'settings') {
      AppStorage.setOrCreate('elderTab', TabIx.E_ME);
    }
    // 桌面「紧急呼救」卡:打开 App 并直接发起紧急呼救(通知家人 + 拨给首位紧急联系人,不加二次确认)
    if (`${params['cardAction'] ?? ''}` === 'sos') {
      AppStorage.setOrCreate('pendingSos', true);
      if (EntryAbility.uiReady) {
        Store.runPendingSos();
      }
    }
    // 桌面卡片「吃药提醒」:打开 App 并语音播报现在该吃的药
    if (`${params['cardAction'] ?? ''}` === 'medRemind') {
      AppStorage.setOrCreate('pendingMedRemind', true);
      if (EntryAbility.uiReady) {
        Store.runPendingMedReminder();
      }
    }
    // 桌面卡片「已吃药」:打开 App 把现在该吃的药真实打卡
    if (`${params['cardAction'] ?? ''}` === 'takeMed') {
      AppStorage.setOrCreate('pendingCardTake', true);
      if (EntryAbility.uiReady) {
        Store.runPendingCardTake();
      }
    }
    // 桌面「亲情呼叫」卡:打开 App 直接拨打首位紧急联系人
    if (`${params['cardAction'] ?? ''}` === 'callPrimary') {
      AppStorage.setOrCreate('pendingCardCall', true);
      if (EntryAbility.uiReady) {
        Store.runPendingCardCall();
      }
    }
    // 点击系统通知回到 App:通知里带上 targetPage=messages,进入主界面后打开消息中心
    if (`${params['targetPage'] ?? ''}` === 'messages') {
      AppStorage.setOrCreate('pendingPage', 'messages');
    }
  }

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onCreate');
    Notice.setContext(this.context);
    FormSync.setContext(this.context);
    PeerDiscovery.setContext(this.context);
    SpeechPlayer.setContext(this.context);
    // 药库(关系型数据库)由主进程管:第一次启动把包里的药品和忌口导进本机数据库
    DrugRepo.setContext(this.context, true);
    // 外观(深色 / 浅色)和语音开关不在这里套用:这段回调在另一个脚本环境里,读不到盘上存的设置,还会把它冲掉
    // (2026-12-17 真机上查出来的,见 common/UserPrefs);改由根页面 pages/Index 一出来就做
    // 小艺的智能体在另一个进程里:在这里(主进程)开一个本机通道,让它能把用户的话转过来(见 common/AgentBridge)
    AgentBridge.start(this.context);
    this.applyCardTarget(want);
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    this.applyCardTarget(want);
  }

  onDestroy(): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onWindowStageCreate');
    FormSync.setContext(this.context);
    // 多端适配:先按窗口大小估一下页面可用区域,页面加载后量到实际尺寸再修正
    Fit.seed(windowStage);
    windowStage.loadContent('pages/Login', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, TAG, 'Failed to load the content. Cause: %{public}s', JSON.stringify(err) ?? '');
        return;
      }
      // 电脑(2in1)上窗口还是悬浮小窗的话,把它最大化(界面铺满整屏);手机、平板上什么都不做
      Fit.maximizeOnPc(windowStage);
      Store.init();
      // 按身份登记 / 搜索另一台手机(老人手机登记本机中转,家人手机去找它)
      PeerDiscovery.refresh();
      FormSync.pushAll();
      EntryAbility.uiReady = true;
      Store.runPendingMedReminder();
      Store.runPendingCardTake();
      Store.runPendingCardCall();
      Store.runPendingSos();
      hilog.info(DOMAIN, TAG, 'Succeeded in loading the content.');
    });
  }

  onWindowStageDestroy(): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onForeground');
    // 前台:提醒用页面顶部横幅,并静默写入通知中心
    AppStorage.setOrCreate('appForeground', true);
    Notice.setForeground(true);
  }

  onBackground(): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onBackground');
    // 后台:提醒改走系统"社交通讯"通知(系统横幅 + 铃声)
    AppStorage.setOrCreate('appForeground', false);
    Notice.setForeground(false);
  }
}
