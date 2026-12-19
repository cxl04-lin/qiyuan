// 药盒照片:用药页每行药名前面、首页吃药卡上、添加页顶上显示的都是这里解出来的小图。
//   · BoxPhoto.usable(path): 这张照片在这台手机上还在不在。药品名单会同步到另一台手机,照片文件不会跟过去
//     (两台手机之间的中转站单个包最大 64KB,塞不进照片),所以另一台上显示的是药丸图标
//   · BoxPhoto.decode(path, longSide): 用系统的图片库把沙箱里的照片解成一张长边不超过 longSide 像素的小图
//   · MedPhoto: 一块圆角小图。有照片显示照片;没有(或解不开)就显示画出来的通用药盒(MedBox)
// 为什么要自己解:系统的 Image 组件直接给它沙箱路径(“/data/storage/el2/base/haps/…/x.jpg”),在这台 Mate 60 Pro
// (API 26)上什么都不显示,也不报错(2026-12-18 真机上看到的:用药页的小图块是空的)。认字那一步(OnDeviceDrugAI /
// BoxOcr.readText)一直是用图片库把同一个文件解开的,能行,所以显示也走同一条路。
import { image } from '@kit.ImageKit';
import { fileIo } from '@kit.CoreFileKit';
import { C } from './Theme';
import { MedPics } from './MedPics';
import { MedBox, MedBoxTone } from './MedBox';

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

// 一块药盒小图。path 是照片在本机的文件路径;没有、或者解不开,就显示画出来的通用药盒(MedBox:按剂型配色,盒面上印这种药的名字)。
// (2026-12-18 用户要求:"药品图片可以用真实的吗 就不是要我拍了才显示 而是他本来就有"——以前没照片时这里是一个药丸图标;
//  先换成按剂型的实拍图,2026-12-19 凌晨用户又说"这个药品的图片还是好难看 能不能是那种药盒那种图片"——实拍的药盒都印着品牌名,
//  免费图库里没有能用的,所以改成画的药盒。MedPics 里那批按剂型的实拍图和 pickOf 的分配逻辑都留着没删,想换回去把 MedBox 那一行换回
//  Image(this.pick >= 0 ? MedPics.picAt(this.name, this.pick) : MedPics.picOf(this.name)) 即可)
// (2026-12-18 用户要求:"药品图片可以用真实的吗 就是不是要我拍了才显示 而是他本来就有"——以前没照片时这里是一个药丸图标)
// d = 高度(vp);fill = false 时是一块 d×d 的方块,fill = true 时宽度撑满、高度是 d(添加页顶上那一条)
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

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .borderRadius(this.r())
        .backgroundColor(this.pm !== null ? C.MED_T : MedBoxTone.tintOf(this.name))
      if (this.pm !== null) {
        Image(this.pm)
          .width('100%')
          .height('100%')
          .borderRadius(this.r())
          .objectFit(ImageFit.Cover)
          .draggable(false)
      } else if (!BoxPhoto.usable(this.path)) {
        // 这台手机上没有这种药的照片(没拍过,或者名单是从另一台手机同步过来的):显示画出来的药盒(见文件头的说明)
        MedBox({ name: this.name, d: this.d })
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
