// 权限申请工具:首次走系统授权弹窗;若之前被拒绝导致不再弹窗,自动调起 requestPermissionOnSetting 二次授权弹窗(可在 App 内直接允许)
import { abilityAccessCtrl, common, Permissions } from '@kit.AbilityKit';

export class PermissionUtil {
  // 申请一组权限,全部通过返回 true
  static async request(context: common.UIAbilityContext, perms: Array<Permissions>): Promise<boolean> {
    if (perms.length === 0) {
      return true;
    }
    const atManager = abilityAccessCtrl.createAtManager();
    try {
      const res = await atManager.requestPermissionsFromUser(context, perms);
      const needSecondAsk: Array<Permissions> = [];
      let allOk: boolean = true;
      for (let i = 0; i < res.authResults.length; i++) {
        if (res.authResults[i] !== 0) {
          allOk = false;
          // dialogShownResults 为 false 说明系统因之前拒过未弹窗,调起二次授权弹窗让用户直接点允许
          const shown: boolean = res.dialogShownResults !== undefined && i < res.dialogShownResults.length
            ? res.dialogShownResults[i]
            : true;
          if (!shown && i < perms.length) {
            needSecondAsk.push(perms[i]);
          }
        }
      }
      if (allOk) {
        return true;
      }
      if (needSecondAsk.length > 0) {
        const secRes: Array<abilityAccessCtrl.GrantStatus> = await atManager.requestPermissionOnSetting(context, needSecondAsk);
        return secRes.every((s: abilityAccessCtrl.GrantStatus): boolean => s === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED);
      }
      return false;
    } catch (e) {
      return false;
    }
  }

  // 麦克风权限
  static async requestMicrophone(context: common.UIAbilityContext): Promise<boolean> {
    return PermissionUtil.request(context, ['ohos.permission.MICROPHONE'] as Array<Permissions>);
  }
}
