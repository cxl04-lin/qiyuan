// 多端适配的换算:平板等大屏上字号、图标按倍数放大,页面铺满整个屏幕(见 FitFrame)。
// 只做计算、不依赖界面;Theme 里的字号函数(fs / fx)也从这里取倍数。
// 手机上倍数是 1,显示和原来完全一样。
import { display } from '@kit.ArkUI';
import { window } from '@kit.ArkUI';
import { deviceInfo } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

export class Fit {
  // 手机版的设计尺寸(vp)
  static readonly BASE_W: number = 388;
  static readonly BASE_H: number = 837;         // 竖屏:放大到高度和手机一致,正好铺满
  static readonly BASE_H_WIDE: number = 780;    // 横屏:可用高度里状态栏占比更小,可以再多放大一点

  // 页面实际可用的宽高(vp),放在 AppStorage 里;各页面的 FitFrame 自己量、自己改
  static areaW(): number {
    return (AppStorage.get('fitAreaW') as number) ?? 0;
  }

  static areaH(): number {
    return (AppStorage.get('fitAreaH') as number) ?? 0;
  }

  static setArea(w: number, h: number): void {
    if (!(w > 0) || !(h > 0) || (Math.round(w) === Fit.areaW() && Math.round(h) === Fit.areaH())) {
      return;
    }
    AppStorage.setOrCreate('fitAreaW', Math.round(w));
    AppStorage.setOrCreate('fitAreaH', Math.round(h));
  }

  // 断点(和鸿蒙"一次开发多端部署"的官方分档一致,按窗口宽度 vp):
  //   sm  < 600        手机竖屏、折叠屏折叠着、分屏
  //   md  600 ~ 839    折叠屏展开、平板竖屏
  //   lg  ≥ 840        平板横屏、电脑窗口
  // md / lg 算"宽屏":主界面的导航从底部胶囊栏挪到左边一栏(见 ElderMain / FamilyMain 的 sideNav)
  static readonly BREAK_MD: number = 600;
  static readonly BREAK_LG: number = 840;
  // 宽屏上最多放大到多少(平板)。电脑上不放大(Fit.isPc)
  static readonly WIDE_SCALE_MAX: number = 1.2;
  // 宽屏时内容区最宽多少(设计稿 vp,再按倍数放大):还是手机版式的页面在宽屏上用它居中限宽,一行字不会被拉得很长。
  // 大屏版式(common/Dash)的页面不用它,内容铺满、由 DashPage 自己限最宽
  static readonly CONTENT_W: number = 720;

  static breakpoint(): string {
    const w: number = Fit.areaW();
    return w >= Fit.BREAK_LG ? 'lg' : (w >= Fit.BREAK_MD ? 'md' : 'sm');
  }

  static isWide(): boolean {
    return Fit.areaW() >= Fit.BREAK_MD;
  }

  // lg 档(平板横屏 / 电脑窗口)。页面里传订阅着的 fitAreaW 进来:窗口变宽、变窄时那一层会重画
  static isLg(w: number): boolean {
    return w >= Fit.BREAK_LG;
  }

  // 这台设备是不是电脑。只有电脑和电脑模拟器的 deviceType 是 2in1
  static isPc(): boolean {
    return deviceInfo.deviceType === '2in1';
  }

  // 应用启动时先按窗口大小估一遍页面可用区域(扣掉状态栏),页面量到实际尺寸后会修正
  static seed(stage: window.WindowStage): void {
    try {
      const win: window.Window = stage.getMainWindowSync();
      const rect: window.Rect = win.getWindowProperties().windowRect;
      const dpi: number = display.getDefaultDisplaySync().densityDPI;
      let top: number = 0;
      try {
        top = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM).topRect.height;
      } catch (e) {
        // 拿不到状态栏高度:按 0 算,页面量到实际尺寸后再修正
      }
      Fit.setArea(rect.width * 160 / dpi, Math.max(0, rect.height - top) * 160 / dpi);
    } catch (e) {
      // 拿不到窗口信息:保持默认
    }
  }

  // 放大倍数:宽高两个方向都要放得下手机版,取小的那个;窗口比手机还小就不放大。
  // 宽屏(≥ 600vp)另算:手机版式已经铺满了,多出来的宽由大屏版式(common/Dash:多栏、数据卡)自己用掉,不再整页放大 ——
  // 电脑上保持紧凑(最多 1),平板最多放大到 WIDE_SCALE_MAX
  static scaleOf(w: number, h: number): number {
    if (!(w > 0) || !(h > 0)) {
      return 1;
    }
    const refH: number = w > h ? Fit.BASE_H_WIDE : Fit.BASE_H;
    let s: number = Math.min(w / Fit.BASE_W, h / refH);
    if (w >= Fit.BREAK_MD) {
      s = Math.min(s, Fit.isPc() ? 1 : Fit.WIDE_SCALE_MAX);
    }
    return s < 1.01 ? 1 : Math.round(s * 1000) / 1000;
  }

  // 电脑(2in1)上把主窗口最大化,界面铺满整屏。module.json5 里的 ohos.ability.window.isMaximize 在从桌面启动时已经够用,
  // 这里再兜一次底(比如从开发工具带着窗口尺寸启动、或系统记住了上次的悬浮窗)。只在电脑上做,而且只在窗口还是悬浮窗时做
  static maximizeOnPc(stage: window.WindowStage): void {
    try {
      if (deviceInfo.deviceType !== '2in1') {
        return;
      }
      const win: window.Window = stage.getMainWindowSync();
      const status: window.WindowStatusType = win.getWindowStatus();
      if (status === window.WindowStatusType.FLOATING || status === window.WindowStatusType.UNDEFINED) {
        win.maximize(window.MaximizePresentation.EXIT_IMMERSIVE).then((): void => {
          hilog.info(0x0000, 'YianFit', 'window maximized on 2in1 (was %{public}d)', status);
        }).catch((e: Error): void => {
          hilog.warn(0x0000, 'YianFit', 'maximize failed: %{public}s', `${e}`);
        });
      }
    } catch (e) {
      // 拿不到窗口(极少数设备):不影响使用
    }
  }

  static scale(): number {
    return Fit.scaleOf(Fit.areaW(), Fit.areaH());
  }

  // "手机上 h 这么高"按倍数放大后的高度:底部弹层按它设高度
  static scaled(h: number): number {
    return Math.round(h * Fit.scale());
  }
}
