# 亮色版 UI 落地 —— 施工说明

鸿蒙工程在 `D:\www\com\yian`(ArkTS,entry 模块,源码在 `entry/src/main/ets`)。
这次要把一套已经定稿的「亮色版」页面设计落到真实代码里:**只换布局和样式,逻辑、数据绑定、跳转、弹层一个都不能丢**。

设计稿是一套静态网页,在 `D:\www\com\yian\%P%\ui-bright\`:
- `assets/screens.js`:每个页面的模板(函数名见下面各页说明)
- `assets/theme.css`:设计稿的样式
- `export/sky/<序号>_<页面>.png`:导出的效果图,**用 Read 工具直接看图**,这是最直观的依据

## 一、先读这些(已经写好的底座和范例,照着它们的写法写)

1. `entry/src/main/ets/common/Theme.ets` —— 颜色令牌 `C.*`;`fx(n)` = 只按屏幕放大的尺寸;`sr(老人端, 家人端)` = 按身份取尺寸;
   渐变工厂 `gBrand() / gMed() / gHeart() / gSos() / gSoft()`;阴影工厂 `shCard() / shSm() / shBtn() / shLg() / shNone()`。
2. `entry/src/main/ets/common/Ui.ets` —— 线性图标 `Ic`、伙伴形象 `Orb`、对话气泡 `Bubble`、浅底标签 `Tag`。图标名看 `Icons.paths` 的 case。
3. `entry/src/main/ets/common/Kit.ets` —— 共用组件:`Glow`(页面顶部彩色光晕)、`WhiteCard`(白卡片)、`Tile`(图标块)、
   `St`(状态:一个点加一个词)、`Avatar`、`CircleBtn`(圆钮)、`Pill`(胶囊按钮)、`RowItem`(列表行)、`Sec`(小节标题)、
   `TextLink`(文字链接)、`Spark`(平滑曲线)。
4. 范例页面(已经按设计稿改完、编译通过):`views/ElderHome.ets`、`views/MedView.ets`、`views/HealthView.ets`、
   `views/HelpView.ets`、`views/SettingsView.ets`。**页面骨架、尺寸取值、组件用法都以它们为准。**

## 二、设计规则(和设计稿一致)

- **一屏只有一个实心主按钮**(`Pill` 的 `brand` / `med`)。其余能点的地方都是列表行 `RowItem`、文字链接 `TextLink`、
  或只有一个图标的圆钮 `CircleBtn`。设计稿上没有的按钮不要自己加。
- **颜色只给主卡和主数字**:心率红 `C.HEART`、血压蓝 `C.BP`、用药绿 `C.MED`、呼叫红 `C.SOS`、助手紫 `C.AI`。
  列表里的图标块统一是品牌浅色(`Tile` 默认那样),不要按指标换色。
- **状态用 `St`**(一个点加一个词),不用彩色胶囊;`Tag` 只留给弹层和二级页里实在需要的地方。
- 阴影统一走 `shCard()` 这类中性淡影;页面底色 `C.BG`,卡片纯白、圆角 `fx(24)`。
- 页面骨架统一是:
  ```
  Stack() {
    Glow()
    Scroll() {
      Column({ space: fx(12) 或 fx(14) }) { … }.width('100%').padding({ left: fx(16), right: fx(16), top: fx(10), bottom: fx(6) })
    }.width('100%').height('100%').scrollBar(BarState.Off).align(Alignment.Top)
  }.width('100%').height('100%').backgroundColor(C.BG)
  ```
- 尺寸直接取设计稿上的数:`fx(<设计稿 px>)`。老人端页面用设计稿的老人端尺寸(正文 18、副标题 14、大标题 26、主数字 52–64、
  胶囊按钮高 46);家人端页面用常规尺寸(正文 16、副标题 13、大标题 24、按钮高 42、卡片内边距 14)。
  共用的东西用 `sr(老人端数, 家人端数)`。
- 内容不满一屏、又想把某块压到页面底部时:Scroll 里的 Column 加 `.constraintSize({ minHeight: '100%' })`,中间放一个 `Blank()`
  (见 `MedView.ets`)。

## 三、什么能改、什么不能改

- **保留全部现有功能**:每一个 `Store.xxx()` 调用、`router` 跳转、`AlertDialog`、`Notice.toast`、`@StorageLink` / `@State`、
  定时器、回调、按钮动作都要还在,只是换了位置和样子。
- 设计稿上某一屏没有画、但现有代码里有的功能,**不要删**:把它收成一行安静的列表行(`RowItem` / `TextLink`)或弹层,
  放在合适的位置。
- 「南向传感器」相关的界面和功能都不要:居家环境(明火 / 燃气)状态、一键 / 远程消警、模拟燃气泄漏 / 明火这类演示按钮。
  这是产品方向(去掉南向传感器,没有对应的设备)。**2026-12-16 用户又确认:告警页也不放“燃气泄漏”“明火告警”这两类**,
  助手里也不提“传感器正常”、不做远程消警;被问到时如实说“没有接这类传感器”。告警页只放真实会发生的告警
  (紧急呼救、血压偏高、用药漏服、长时间无活动)。
- 数据要真实:设计稿上有“实时心率”“来自手表”“血压计已连接”“手表在线”这类文案,而代码里目前没有手表 / 血压计的蓝牙接入。
  **不要照抄这些假状态**,用现有真实数据表达(例如“最近心率”“最近一次 · 今天 8:30”),不要写死演示用的“已连接”。
- 只改分给你的文件。**不要改** `Theme.ets` / `Ui.ets` / `Kit.ets` 和别人负责的页面(需要新图标就从 `Icons.paths` 里挑现有的,
  实在没有就在汇报里说明)。

## 四、ArkTS 的硬性限制(编译器会直接报错,写的时候就要避开)

- 所有变量、参数、返回值都要有明确类型;不能用 `any` / `unknown`;不能用解构赋值;对象字面量必须有类型。
- 一元 `+` 不能用来把字符串转数字(用 `Number()` 或 `Math.round()`);`Math.min(...arr)` 这类展开不要用,写循环。
- 自定义组件里的成员**不能和内置属性重名**:方法不要叫 `size` / `height` / `width` / `color` 等(`@Prop height` 也不行,换个名字)。
- 组件名不要叫 `Link`(和 `@Link` 装饰器重名)、`Card`、`Panel` 这类容易撞内置的名字。
- 属性链里不能写 `if`:条件样式用三元表达式;需要“渐变或纯色”时统一用 `.linearGradient()`,纯色就给两端相同的颜色;
  不需要阴影时用 `shNone()`。
- `@BuilderParam xxx: () => void = this.none;` 必须配一个默认的 `@Builder none() {}`。
- 尽量用 `Column().width().height().borderRadius(999).backgroundColor(x)` 画圆点,少用 `Circle().fill()`(会多出兼容性警告)。
- 字符串模板里访问可选字段沿用现有写法:`m.note && m.note.length > 0 ? \` · ${m.note}\` : ''`。

## 五、不要自己编译

多个部分在同时改,编译由最后统一来做(会占用工程目录)。你写完后自己通读一遍文件,确认大括号配对、用到的符号都有 import、
没有残留的旧写法即可。

## 六、汇报

做完后用简短的话说明:改了哪些文件;设计稿上的哪些内容你做了调整或没照搬、为什么;你看到的风险(比如某个功能没地方放)。
