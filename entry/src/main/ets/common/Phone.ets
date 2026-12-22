// 真实拨号:App 内所有"打电话"按钮统一走这里。
// 鸿蒙对三方应用只开放 call.makeCall:拉起系统拨号界面并填好号码,由用户再按一次拨号键。
// 不经系统界面直接拨出的权限(ohos.permission.PLACE_CALL / API 26.0.1 的 DIRECT_CALL)是系统级权限,
// 需要签名 Profile 里开通 ACL 才能用;普通签名的应用声明它会导致安装失败,所以这里不声明任何权限。
// API 24 起 makeCall 带"隐藏拨号盘"选项:真机实测 Mate 60 Pro(HarmonyOS 7 / API 26)上对三方应用不生效,
// 仍是填好号码的系统拨号页;个别支持的机型/版本上可直接进入通话。该方式失败时退回普通系统拨号界面。
// 鸿蒙电脑(2in1)没有手机卡:系统拨号页能打开,但按拨号只会提示"没有该功能",所以电脑上先说明情况再让用户选
// (见 dialOnPc)。
import { call } from '@kit.TelephonyKit';
import { deviceInfo, pasteboard } from '@kit.BasicServicesKit';
import { UIContext } from '@kit.ArkUI';
import { ElderProfile } from './Model';

export interface PhoneResult {
  ok: boolean;      // 是否已拉起系统通话
  tip: string;      // 失败原因(给界面提示用),成功时为空
}

export class Phone {
  // 当前页面的界面上下文(页面进入时经 Notice.attach 登记一次),电脑上的"打电话"说明框要用
  private static hostUi: UIContext | null = null;
  // 电脑上用户选过"打开系统拨号"(比如已经开了和手机的"通信共享"):之后不再提示,直接打开
  private static pcDirect: boolean = false;

  static setHostUi(ui: UIContext): void {
    Phone.hostUi = ui;
  }

  // 当前查看老人的可拨打号码。登录时老人档案的手机号会自动补成本机登录号码,
  // 这个号码其实是操作手机的家人的号码,不能当作老人的号码来拨,所以相同视为"还没填写"
  static elderNumber(): string {
    const list: ElderProfile[] = (AppStorage.get('boundElders') as ElderProfile[]) ?? [];
    const id: string = (AppStorage.get('activeElderId') as string) ?? '';
    const own: string = Phone.normalize((AppStorage.get('loginPhone') as string) ?? '');
    for (const e of list) {
      if (e.id === id) {
        const num: string = Phone.normalize(e.phone);
        return (num.length > 0 && num !== own) ? num : '';
      }
    }
    return '';
  }
  // 取出可拨打的号码:去掉空格/横线/括号,只认 3~20 位数字(可带 + 国家码)。
  // 打码的演示号码(138****6688)、"已绑定账号"这类占位文本、空号码都返回 ''(表示不能拨打)
  static normalize(raw: string): string {
    const s: string = raw.trim().replace(/[\s\-()（）]/g, '');
    if (s.length === 0 || s.indexOf('*') >= 0) {
      return '';
    }
    const digits: string = s.startsWith('+') ? s.substring(1) : s;
    return /^\d{3,20}$/.test(digits) ? s : '';
  }

  static canDial(raw: string): boolean {
    return Phone.normalize(raw).length > 0;
  }

  // 鸿蒙电脑:没有手机卡,系统拨号页按拨号会提示"没有该功能"
  static isPc(): boolean {
    return deviceInfo.deviceType === '2in1';
  }

  // 拨打电话:成功拉起系统通话返回 ok;号码无效或系统通话拉不起来时返回原因
  static async dial(raw: string): Promise<PhoneResult> {
    const num: string = Phone.normalize(raw);
    if (num.length === 0) {
      return { ok: false, tip: '电话号码不完整，无法拨打' };
    }
    if (Phone.isPc() && !Phone.pcDirect) {
      return Phone.dialOnPc(num);
    }
    return Phone.systemDial(num);
  }

  // 拉起系统拨号界面并填好号码
  private static async systemDial(num: string): Promise<PhoneResult> {
    if (deviceInfo.sdkApiVersion >= 24) {
      try {
        const opts: call.MakeCallOptions = { isHideDialScreen: true };
        await call.makeCall(num, opts);
        return { ok: true, tip: '' };
      } catch (e) {
        // 个别机型/版本不支持隐藏拨号盘:退回普通系统拨号界面
      }
    }
    try {
      await call.makeCall(num);
      return { ok: true, tip: '' };
    } catch (e) {
      return { ok: false, tip: '无法打开系统拨号界面，请确认本机可以打电话' };
    }
  }

  // 电脑上:不直接跳进打不通的拨号页,先说清楚情况,让用户选"复制号码"还是"打开系统拨号"。
  // 选了"打开系统拨号"之后(本次运行内)不再提示
  private static dialOnPc(num: string): Promise<PhoneResult> {
    const ui: UIContext | null = Phone.hostUi;
    const copied: () => Promise<PhoneResult> = (): Promise<PhoneResult> => {
      return Phone.copyNumber(num).then((): PhoneResult => Phone.copiedResult(num));
    };
    if (ui === null) {
      return copied();
    }
    return new Promise<PhoneResult>((resolve): void => {
      const copyBtn: AlertDialogButtonOptions = {
        value: '复制号码',
        action: (): void => {
          copied().then((r: PhoneResult): void => {
            resolve(r);
          });
        }
      };
      const dialBtn: AlertDialogButtonOptions = {
        value: '打开系统拨号',
        action: (): void => {
          Phone.pcDirect = true;
          Phone.systemDial(num).then((r: PhoneResult): void => {
            resolve(r);
          });
        }
      };
      const opts: AlertDialogParamWithButtons = {
        title: '在这台电脑上打电话',
        message: `电脑没有手机卡，直接拨号会提示"没有该功能"。\n\n号码：${num}\n可以复制后用手机拨打；想用电脑打，` +
          '需先在电脑"设置 → 更多连接 → 通信共享"里连上华为手机，再点"打开系统拨号"。',
        autoCancel: true,
        alignment: DialogAlignment.Center,
        cancel: (): void => {
          resolve({ ok: false, tip: '已取消拨打' });
        },
        primaryButton: copyBtn,
        secondaryButton: dialBtn
      };
      try {
        ui.showAlertDialog(opts);
      } catch (e) {
        // 说明框没能弹出(页面正在切换等):退回复制号码
        copied().then((r: PhoneResult): void => {
          resolve(r);
        });
      }
    });
  }

  // 把号码写进剪贴板(失败也不影响,提示里仍然带着号码)
  private static copyNumber(num: string): Promise<void> {
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, num);
      return pasteboard.getSystemPasteboard().setData(data).then((): void => {
      }).catch((): void => {
      });
    } catch (e) {
      return Promise.resolve();
    }
  }

  private static copiedResult(num: string): PhoneResult {
    return { ok: false, tip: `电脑不能直接打电话，号码 ${num} 已复制，可在手机上粘贴拨打` };
  }
}
