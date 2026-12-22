// OpenHarmony 原生桌面服务卡片生命周期:5 张卡片(今日养生茶 / 用药打卡 / 紧急呼救 / 亲情呼叫 / 健康速览),每种支持 2×4 / 2×2
// 每张卡片拿到的都是同一份快照(FormSync),各卡只显示自己用得到的字段。
// 卡片上的按钮一律走 router 进 App 办事(看做法 / 真实打卡 / 语音提醒 / 拨号 / 发起呼救),数据和家人端保持一致
// (今日养生茶卡自己按 CareDB.pickToday 算今天喝哪款,快照里只带"要避开哪几款";其它卡的数字都在快照里)
import { Want } from '@kit.AbilityKit';
import { FormExtensionAbility, formBindingData, formInfo, formProvider } from '@kit.FormKit';
import { CardSnapshot, FormSync } from '../common/FormSync';

export default class EntryFormAbility extends FormExtensionAbility {
  onAddForm(want: Want): formBindingData.FormBindingData {
    const formId: string = want.parameters ? `${want.parameters['ohos.extra.param.key.form_identity'] ?? ''}` : '';
    if (formId.length > 0) {
      FormSync.addFormId(this.context, formId);
    }
    const snap: CardSnapshot = FormSync.loadSnapshot(this.context);
    return formBindingData.createFormBindingData(snap);
  }

  onUpdateForm(formId: string): void {
    const snap: CardSnapshot = FormSync.loadSnapshot(this.context);
    const bindData = formBindingData.createFormBindingData(snap);
    formProvider.updateForm(formId, bindData).catch(() => {});
  }

  onFormEvent(formId: string, message: string): void {
    // 卡片按钮都走 router 进 App 办事,这里不再处理卡片自己改进度的 message 事件
  }

  onRemoveForm(formId: string): void {
    FormSync.removeFormId(this.context, formId);
  }

  onAcquireFormState(want: Want): formInfo.FormState {
    return formInfo.FormState.READY;
  }
}
