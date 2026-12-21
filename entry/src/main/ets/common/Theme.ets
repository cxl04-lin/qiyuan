// 全局主题:配色 + 适老字号体系(老人模式整体放大,家人模式常规)
// 2026-12-20 晚换成"雾光"材质(design-preview 里的 E5):薄荷主色 #12A88E + 米白底 #FAF7F2 +
// 半透明的磨砂白卡(配 1px 白高光边和很淡的绿影),页面顶上两团柔光(薄荷 / 蜜桃)。
// 卡片本身带透明度,压在柔光上会透出来,所以底色、光晕、阴影三样要一起看,别只改一样。
// 指标色(心率红 / 血压蓝 / 体温橙 / 用药绿 / 助手紫 / 求助红)只用在主卡、主数字和主按钮上;
// 列表里的图标块统一用品牌浅色,一屏里不会五颜六色。
// 配色的数值只在资源里出现一次,深浅两套:
//   resources/base/element/color.json —— 浅色
//   resources/dark/element/color.json  —— 深色
// 这里只给每个颜色起名字。在"我的 → 外观"里切深色 / 浅色(见 common/Appearance),页面里用到的地方由系统整套换掉。
// 用法注意:C 里取出来的不是字符串,是颜色资源($r)—— 只能直接交给组件的颜色属性(字体 / 背景 / 描边 / 渐变色 / 阴影色),
// 不能拼字符串、不能用 .length 判空、不能存进 string 类型的变量。
import { Fit } from './FitScale';
export class C {
  static get PRIMARY(): Resource { return $r('app.color.primary'); }          // 主色 薄荷(按钮/选中/图表主线)
  static get PRIMARY_LT(): Resource { return $r('app.color.primary_lt'); }    // 浅一档的薄荷(渐变的亮端)
  static get PRIMARY_DK(): Resource { return $r('app.color.primary_dk'); }    // 深一档的薄荷(主色文字;深色模式里是浅薄荷字)
  static get ACCENT(): Resource { return $r('app.color.accent'); }            // 次级强调(演示按钮/关注级操作)
  static get DANGER(): Resource { return $r('app.color.danger'); }            // 紧急(求助红)
  static get DANGER_DK(): Resource { return $r('app.color.danger_dk'); }      // 求助红渐变的深端
  static get TEXT(): Resource { return $r('app.color.text'); }
  static get MUTED(): Resource { return $r('app.color.muted'); }
  static get BG(): Resource { return $r('app.color.bg'); }
  static get CARD(): Resource { return $r('app.color.card'); }
  // "浮起的白色面":分段选择里选中的那一块、白底圆钮。深色模式里换成比卡片略亮的一层
  static get RAISED(): Resource { return $r('app.color.raised'); }
  static get TINT(): Resource { return $r('app.color.tint'); }                // 主色浅底
  static get TINT_LINE(): Resource { return $r('app.color.tint_line'); }      // 浅底描边
  static get LINE(): Resource { return $r('app.color.line'); }
  // 磨砂玻璃卡上沿那道 1px 高光边:亮色模式下是"更白一点的描边",深色模式下是很淡的白线
  static get GLASS_LINE(): Resource { return $r('app.color.glass_line'); }
  // 底部页签栏的底:比卡片更不透(内容会从底下滚过去,72% 的白会看到字影),但要留一点透出的感觉
  static get BAR(): Resource { return $r('app.color.bar'); }
  static get ORANGE_TINT(): Resource { return $r('app.color.orange_tint'); }  // 需要留意:浅底
  static get RED_TINT(): Resource { return $r('app.color.red_tint'); }        // 紧急:浅底
  static get ORANGE_TX(): Resource { return $r('app.color.orange_tx'); }      // 需要留意:文字
  static get WARN_BAR(): Resource { return $r('app.color.warn_bar'); }        // 图表里"偏高"的柱子/标记
  static get OK(): Resource { return $r('app.color.ok'); }                    // 正常
  static get OK_TINT(): Resource { return $r('app.color.ok_tint'); }
  // 字和图标压在彩色底(品牌蓝渐变 / 求助红渐变)上的颜色:两种模式都是纯白,所以是写死的字符串
  static readonly WHITE: string = '#FFFFFF';
  // 中性的灰:头像底、没选中状态的点
  static get GRAY(): Resource { return $r('app.color.gray'); }
  static get AVATAR_BG(): Resource { return $r('app.color.avatar_bg'); }
  static get DOT_OFF(): Resource { return $r('app.color.dot_off'); }
  static get CHEV(): Resource { return $r('app.color.chev'); }                // 列表行右边的箭头
  static get BAR_BG(): Resource { return $r('app.color.bar_bg'); }            // 柱状图里"正常"的柱子
  // 指标色:颜色 / 浅底 -T / 深字 -TX(深色模式里浅底变暗、文字变亮)
  static get HEART(): Resource { return $r('app.color.heart'); }
  static get HEART_T(): Resource { return $r('app.color.heart_t'); }
  static get HEART_TX(): Resource { return $r('app.color.heart_tx'); }
  static get BP(): Resource { return $r('app.color.bp'); }
  static get BP_T(): Resource { return $r('app.color.bp_t'); }
  static get BP_TX(): Resource { return $r('app.color.bp_tx'); }
  static get TEMP(): Resource { return $r('app.color.temp'); }
  static get TEMP_T(): Resource { return $r('app.color.temp_t'); }
  static get TEMP_TX(): Resource { return $r('app.color.temp_tx'); }
  static get MED(): Resource { return $r('app.color.med'); }
  static get MED_T(): Resource { return $r('app.color.med_t'); }
  static get MED_TX(): Resource { return $r('app.color.med_tx'); }
  static get AI(): Resource { return $r('app.color.ai'); }
  static get AI_T(): Resource { return $r('app.color.ai_t'); }
  static get AI_TX(): Resource { return $r('app.color.ai_tx'); }
  static get SOS(): Resource { return $r('app.color.sos'); }
  static get SOS_T(): Resource { return $r('app.color.sos_t'); }
  static get SOS_TX(): Resource { return $r('app.color.sos_tx'); }
  // 养生:青绿色(和用药的绿、品牌蓝都分得开)。养生主卡、养生页签、茶饮列表的图标块用它
  static get CARE(): Resource { return $r('app.color.care'); }
  static get CARE_T(): Resource { return $r('app.color.care_t'); }
  static get CARE_TX(): Resource { return $r('app.color.care_tx'); }
}

// 老人模式字号统一放大 1.28 倍(对应设计:正文26-28fp/标题30fp),家人模式常规;
// 平板等大屏上再按屏幕放大(Fit),用 fs 取尺寸的图标、间距也一起变大。手机上倍数是 1
export function fs(base: number): number {
  const role: string = (AppStorage.get('role') as string) ?? 'elder';
  return Math.round(base * (role === 'elder' ? 1.28 : 1.0) * Fit.scale());
}

// 只按屏幕放大的字号 / 行高(不走适老放大):用在角色页、登录页这类不分角色、尺寸写死的地方
export function fx(base: number): number {
  return Math.round(base * Fit.scale());
}

// 老人端 / 家人端各给一个尺寸(都是手机版设计稿上的 vp 数),按当前身份取一个,再按屏幕放大。
// 亮色版的页面用这个:老人端直接写设计稿上偏大的数,家人端写常规的数
export function sr(elder: number, family: number): number {
  const role: string = (AppStorage.get('role') as string) ?? 'elder';
  return fx(role === 'elder' ? elder : family);
}

// 通用卡片圆角/内边距(雾光:主卡 26 的大圆角,按钮是胶囊)
export class Dim {
  static readonly CARD_R: number = 26;
  static readonly BTN_R: number = 999;
  static readonly PAGE_PAD: number = 16;
  static readonly CARD_PAD: number = 16;
}

// ---------------- 渐变(角度 135°:左上亮、右下深) ----------------
// 品牌色 / 用药绿 / 心率红 / 求助红这几组渐变两种模式通用(饱和色压在深色底上照样好看)
// 品牌 = 薄荷渐变:亮端偏青、深端偏墨绿,压在米白底上有"雾里透光"的味道
export function gBrand(): LinearGradientOptions {
  return { angle: 135, colors: [['#3FCFB0', 0], ['#0B8C74', 1]] };
}

// 用药绿(和品牌同一个薄荷家族,只是深一档:该吃药的那顿、打卡按钮用它)
export function gMed(): LinearGradientOptions {
  return { angle: 135, colors: [['#22BF9E', 0], ['#068069', 1]] };
}

export function gHeart(): LinearGradientOptions {
  return { angle: 135, colors: [['#FF7E93', 0], ['#FF4A72', 1]] };
}

export function gSos(): LinearGradientOptions {
  return { angle: 135, colors: [['#FF6E5F', 0], ['#F4302F', 1]] };
}

// 养生主卡的青绿渐变(亮端 → 主色 → 深端),两种模式通用
export function gCare(): LinearGradientOptions {
  return { angle: 135, colors: [['#3DD6C8', 0], ['#0E9E96', 0.6], ['#0A7F78', 1]] };
}

// 品牌色很淡的渐变底(个人资料卡这类"浅色卡"):颜色跟着深浅模式走
export function gSoft(): LinearGradientOptions {
  return { angle: 135, colors: [[$r('app.color.soft_a'), 0], [$r('app.color.soft_b'), 1]] };
}

// 伙伴形象的渐变(薄荷:和品牌色同一个调子)
export function gBuddy(): LinearGradientOptions {
  return { angle: 135, colors: [['#BFF3E6', 0], ['#4FD3B4', 0.55], ['#12A88E', 1]] };
}

// ---------------- 阴影:统一是很淡的绿影,不跟着颜色发彩光 ----------------
// 深色底上阴影看不出来,还容易发灰:深色模式里这几种影是全透明的(见资源里的 shadow_*)
export function shCard(): ShadowOptions {
  return { radius: fx(22), color: $r('app.color.shadow_card'), offsetY: fx(8) };
}

export function shSm(): ShadowOptions {
  return { radius: fx(10), color: $r('app.color.shadow_sm'), offsetY: fx(3) };
}

export function shBtn(): ShadowOptions {
  return { radius: fx(16), color: $r('app.color.shadow_btn'), offsetY: fx(6) };
}

// 主卡(心率卡 / 呼叫卡)的大一点的影
export function shLg(): ShadowOptions {
  return { radius: fx(30), color: $r('app.color.shadow_lg'), offsetY: fx(14) };
}

// 看不见的影:不需要影子的按钮用它,属性链就能写在一起
export function shNone(): ShadowOptions {
  return { radius: 0, color: 'rgba(0,0,0,0)', offsetY: 0 };
}
