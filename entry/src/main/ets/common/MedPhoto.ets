// 药盒照片:用药页每行药名前面、首页吃药卡上、添加页顶上显示的都是这里解出来的小图。
//   · BoxPhoto.usable(path): 这张照片在这台手机上还在不在。药品名单会同步到另一台手机,照片文件不会跟过去
//     (两台手机之间的中转站单个包最大 64KB,塞不进照片),所以另一台上显示的是药丸图标
//   · BoxPhoto.decode(path, longSide): 用系统的图片库把沙箱里的照片解成一张长边不超过 longSide 像素的小图
//   · MedPhoto: 一块圆角小图。有照片显示照片;没有(或解不开)就显示"药盒照"(MedPics 里按药名定的那一张),药名印在盒面上
// 为什么要自己解:系统的 Image 组件直接给它沙箱路径(“/data/storage/el2/base/haps/…/x.jpg”),在这台 Mate 60 Pro
// (API 26)上什么都不显示,也不报错(2026-12-18 真机上看到的:用药页的小图块是空的)。认字那一步(OnDeviceDrugAI /
// BoxOcr.readText)一直是用图片库把同一个文件解开的,能行,所以显示也走同一条路。
import { image } from '@kit.ImageKit';
import { fileIo } from '@kit.CoreFileKit';
import { C } from './Theme';
import { MedPics } from './MedPics';

export class BoxPhoto {
  // 相机拍的那一张的来源名(ImportedPhoto.sourceName)
  static readonly CAMERA: string = 'camera.jpg';

  static usable(path: string): boolean {
    if (path === undefined || path.length === 0) {
      return false;
    }
    try {
      return fileIo.accessSync(path);
    } catch (e) {
      // 文件不在了(或读不到):当作没有照片
      return false;
    }
  }

  // 删掉一个不再需要的照片文件(删不掉就算了)
  static drop(path: string): void {
    if (path === undefined || path.length === 0) {
      return;
    }
    try {
      fileIo.unlinkSync(path);
    } catch (e) {
      // 已经不在了
    }
  }

  // 把沙箱里的照片解成一张小图(长边最多 longSide 像素,按拍摄方向转正)。失败返回 null
  static async decode(path: string, longSide: number): Promise<image.PixelMap | null> {
    let src: image.ImageSource | null = null;
    try {
      src = image.createImageSource(path);
      const info: image.ImageInfo = await src.getImageInfo();
      const w: number = info.size.width;
      const h: number = info.size.height;
      const k: number = Math.min(1, longSide / Math.max(w, h));
      const opts: image.DecodingOptions = {
        desiredSize: { width: Math.max(1, Math.round(w * k)), height: Math.max(1, Math.round(h * k)) },
        desiredPixelFormat: image.PixelMapFormat.RGBA_8888,
        rotate: BoxPhoto.degreesOf(src)
      };
      return await src.createPixelMap(opts);
    } catch (e) {
      return null;
    } finally {
      if (src !== null) {
        try {
          src.release();
        } catch (e) {
          // 忽略释放异常
        }
      }
    }
  }

  // 照片拍摄时拿的方向(EXIF 里的 Orientation)。这台手机的相机拍出来都是转正的('1');相册里别处来的照片可能带着
  // ('6' = 要顺时针转 90 度才是正的),解出来的是原始像素,得在这里转
  private static degreesOf(src: image.ImageSource): number {
    let v: string = '';
    try {
      v = src.getImagePropertySync(image.PropertyKey.ORIENTATION);
    } catch (e) {
      return 0;
    }
    if (v === '3') {
      return 180;
    }
    if (v === '6' || v === '5') {
      return 90;
    }
    if (v === '8' || v === '7') {
      return 270;
    }
    return 0;
  }
}

// 一块药盒小图。path 是照片在本机的文件路径;没有、或者解不开,就显示"药盒照"(MedPics:同一种药固定一张,名单里各不相同),
// 并把药名印在盒面留白的那一块上(下面的 shotBox)。完整的来龙去脉见 common/MedPics 文件头。
// (2026-12-18 以前没照片时这里是一个药丸图标;之后换过散装药片实拍图 → 画出来的药盒 MedBox(文件已挪到 backup)→ 样机药盒实拍 →
//  现在的真药盒照片 + 印上药名,每一版都是用户看了说不好看之后改的)
// d = 高度(vp);fill = false 时是一块 d×d 的方块,fill = true 时宽度撑满、高度是 d(添加页顶上那一条,只在有照片时用)
@Component
export struct MedPhoto {
  @Prop @Watch('onPath') path: string = '';
  @Prop name: string = '';                  // 这种药的名字(按剂型挑默认的示意图用)
  @Prop pick: number = -1;                  // 同一页里同剂型的药各用一张时,这种药排在第几张(-1 = 只按药名定;见 MedPics.pickOf)
  @Prop d: number = 40;
  @Prop fill: boolean = false;
  @Prop round: boolean = false;             // true = 圆形(和用药页的打卡圆圈一样)
  @Prop radius: number = -1;                // 圆角(vp);-1 = 自己定(圆 / 圆角方块)
  @Prop ringColor: ResourceColor = '';      // 外圈描边的颜色('' = 不描)
  @Prop ringWidth: number = 0;
  // 解出来的小图。系统 Image 直接给沙箱路径不出图,所以自己解(见文件头)
  @State pm: image.PixelMap | null = null;
  @State iw: number = 0;                  // 这块小图量到的宽高(vp):药盒照是正方形的,药名那一块要按它换算位置
  @State ih: number = 0;
  @State failed: boolean = true;
  private job: number = 0;                  // 每次重新解码加一;回来时对不上,说明这已经是过期的那一次

  aboutToAppear(): void {
    this.load();
  }

  aboutToDisappear(): void {
    this.job++;
    this.releasePm();
  }

  private onPath(): void {
    this.load();
  }

  private releasePm(): void {
    const old: image.PixelMap | null = this.pm;
    this.pm = null;
    if (old !== null) {
      try {
        old.release();
      } catch (e) {
        // 忽略释放异常
      }
    }
  }

  private async load(): Promise<void> {
    this.job++;
    const my: number = this.job;
    const p: string = this.path;
    this.releasePm();
    this.failed = true;
    if (!BoxPhoto.usable(p)) {
      return;
    }
    // 小方块解到长边 400 就够清楚(占内存不到半兆);添加页顶上那一条很宽,解到 1280
    const pm: image.PixelMap | null = await BoxPhoto.decode(p, this.fill ? 1280 : 400);
    if (pm === null) {
      return;
    }
    if (my !== this.job) {
      // 等解码的时候换了照片、或者这一块已经不在页面上了:这份结果不要了
      try {
        pm.release();
      } catch (e) {
        // 忽略释放异常
      }
      return;
    }
    this.pm = pm;
    this.failed = false;
  }

  private r(): number {
    if (this.radius >= 0) {
      return this.radius;
    }
    return this.round ? 999 : this.d * 0.34;
  }

  // 用哪一张药盒照(MedPics.SHOTS 的序号):外面按名单排好了就用排好的,否则按药名算
  private k(): number {
    return MedPics.shotAt(this.name, this.pick);
  }

  // 印在盒面上的药名:去掉括号里的备注("…(按医嘱)"、剂量),压成一行
  private label(): string {
    return this.name.replace(/[（(][^）)]*[）)]/g, '').replace(/\s+/g, ' ').trim();
  }

  // 药名那一块在图里的位置(左、上、宽、高,都是整张图的 0 ~ 1)
  private lab(): number[] {
    return MedPics.labelAt(this.k());
  }

  // 药名那一块在这块小图里的宽和高(vp)。药盒照是正方形的,按 Cover 的办法铺:边长取小图的长边,居中、多出来的裁掉
  private labSize(): number[] {
    const s: number = Math.max(this.iw > 0 ? this.iw : this.d, this.ih > 0 ? this.ih : this.d);
    const l: number[] = this.lab();
    return [(l[2] - l[0]) * s, (l[3] - l[1]) * s];
  }

  // 字号的上限 / 下限(vp,不跟系统字号走):最大就是留白那么高,放不下就折成两行、再缩字号(见 shotBox 里的说明)
  private fMax(): string {
    return `${Math.max(6, Math.round(this.labSize()[1] * 10) / 10)}vp`;
  }

  private fMin(): string {
    return `${Math.max(3, Math.round(this.labSize()[1] * 0.22 * 10) / 10)}vp`;
  }

  // 药盒照:真药盒的底 + 印上去的药名。整块裁成小图自己的圆角
  @Builder
  shotBox() {
    Stack() {
      Image(MedPics.SHOTS[this.k()])
        .width('100%')
        .height('100%')
        .objectFit(ImageFit.Cover)
        .draggable(false)
      if (this.label().length > 0) {
        Column() {
          Text(this.label())
            .width('100%')
            .height('100%')
            .fontSize(this.fMax())
            .maxFontSize(this.fMax())
            .minFontSize(this.fMin())
            .maxLines(2)
            // 先把行数用满(最多两行)再缩字号:长名字折成两行、字才大;MIN_FONT_SIZE_FIRST 会缩成一行小字
            .heightAdaptivePolicy(TextHeightAdaptivePolicy.MAX_LINES_FIRST)
            .fontWeight(FontWeight.Bold)
            .fontColor('#1B1D22')
            .textAlign(TextAlign.Center)
            .align(Alignment.Center)
        }
        .width(this.labSize()[0])
        .height(this.labSize()[1])
        .position(this.labPos())
        .justifyContent(FlexAlign.Center)
        .hitTestBehavior(HitTestMode.None)
      }
    }
    .width('100%')
    .height('100%')
    .borderRadius(this.r())
    .clip(true)
    .onAreaChange((_old: Area, now: Area): void => {
      const w: number = Number(now.width);
      const h: number = Number(now.height);
      if (w > 0 && (w !== this.iw || h !== this.ih)) {
        this.iw = w;
        this.ih = h;
      }
    })
  }

  // 药名那一块的左上角在这块小图里的位置(vp)
  private labPos(): Position {
    const w: number = this.iw > 0 ? this.iw : this.d;
    const h: number = this.ih > 0 ? this.ih : this.d;
    const s: number = Math.max(w, h);
    const l: number[] = this.lab();
    const p: Position = { x: (w - s) / 2 + l[0] * s, y: (h - s) / 2 + l[1] * s };
    return p;
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .borderRadius(this.r())
        .backgroundColor(C.MED_T)
      if (this.pm !== null) {
        Image(this.pm)
          .width('100%')
          .height('100%')
          .borderRadius(this.r())
          .objectFit(ImageFit.Cover)
          .draggable(false)
      } else if (!BoxPhoto.usable(this.path)) {
        // 这台手机上没有这种药的照片(没拍过,或者名单是从另一台手机同步过来的):显示药盒照,药名印在盒面上(见文件头的说明)
        this.shotBox()
      }
      if (this.ringWidth > 0 && this.ringColor !== '') {
        Column()
          .width('100%')
          .height('100%')
          .borderRadius(this.r())
          .border({ width: this.ringWidth, color: this.ringColor })
      }
    }
    .width(this.fill ? '100%' : this.d)
    .height(this.d)
  }
}
