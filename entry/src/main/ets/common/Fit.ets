// 多端适配:平板等大屏上字号、图标按倍数放大(倍数来自 FitScale,字号函数 fs / fx 已经带上),
// 每个页面用 FitFrame 包一层:页面铺满整个屏幕,布局和点击区域都是真实尺寸。
import { C } from './Theme';
import { Fit } from './FitScale';

export { Fit } from './FitScale';

// 页面外框:负责量页面的可用区域,放大倍数变了(旋转/分屏/拖拽窗口)就让页面主体按新倍数重建
@Component
export struct FitFrame {
  // gradient = true 时整屏铺一层品牌蓝渐变(亮端 → 主色 → 深端;页面主体只画了自己那一块,这里补满)。
  // 亮色版的角色页 / 登录页都是浅色底,已经不用这一层;留给以后要做品牌蓝整屏底的页面
  gradient: boolean = false;
  @BuilderParam content: () => void = this.nothing;
  // 放大倍数变了就加一:让页面主体按新的倍数重建一遍
  @State gen: number = 0;
  private appliedW: number = 0;      // 页面主体现在按哪个宽高放大(0 = 还没量过)
  private appliedH: number = 0;
  private pendingW: number = 0;      // 最新量到的宽高
  private pendingH: number = 0;
  private pendingTimer: number = -1; // 尺寸不再变化后重建的定时器

  @Builder
  nothing() {
  }

  aboutToDisappear(): void {
    if (this.pendingTimer >= 0) {
      clearTimeout(this.pendingTimer);
      this.pendingTimer = -1;
    }
  }

  // 按最新量到的尺寸重建页面主体
  private rebuildNow(): void {
    this.pendingTimer = -1;
    const w: number = this.pendingW;
    const h: number = this.pendingH;
    if (Fit.scaleOf(w, h) === Fit.scaleOf(this.appliedW, this.appliedH)) {
      return;
    }
    this.appliedW = w;
    this.appliedH = h;
    Fit.setArea(w, h);
    this.gen = this.gen + 1;
  }

  // 电脑上拖拽窗口、平板分屏调整时尺寸会连续变化:等它停稳(200 毫秒不再变)再重建一次,
  // 不然每一帧都把整页拆了重画,拖起来会卡
  private rebuildWhenSettled(): void {
    if (this.pendingTimer >= 0) {
      return;
    }
    this.pendingTimer = setTimeout((): void => {
      this.rebuildNow();
    }, 200);
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      if (this.gradient) {
        Column().width('100%').height('100%')
          .linearGradient({ angle: 160, colors: [[C.PRIMARY_LT, 0], [C.PRIMARY, 0.5], [C.PRIMARY_DK, 1]] })
      }
      if (this.gen % 2 === 0) {
        this.content()
      } else {
        this.content()
      }
    }
    .width('100%')
    .height('100%')
    .onAreaChange((_old: Area, now: Area): void => {
      // 量到这个页面实际能用的区域,窗口大小一变(旋转/分屏/拖拽窗口)会再量
      const w: number = Number(now.width);
      const h: number = Number(now.height);
      if (!(w > 0) || !(h > 0)) {
        return;
      }
      this.pendingW = w;
      this.pendingH = h;
      // 页面可用区域先记下来(断点靠它:宽窄屏切换、分屏拖动时导航栏跟着换位置,不一定要等重建)
      Fit.setArea(w, h);
      if (this.appliedW <= 0) {
        // 第一次量到:马上按它放大(应用启动时按窗口估的那一下可能差一点)
        const before: number = Fit.scale();
        this.appliedW = w;
        this.appliedH = h;
        Fit.setArea(w, h);
        if (Fit.scale() !== before) {
          this.gen = this.gen + 1;
        }
        return;
      }
      // 倍数几乎没变(只差一点点尺寸)就不用重建
      if (Math.abs(Fit.scaleOf(w, h) - Fit.scaleOf(this.appliedW, this.appliedH)) < 0.02) {
        return;
      }
      this.rebuildWhenSettled();
    })
  }
}
