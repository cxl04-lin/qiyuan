// 应用内的"问小艺"入口:系统的 FunctionComponent。点一下,在小艺的半屏对话里打开"颐养助手"智能体,
// 可以直接说话(语音识别是小艺给的);答话、办事的是本机的颐养助手 —— 小艺经端侧 A2A 找到
// agentability/YianAgentAbility,那边调用 common/AssistantBrain,和 App 里问是同一套。
//
// 用之前要做的两件事(都要在小艺开放平台上,见 %P%\xiaoyi\接入步骤.md):
//   1. 把"颐养助手"建成"端 A2A 模式"的智能体并发布真机测试;
//   2. 把平台给的智能体 ID 填到下面的 XIAOYI_AGENT_ID。
// 没填 ID、或者这台手机 / 账号用不了小艺智能体时,这个入口不渲染、不占地方(App 里原来的"问助手"照常能用)。
//
// !! 2026-12-18 起这个组件没有任何页面在用,先别把它加回页面 !!
// 下面静态引入的 @kit.AgentFrameworkKit 在电脑(2in1)上没有:哪个页面引了本组件,那个页面在电脑上(含电脑模拟器)
// 一加载就 SIGABRT 退回桌面(LastFatalMessage: load hsp failed … hiai.hsp/agentKitHsp),和 ID 填没填无关。
// 等智能体发布、填了 ID 再加回来时,要先解决这个:要么只在手机 / 平板的包里引,要么把带 Kit 的部分拆成运行时按需加载的模块
// (动态 import 能不能避开这个 abort 还没验证)。文件本身保留,接入步骤见 %P%\xiaoyi\接入步骤.md。
import { BusinessError } from '@kit.BasicServicesKit';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { ButtonType, FunctionComponent, FunctionController } from '@kit.AgentFrameworkKit';
import { C } from './Theme';

const DOMAIN = 0x0000;
const TAG = 'XiaoyiEntry';

// "颐养助手"在小艺开放平台上的智能体 ID(创建智能体后,在它配置页的网址链接里能看到)。
// 空串 = 还没发布,应用内不出现"问小艺"入口
export const XIAOYI_AGENT_ID: string = '';

@Component
export struct XiaoyiEntry {
  @Prop title: string = '问小艺';   // 胶囊上的字
  @Prop query: string = '';         // 打开对话框时预先带上的那句问题
  @State ready: boolean = false;    // 探测通过才渲染
  private controller: FunctionController = new FunctionController();

  aboutToAppear(): void {
    this.check();
  }

  aboutToDisappear(): void {
    // 监听要成对取消,否则页面切走再回来会重复触发
    this.controller.off('agentDialogOpened');
    this.controller.off('agentDialogClosed');
  }

  // 先探测、后渲染:智能体没发布、这台手机或华为账号用不了时不渲染(否则会白屏或点了没反应)
  private async check(): Promise<void> {
    if (XIAOYI_AGENT_ID.length === 0) {
      return;
    }
    try {
      const ctx = this.getUIContext()?.getHostContext() as common.UIAbilityContext;
      this.ready = await this.controller.isAgentSupport(ctx, XIAOYI_AGENT_ID);
    } catch (e) {
      const err = e as BusinessError;
      // 11 没同意小艺隐私协议 / 12 没登录华为账号 / 13 没联网:都是这台手机暂时用不了,不是工程的问题
      hilog.warn(DOMAIN, TAG, '小艺智能体暂不可用: %{public}d %{public}s', err.code, err.message);
      this.ready = false;
    }
  }

  build() {
    if (this.ready) {
      FunctionComponent({
        agentId: XIAOYI_AGENT_ID,
        onError: (err: BusinessError): void => {
          hilog.error(DOMAIN, TAG, '打开小艺智能体失败: %{public}d %{public}s', err.code, err.message);
        },
        options: {
          title: this.title,
          queryText: this.query,
          buttonType: ButtonType.CAPSULE,
          isShowShadow: false,
          backgroundColor: C.WHITE,
          titleColors: [C.PRIMARY_DK],
          iconColors: [C.PRIMARY]
        },
        controller: this.controller
      })
    }
  }
}
