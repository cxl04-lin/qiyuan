// 没有药盒照片时显示的"药盒"(2026-12-19 凌晨,用户看了按剂型配的实拍图说:"这个药品的图片还是好难看 能不能是那种药盒那种图片")。
// 这是画出来的通用盒子,**不是实物包装**:白色盒身 + 按剂型配色的色条(片剂蓝 / 胶囊绿 / 丸剂琥珀 / 颗粒橙 / 口服液青 / 喷雾紫 / 其它灰蓝),
// 盒面上印这种药自己的名字(括号里的说明、剂量挪到最下面一行小字),右边一条深色是盒子的侧面。剂型按 MedPics.formOf 认。
// 为什么不用实拍的药盒照片:免费图库里带药盒的照片基本都印着品牌名,不能用(2026-12-19 凌晨在 Pexels 上翻过一轮,
// 候选在 %P%\care-photos\round4\medcand-sheet.jpg)。拍过药盒照片的药照旧用自己的照片(MedPhoto 里 path 优先)。
// 尺寸全按"这块小图的高度 d"等比算;字号用 vp 写死、不跟系统"字体大小"放大(盒子就这么大,字放大会撑破版式)。
// 样稿(网页版,按手机像素比例出的图)在 %P%\medbox\mock.html / mock.png,改比例和配色先在那里看。
import { MedPics } from './MedPics';

// 一种剂型的药盒配色
export class MedTone {
  a: string = '#7C8AA5';       // 色条渐变:浅的一头
  b: string = '#4E5D78';       // 色条渐变:深的一头
  side: string = '#3E4B63';    // 盒子侧面(和色条齐平的那一截)
  dk: string = '#3E4C66';      // 色条里小圆标上的那一横
  tint: string = '#EAEEF5';    // 小图的底色
  label: string = '药品';      // 色条上写的剂型
}

export class MedBoxTone {
  static of(form: string): MedTone {
    const t: MedTone = new MedTone();
    switch (form) {
      case 'pian':
        t.a = '#4F9BFF'; t.b = '#2A66F4'; t.side = '#224FB8'; t.dk = '#2A66F4'; t.tint = '#E4EEFF'; t.label = '片剂';
        break;
      case 'jiaonang':
        t.a = '#1CC793'; t.b = '#079D6B'; t.side = '#068057'; t.dk = '#079D6B'; t.tint = '#D9F5EA'; t.label = '胶囊';
        break;
      case 'wan':
        t.a = '#F7B84B'; t.b = '#DE8A00'; t.side = '#B87100'; t.dk = '#C97800'; t.tint = '#FFF0D6'; t.label = '丸剂';
        break;
      case 'keli':
        t.a = '#FF9466'; t.b = '#EF5A24'; t.side = '#C94A1C'; t.dk = '#D94E1B'; t.tint = '#FFE6DC'; t.label = '颗粒';
        break;
      case 'koufuye':
        t.a = '#2FD1BE'; t.b = '#0E9E96'; t.side = '#0A7F79'; t.dk = '#0A7771'; t.tint = '#D5F4F0'; t.label = '口服液';
        break;
      case 'penwu':
        t.a = '#8F8BFF'; t.b = '#5B54E6'; t.side = '#4842BE'; t.dk = '#4B44D6'; t.tint = '#E5E3FF'; t.label = '喷雾';
        break;
      default:
        break;
    }
    return t;
  }

  // 小图的底色(按药名的剂型)
  static tintOf(name: string): string {
    return MedBoxTone.of(MedPics.formOf(name)).tint;
  }

  // 把药名拆成两段:[盒面上印的名字, 最下面一行小字]。括号里的说明(按医嘱)和剂量(30mg)挪到小字;没有小字时第二段是 ''
  // 例:"盐酸米诺环素胶囊(按医嘱)" → ["盐酸米诺环素胶囊", "按医嘱"];"缬沙坦胶囊 80mg" → ["缬沙坦胶囊", "80mg"];"硝苯地平缓释片" → ["硝苯地平缓释片", ""]
  static split(raw: string): string[] {
    let s: string = raw.trim();
    if (s.length === 0) {
      return ['药品', ''];
    }
    const notes: string[] = [];
    const br: RegExpMatchArray | null = s.match(/[（(][^）)]*[）)]/g);
    if (br !== null) {
      for (let i = 0; i < br.length; i++) {
        const inner: string = (br[i] as string).slice(1, -1).trim();
        if (inner.length > 0) {
          notes.push(inner);
        }
      }
      s = s.replace(/[（(][^）)]*[）)]/g, ' ');
    }
    const dm: RegExpMatchArray | null = s.match(/[0-9]+([.,][0-9]+)?\s*(mg|g|ml|l|μg|ug|iu|u|%)/i);
    if (dm !== null) {
      notes.unshift(dm[0] as string);
      s = s.replace(dm[0] as string, ' ');
    }
    const title: string = s.replace(/\s+/g, ' ').trim();
    if (title.length === 0) {
      return [raw.trim(), ''];
    }
    return [title, notes.join(' · ')];
  }
}

// 药盒本体。d = 这块小图的高度(vp),盒子按它等比缩放;名字印两行,放不下用省略号
@Component
export struct MedBox {
  @Prop name: string = '';
  @Prop sub: string = '';        // 盒面最下面一行小字;'' = 从药名里拆(括号里的说明、剂量)
  @Prop d: number = 40;

  private tone(): MedTone {
    return MedBoxTone.of(MedPics.formOf(this.name));
  }

  // 按比例算长度(vp),最小 1
  private u(k: number): number {
    return Math.max(1, Math.round(this.d * k * 10) / 10);
  }

  // 按比例算字号,写死成 vp
  private fz(k: number): string {
    return `${Math.max(4, Math.round(this.d * k * 10) / 10)}vp`;
  }

  private parts(): string[] {
    return MedBoxTone.split(this.name);
  }

  private subText(): string {
    if (this.sub.length > 0) {
      return this.sub;
    }
    return this.parts()[1];
  }

  // 色条:白色小圆标里一横(药片的形状)+ 剂型名(小图里地方不够时不写)
  @Builder
  band(t: MedTone) {
    Row({ space: this.u(0.028) }) {
      Row() {
        Column()
          .width(this.u(0.066))
          .height(this.u(0.032))
          .borderRadius(999)
          .backgroundColor(t.dk)
      }
      .width(this.u(0.115))
      .height(this.u(0.115))
      .justifyContent(FlexAlign.Center)
      .borderRadius(999)
      .backgroundColor('rgba(255,255,255,0.95)')
      .flexShrink(0)
      if (this.d >= 56) {
        Text(t.label)
          .fontSize(this.fz(0.088))
          .fontWeight(FontWeight.Bold)
          .fontColor('#FFFFFF')
          .maxLines(1)
          .maxFontScale(1)
      }
    }
    .width('100%')
    .height(this.u(0.156))
    .padding({ left: this.u(0.05), right: this.u(0.05) })
    .linearGradient({ angle: 135, colors: [[t.a, 0], [t.b, 1]] })
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Row() {
        // 正面:色条 + 名字 + 小字,上面压一道斜着的高光
        Stack({ alignContent: Alignment.Top }) {
          Column() {
            this.band(this.tone())
            Text(this.parts()[0])
              .layoutWeight(1)
              .width('100%')
              .fontSize(this.fz(this.d < 56 ? 0.115 : 0.14))
              .fontWeight(FontWeight.Bold)
              .fontColor('#17223B')
              .textAlign(TextAlign.Center)
              .align(Alignment.Center)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .maxFontScale(1)
              .padding({ left: this.u(0.04), right: this.u(0.04) })
            if (this.subText().length > 0) {
              Text(this.subText())
                .height(this.u(0.095))
                .fontSize(this.fz(0.08))
                .fontWeight(FontWeight.Medium)
                .fontColor('#76839E')
                .textAlign(TextAlign.Center)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .maxFontScale(1)
            }
          }
          .width(this.u(0.70))
          .height(this.u(0.54))
          Column()
            .width('100%')
            .height('100%')
            .linearGradient({
              angle: 115,
              colors: [['rgba(255,255,255,0)', 0.40], ['rgba(255,255,255,0.5)', 0.47], ['rgba(255,255,255,0)', 0.54]]
            })
            .hitTestBehavior(HitTestMode.None)
        }
        .width(this.u(0.70))
        .height(this.u(0.54))
        .borderRadius(this.u(0.03))
        .clip(true)
        .linearGradient({ angle: 180, colors: [['#FFFFFF', 0], ['#EEF3FA', 1]] })
        .shadow({ radius: this.u(0.14), color: 'rgba(30,60,140,0.22)', offsetY: this.u(0.04) })

        // 盒子的侧面:和色条齐平的那一截是深色,下面是浅灰
        Column() {
          Column()
            .width('100%')
            .height(this.u(0.156))
            .backgroundColor(this.tone().side)
          Column()
            .width('100%')
            .layoutWeight(1)
            .backgroundColor('#D3DCEB')
        }
        .width(this.u(0.07))
        .height(this.u(0.54))
        .borderRadius({ topRight: this.u(0.03), bottomRight: this.u(0.03) })
      }
      .alignItems(VerticalAlign.Top)
    }
    .width('100%')
    .height('100%')
  }
}
