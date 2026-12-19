// 外观:跟随系统 / 浅色 / 深色,随时切换(设置 → 外观)
// 颜色都写在资源里(base 是浅色,dark 目录是深色,见 resources/dark/element/color.json),
// 这里只做两件事:
//   1. 把选定的模式交给系统(applicationContext.setColorMode),页面里用 $r 取的颜色会整套换掉;
//   2. 窗口底色和状态栏文字颜色跟着改 —— 状态栏那一条不归页面管,系统是深色、App 手动选了浅色时,
//      它还是黑的,顶上会多出一条黑边。跟随系统时按系统当下的深浅来,系统切换时再跟着改。
import { AbilityConstant, common, Configuration, ConfigurationConstant } from '@kit.AbilityKit';
import EnvironmentCallback from '@ohos.app.ability.EnvironmentCallback';
import { window } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { UserPrefs } from './UserPrefs';

const DOMAIN: number = 0x0000;
const TAG: string = 'YianAppearance';

// 和资源里的 bg / text 是同一组值(这里要的是字符串,资源取不出来当字符串用)
const BG_LIGHT: string = '#F3F7FF';
const BG_DARK: string = '#0E1424';
const TX_LIGHT: string = '#17223B';
const TX_DARK: string = '#FFFFFF';

export class Appearance {
  private static ctx: common.UIAbilityContext | null = null;
  private static watching: boolean = false;

  static setContext(ctx: common.UIAbilityContext): void {
    Appearance.ctx = ctx;
    Appearance.watchSystem();
  }

  static current(): number {
    return UserPrefs.colorMode();
  }

  static label(mode: number): string {
    if (mode === UserPrefs.COLOR_DARK) {
      return '深色';
    }
    return mode === UserPrefs.COLOR_LIGHT ? '浅色' : '跟随系统';
  }

  // 用户点了某一档:记下来(下次启动还是它),并立刻换
  static set(mode: number): void {
    UserPrefs.setColorMode(mode);
    Appearance.apply();
  }

  // 把设置里的模式交给系统。启动时(页面加载前、加载完各一次)和切换时调用
  static apply(): void {
    const ctx: common.Context | null = Appearance.ctx;
    if (ctx === null) {
      return;
    }
    const mode: number = UserPrefs.colorMode();
    let target: ConfigurationConstant.ColorMode = ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET;
    if (mode === UserPrefs.COLOR_DARK) {
      target = ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    } else if (mode === UserPrefs.COLOR_LIGHT) {
      target = ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT;
    }
    try {
      ctx.getApplicationContext().setColorMode(target);
      hilog.info(DOMAIN, TAG, 'color mode %{public}d', mode);
    } catch (e) {
      const err = e as BusinessError;
      hilog.warn(DOMAIN, TAG, 'setColorMode failed, code=%{public}d %{public}s', err.code, err.message);
    }
    Appearance.applyBar();
  }

  // 现在实际该用哪一套:手动选了就按选的,跟随系统就看系统此刻的深浅
  private static darkNow(): boolean {
    const mode: number = UserPrefs.colorMode();
    if (mode === UserPrefs.COLOR_DARK) {
      return true;
    }
    if (mode === UserPrefs.COLOR_LIGHT) {
      return false;
    }
    const ctx: common.UIAbilityContext | null = Appearance.ctx;
    if (ctx === null) {
      return false;
    }
    try {
      return ctx.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    } catch (e) {
      return false;
    }
  }

  // 窗口底色(状态栏那一条就露出它)和状态栏上的字 / 图标颜色。页面没出来之前主窗口还不存在,失败不要紧
  static applyBar(): void {
    const ctx: common.UIAbilityContext | null = Appearance.ctx;
    if (ctx === null) {
      return;
    }
    const dark: boolean = Appearance.darkNow();
    try {
      window.getLastWindow(ctx).then(async (win: window.Window): Promise<void> => {
        await win.setWindowBackgroundColor(dark ? BG_DARK : BG_LIGHT);
        const bar: window.SystemBarProperties = {
          statusBarContentColor: dark ? TX_DARK : TX_LIGHT
        };
        await win.setWindowSystemBarProperties(bar);
      }).catch((e: BusinessError): void => {
        hilog.info(DOMAIN, TAG, 'bar color skipped, code=%{public}d', e.code);
      });
    } catch (e) {
      // 页面还没加载完等:下次 apply 再改
    }
  }

  private static watchSystem(): void {
    if (Appearance.watching) {
      return;
    }
    Appearance.watching = true;
    const ctx: common.UIAbilityContext | null = Appearance.ctx;
    if (ctx === null) {
      return;
    }
    // 跟随系统时听系统的深浅变化(页面里的颜色资源由系统自动换;窗口底色和状态栏文字颜色要在这里再改一次)
    const watch: EnvironmentCallback = {
      onConfigurationUpdated: (config: Configuration): void => {
        if (UserPrefs.colorMode() === UserPrefs.COLOR_FOLLOW) {
          Appearance.applyBar();
        }
      },
      onMemoryLevel: (level: AbilityConstant.MemoryLevel): void => {
      }
    };
    try {
      ctx.getApplicationContext().on('environment', watch);
    } catch (e) {
      const err = e as BusinessError;
      hilog.warn(DOMAIN, TAG, 'watch environment failed, code=%{public}d', err.code);
    }
  }
}
