// 亮色版通用 UI:线性图标、"会说话的伙伴"、对话气泡、状态标签
// 图标用 Shape + Path 描边绘制(24×24 视口),颜色由调用方传入,不依赖图片资源和系统字体。
// 列表行、图标块、胶囊按钮、主卡这些新组件在 Kit.ets 里
import { C, fx, gBuddy, shSm } from './Theme';

// 图标路径库:每个图标一组 SVG path 命令字符串
export class Icons {
  static paths(name: string): string[] {
    switch (name) {
      case 'home':
        return ['M3 11.2L12 3.8l9 7.4V20a1.6 1.6 0 0 1-1.6 1.6H4.6A1.6 1.6 0 0 1 3 20Z',
          'M9.2 21.6v-7.2h5.6v7.2'];
      case 'pill':
        return ['M9.5 21L21 9.5A4.6 4.6 0 0 0 14.5 3L3 14.5A4.6 4.6 0 0 0 9.5 21Z', 'M8.75 8.75L15.25 15.25'];
      case 'heart':
        return ['M20.2 5.3a5 5 0 0 0-7.1 0l-1.1 1l-1-1a5 5 0 0 0-7.1 7.1l1 1l7.1 7.2l7.2-7.2l1-1a5 5 0 0 0 0-7.1Z',
          'M4.6 12.2h3.3l1.4-2.6l2.2 5l1.5-2.4h4.4'];
      case 'alert':
        return ['M12 3a9 9 0 1 0 0 18a9 9 0 0 0 0-18Z', 'M12 7.5V13', 'M12 16.6h0.01'];
      case 'sliders':
        return ['M5 21v-7.5', 'M5 9.5V3', 'M12 21v-4.5', 'M12 10.5V3', 'M19 21v-9.5', 'M19 7.5V3',
          'M2 13.5h6', 'M9 10.5h6', 'M16 11.5h6'];
      case 'bell':
        return ['M18 9a6 6 0 1 0-12 0c0 6-2.5 7.5-2.5 7.5H20.5S18 15 18 9Z', 'M13.7 20.2a2 2 0 0 1-3.4 0'];
      case 'chat':
        return ['M21 14.5a2 2 0 0 1-2 2H8l-4.5 4V5a2 2 0 0 1 2-2H19a2 2 0 0 1 2 2Z'];
      case 'spark':
        return ['M11 3l1.9 5.1L18 10l-5.1 1.9L11 17l-1.9-5.1L4 10l5.1-1.9Z',
          'M18.5 15.5l0.9 2.1l2.1 0.9l-2.1 0.9l-0.9 2.1l-0.9-2.1l-2.1-0.9l2.1-0.9Z'];
      case 'phone':
        return ['M22 16.9v3a2 2 0 0 1-2.2 2a19.8 19.8 0 0 1-8.6-3.1a19.5 19.5 0 0 1-6-6A19.8 19.8 0 0 1 2.1 4.2A2 2 0 0 1 4.1 2h3a2 2 0 0 1 2 1.7c0.1 1 0.4 1.9 0.7 2.8a2 2 0 0 1-0.5 2.1L8.1 9.9a16 16 0 0 0 6 6l1.3-1.3a2 2 0 0 1 2.1-0.4c0.9 0.3 1.8 0.6 2.8 0.7a2 2 0 0 1 1.7 2Z'];
      case 'mic':
        return ['M12 2a3 3 0 0 0-3 3v6a3 3 0 0 0 6 0V5a3 3 0 0 0-3-3Z', 'M5 11a7 7 0 0 0 14 0', 'M12 18v4', 'M8 22h8'];
      case 'volume':
        return ['M11 5L6.5 9H3v6h3.5L11 19Z', 'M15.5 8.5a5 5 0 0 1 0 7', 'M18.5 5.5a9 9 0 0 1 0 13'];
      case 'check':
        return ['M20 6.5L9.5 17L4 11.5'];
      case 'right':
        return ['M9.5 5.5L16 12l-6.5 6.5'];
      case 'left':
        return ['M14.5 5.5L8 12l6.5 6.5'];
      case 'down':
        return ['M5.5 9.5L12 16l6.5-6.5'];
      case 'plus':
        return ['M12 5v14', 'M5 12h14'];
      case 'user':
        return ['M12 11.3a3.8 3.8 0 1 0 0-7.6a3.8 3.8 0 0 0 0 7.6Z',
          'M20 21v-1.5a4.5 4.5 0 0 0-4.5-4.5h-7A4.5 4.5 0 0 0 4 19.5V21'];
      case 'warn':
        return ['M10.3 3.9L1.9 18a2 2 0 0 0 1.7 3h16.8a2 2 0 0 0 1.7-3L13.7 3.9a2 2 0 0 0-3.4 0Z',
          'M12 9v4.5', 'M12 17.2h0.01'];
      case 'file':
        return ['M14 2.5V8h5.5', 'M14 2.5H6.5a2 2 0 0 0-2 2v15a2 2 0 0 0 2 2h11a2 2 0 0 0 2-2V8Z',
          'M8.5 12.5h7', 'M8.5 16h7', 'M8.5 9h1.5'];
      case 'share':
        return ['M12 15V3.5', 'M7.5 8L12 3.5L16.5 8', 'M4.5 13.5v6a2 2 0 0 0 2 2h11a2 2 0 0 0 2-2v-6'];
      case 'chart':
        return ['M3 3v17a1 1 0 0 0 1 1h17', 'M8 16v-5', 'M13 16V7', 'M18 16v-8'];
      case 'cam':
        return ['M22 18.5a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h3.2l1.6-2.6a1 1 0 0 1 0.9-0.4h4.6a1 1 0 0 1 0.9 0.4L16.8 6H20a2 2 0 0 1 2 2Z',
          'M12 9a4 4 0 1 0 0 8a4 4 0 0 0 0-8Z'];
      case 'image':
        return ['M3 6.5a2.5 2.5 0 0 1 2.5-2.5h13A2.5 2.5 0 0 1 21 6.5v11a2.5 2.5 0 0 1-2.5 2.5h-13A2.5 2.5 0 0 1 3 17.5Z',
          'M8.5 10.6a1.6 1.6 0 1 0 0-3.2a1.6 1.6 0 0 0 0 3.2Z', 'M21 15.5l-4.8-4.8L5.5 20.5'];
      case 'wind':
        return ['M9.6 4.6A2 2 0 1 1 11 8H2', 'M12.6 19.4A2 2 0 1 0 14 16H2', 'M17.7 7.7A2.5 2.5 0 1 1 19.5 12H2'];
      case 'flame':
        return ['M12 21.5c4.1 0 7-2.7 7-6.6c0-3.1-2-5.3-3.6-7.3c-0.5 1.1-1.3 1.9-2.3 2.4c0.4-2.9-0.9-6-3.4-8.4c0.2 3-1 4.8-2.4 6.6C6 9.7 5 11.3 5 14.9c0 3.9 2.9 6.6 7 6.6Z'];
      case 'drop':
        return ['M12 2.8s6.3 6.7 6.3 11a6.3 6.3 0 0 1-12.6 0c0-4.3 6.3-11 6.3-11Z'];
      case 'shield':
        return ['M12 22s8-3.8 8-10V5.2L12 2L4 5.2V12c0 6.2 8 10 8 10Z', 'M8.8 11.8l2.3 2.3l4.2-4.2'];
      case 'switch':
        return ['M17 2.5L21.5 7L17 11.5', 'M3.5 11V7a2 2 0 0 1 2-2h16', 'M7 21.5L2.5 17L7 12.5',
          'M20.5 13v4a2 2 0 0 1-2 2h-16'];
      case 'send':
        return ['M22 2L11 13', 'M22 2l-7 20l-4-9l-9-4Z'];
      case 'trash':
        return ['M3.5 6.5h17', 'M8 6.5V4a1 1 0 0 1 1-1h6a1 1 0 0 1 1 1v2.5',
          'M5.5 6.5l1 13.5a1.5 1.5 0 0 0 1.5 1.4h8a1.5 1.5 0 0 0 1.5-1.4l1-13.5', 'M10 11v6', 'M14 11v6'];
      case 'clock':
        return ['M12 3a9 9 0 1 0 0 18a9 9 0 0 0 0-18Z', 'M12 7v5.2l3.4 2'];
      case 'x':
        return ['M6 6l12 12', 'M18 6L6 18'];
      case 'keyboard':
        return ['M2 6a2 2 0 0 1 2-2h16a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2Z',
          'M6 9h0.01', 'M10 9h0.01', 'M14 9h0.01', 'M18 9h0.01', 'M6 13h0.01', 'M10 13h0.01',
          'M14 13h0.01', 'M18 13h0.01', 'M8 17h8'];
      // ---- 亮色版新增 ----
      case 'bp':
        return ['M5.2 5.4H12.6A2.6 2.6 0 0 1 15.2 8V14A2.6 2.6 0 0 1 12.6 16.6H5.2A2.6 2.6 0 0 1 2.6 14V8A2.6 2.6 0 0 1 5.2 5.4Z',
          'M6.2 8H11.6A1 1 0 0 1 12.6 9V10.6A1 1 0 0 1 11.6 11.6H6.2A1 1 0 0 1 5.2 10.6V9A1 1 0 0 1 6.2 8Z',
          'M8.6 14.2A1 1 0 1 0 6.6 14.2A1 1 0 1 0 8.6 14.2Z',
          'M15.2 9.4H17.4A2.2 2.2 0 0 1 19.6 11.6V14.8A2.2 2.2 0 0 0 21.8 17'];
      case 'search':
        return ['M11 4A7 7 0 1 0 11 18A7 7 0 1 0 11 4Z', 'M20 20L15.8 15.8'];
      case 'history':
        return ['M3.8 12A8.2 8.2 0 1 0 6.2 6.2', 'M3.8 4.6V8.8H8', 'M12 8V12.4L15 14.2'];
      case 'checkc':
        return ['M12 3.4A8.6 8.6 0 1 0 12 20.6A8.6 8.6 0 1 0 12 3.4Z', 'M8.2 12.2L10.8 14.8L15.8 9.6'];
      case 'refresh':
        return ['M19.2 12A7.2 7.2 0 1 1 17.1 6.9', 'M19.4 4.6V8.8H15.2'];
      case 'info':
        return ['M12 3.4A8.6 8.6 0 1 0 12 20.6A8.6 8.6 0 1 0 12 3.4Z', 'M12 11.2V16.2', 'M12 7.8V7.81'];
      case 'walk':
        return ['M15.5 4.6A2.1 2.1 0 1 0 11.3 4.6A2.1 2.1 0 1 0 15.5 4.6Z',
          'M7 21L10.2 15.8L10.8 12.2L8.2 10.2L12 8.4L14.2 11.4L17.6 12.6', 'M13 13.6L14.6 16.8L15.4 21'];
      case 'users':
        return ['M12.2 8.4A3.2 3.2 0 1 0 5.8 8.4A3.2 3.2 0 1 0 12.2 8.4Z',
          'M3 20C3.5 16.4 6 14.4 9 14.4C12 14.4 14.5 16.4 15 20',
          'M15.4 5.6A3.2 3.2 0 0 1 15.4 11.2', 'M17.6 14.8C19.6 15.5 20.7 17.2 21 20'];
      case 'activity':
        return ['M3 12.4H6.6L8.8 6.4L12.6 17.6L15 10.4L16.4 12.4H21'];
      case 'thermo':
        return ['M10.4 14V5.2A1.6 1.6 0 0 1 13.6 5.2V14A3.8 3.8 0 1 1 10.4 14Z', 'M12 9.6V16.2'];
      case 'watch':
        return ['M9.6 6H14.4A3.2 3.2 0 0 1 17.6 9.2V14.8A3.2 3.2 0 0 1 14.4 18H9.6A3.2 3.2 0 0 1 6.4 14.8V9.2A3.2 3.2 0 0 1 9.6 6Z',
          'M9 6L9.6 3H14.4L15 6', 'M9 18L9.6 21H14.4L15 18'];
      case 'edit':
        return ['M4 20H8.6L19.4 9.2A2.3 2.3 0 0 0 16.2 6L5.4 16.8Z', 'M14.6 7.6L17.8 10.8'];
      case 'moon':
        return ['M20.5 14.2A8.6 8.6 0 1 1 9.8 3.5A6.8 6.8 0 0 0 20.5 14.2Z'];
      case 'wifi':
        return ['M2.5 8.5a14 14 0 0 1 19 0', 'M5.8 12.2a9.2 9.2 0 0 1 12.4 0', 'M9.1 15.9a4.4 4.4 0 0 1 5.8 0', 'M12 19.4h0.01'];
      case 'bt':
        return ['M6.5 7.5l11 9L12 21V3l5.5 4.5-11 9'];
      // ---- 养生 ----
      case 'leaf':
        return ['M20 4C12.5 4 5.5 7.5 5 15.5C4.9 17.8 6.6 20 9 20C16.5 20 20.5 12.5 20 4Z', 'M4 21C7 14.5 11 10.5 16.5 7.5'];
      case 'cup':
        return ['M4 8.5h13v5.5a5 5 0 0 1-5 5H9a5 5 0 0 1-5-5Z', 'M17 9.5h1.6a2.6 2.6 0 0 1 0 5.2H17', 'M7.5 3.5c0 1.2 1 1.3 1 2.5',
          'M11.5 3.5c0 1.2 1 1.3 1 2.5'];
      case 'sun':
        return ['M12 8a4 4 0 1 0 0 8a4 4 0 0 0 0-8Z', 'M12 2v2.4', 'M12 19.6V22', 'M2 12h2.4', 'M19.6 12H22', 'M4.9 4.9l1.7 1.7', 'M17.4 17.4l1.7 1.7',
          'M4.9 19.1l1.7-1.7', 'M17.4 6.6l1.7-1.7'];
      // ---- 视频讲解 ----
      case 'play':
        return ['M8 5.2v13.6a0.8 0.8 0 0 0 1.2 0.7l11-6.8a0.8 0.8 0 0 0 0-1.4l-11-6.8A0.8 0.8 0 0 0 8 5.2Z'];
      case 'pause':
        return ['M8.5 5v14', 'M15.5 5v14'];
      default:
        return [];
    }
  }
}

// 线性图标:Path 命令按 px 解析,且 Shape 下不能包 ForEach(会破坏 viewPort 缩放),所以合并成单条 Path。
// fill 传了颜色就是实心图标(当小插画用),默认只描边
@Component
export struct Ic {
  name: string = '';
  @Prop sz: number = 24;
  @Prop color: ResourceColor = '#17223B';
  @Prop sw: number = 1.8;
  @Prop fill: ResourceColor = '';

  build() {
    Shape() {
      Path()
        .commands(Icons.paths(this.name).join(' '))
        .fill(this.fill !== '' ? this.fill : Color.Transparent)
        .stroke(this.color)
        .strokeWidth(this.getUIContext().px2vp(this.sw))
        .strokeLineCap(LineCapStyle.Round)
        .strokeLineJoin(LineJoinStyle.Round)
    }
    .viewPort({ x: 0, y: 0, width: this.getUIContext().px2vp(24), height: this.getUIContext().px2vp(24) })
    .width(this.sz)
    .height(this.sz)
  }
}

// "会说话的伙伴":渐变圆球 + 表情 + 呼吸光环。mood: happy(日常) / worry(担心)
@Component
export struct Orb {
  @Prop sz: number = 116;
  @Prop mood: string = 'happy';
  @State pulse: boolean = false;

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Circle()
        .width(this.sz + 18)
        .height(this.sz + 18)
        .fill(Color.Transparent)
        .stroke(this.mood === 'happy' ? C.PRIMARY_LT : '#FF9AA6')
        .strokeWidth(2)
        .strokeOpacity(0.3)
        .scale({ x: this.pulse ? 1.1 : 0.92, y: this.pulse ? 1.1 : 0.92 })
        .opacity(this.pulse ? 0 : 0.9)
        .animation({ duration: 2400, iterations: -1, curve: Curve.EaseOut })
      if (this.mood === 'happy') {
        Column()
          .width(this.sz)
          .height(this.sz)
          .borderRadius(this.sz / 2)
          .linearGradient(gBuddy())
          .shadow({ radius: 20, color: 'rgba(60,110,245,0.30)', offsetY: 10 })
      } else {
        Column()
          .width(this.sz)
          .height(this.sz)
          .borderRadius(this.sz / 2)
          .linearGradient({ angle: 135, colors: [['#FFB3A8', 0], ['#FF5D6E', 0.5], ['#E02E31', 1]] })
          .shadow({ radius: 24, color: 'rgba(255,77,79,0.40)' })
      }
      Column({ space: this.sz * 0.05 }) {
        Row({ space: this.sz * 0.2 }) {
          if (this.mood === 'happy') {
            Circle().width(this.sz * 0.09).height(this.sz * 0.09).fill('#17223B')
            Circle().width(this.sz * 0.09).height(this.sz * 0.09).fill('#17223B')
          } else {
            Shape() {
              Path().commands('M1 1L7 7').fill(Color.Transparent).stroke(Color.White).strokeWidth(this.getUIContext().px2vp(2)).strokeLineCap(LineCapStyle.Round)
              Path().commands('M7 1L1 7').fill(Color.Transparent).stroke(Color.White).strokeWidth(this.getUIContext().px2vp(2)).strokeLineCap(LineCapStyle.Round)
            }.viewPort({ x: 0, y: 0, width: this.getUIContext().px2vp(8), height: this.getUIContext().px2vp(8) }).width(this.sz * 0.12).height(this.sz * 0.12)
            Shape() {
              Path().commands('M1 1L7 7').fill(Color.Transparent).stroke(Color.White).strokeWidth(this.getUIContext().px2vp(2)).strokeLineCap(LineCapStyle.Round)
              Path().commands('M7 1L1 7').fill(Color.Transparent).stroke(Color.White).strokeWidth(this.getUIContext().px2vp(2)).strokeLineCap(LineCapStyle.Round)
            }.viewPort({ x: 0, y: 0, width: this.getUIContext().px2vp(8), height: this.getUIContext().px2vp(8) }).width(this.sz * 0.12).height(this.sz * 0.12)
          }
        }.justifyContent(FlexAlign.Center)
        Shape() {
          Path()
            .commands(this.mood === 'happy' ? 'M2 2Q7 8 12 2' : 'M2 6Q7 1 12 6')
            .fill(Color.Transparent)
            .stroke(this.mood === 'happy' ? '#17223B' : Color.White)
            .strokeWidth(this.getUIContext().px2vp(1.8))
            .strokeLineCap(LineCapStyle.Round)
        }
        .viewPort({ x: 0, y: 0, width: this.getUIContext().px2vp(14), height: this.getUIContext().px2vp(9) })
        .width(this.sz * 0.34)
        .height(this.sz * 0.22)
      }
      .offset({ y: this.sz * 0.02 })
    }
    .width(this.sz + 18)
    .height(this.sz + 18)
    .onAppear(() => {
      this.pulse = true;
    })
  }
}

// 对话气泡:伙伴头像 + 内容区(尾随闭包传入内容)。kind = normal / warn / danger
@Component
export struct Bubble {
  @Prop kind: string = 'normal';
  @BuilderParam content: () => void = this.empty;

  @Builder
  empty() {
  }

  build() {
    Row({ space: 10 }) {
      Orb({ sz: fx(36) })
      Column({ space: 8 }) {
        this.content()
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      .padding({ left: 14, right: 14, top: 11, bottom: 11 })
      .borderRadius({ topLeft: 6, topRight: 20, bottomLeft: 20, bottomRight: 20 })
      .backgroundColor(this.kind === 'warn' ? C.ORANGE_TINT : (this.kind === 'danger' ? C.RED_TINT : C.CARD))
      .shadow(shSm())
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }
}

// 状态标签(浅底胶囊):kind = ok / warn / danger / primary / ai / muted。
// 亮色版里列表上的状态改用 Kit 里的 St(一个点加一个词),这个主要留给弹层和二级页
@Component
export struct Tag {
  @Prop text: string = '';
  @Prop kind: string = 'ok';
  @Prop sz: number = 13;

  build() {
    Text(this.text)
      .fontSize(this.sz)
      .fontWeight(FontWeight.Bold)
      .fontColor(this.kind === 'ok' ? C.OK : (this.kind === 'warn' ? C.ORANGE_TX : (this.kind === 'danger' ? C.SOS_TX
        : (this.kind === 'primary' ? C.PRIMARY_DK : (this.kind === 'ai' ? C.AI_TX : C.MUTED)))))
      .backgroundColor(this.kind === 'ok' ? C.OK_TINT : (this.kind === 'warn' ? C.ORANGE_TINT
        : (this.kind === 'danger' ? C.RED_TINT : (this.kind === 'primary' ? C.TINT : (this.kind === 'ai' ? C.AI_T : C.GRAY)))))
      .borderRadius(999)
      .padding({ left: 10, right: 10, top: 5, bottom: 5 })
  }
}
