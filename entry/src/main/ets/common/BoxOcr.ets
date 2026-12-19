// 拍药盒照片 + 本机文字识别(照片不出手机,不联网):
//   · takePhoto(ctx): 拉起系统相机拍一张,照片拷到应用沙箱后返回路径(不需要相机权限)
//   · readText(path):  用鸿蒙自带的本机文字识别(Core Vision Kit 的 textRecognition)读出照片上的字
// 相册选图在 HdcImport.pickFromGallery 里,这里不重复
import { image } from '@kit.ImageKit';
import { textRecognition } from '@kit.CoreVisionKit';
import { camera, cameraPicker } from '@kit.CameraKit';
import { fileIo } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { ImportedPhoto } from './HdcImport';

export interface OcrText {
  ok: boolean;
  lines: string[];    // 识别出来的文字,一行一条(空行、重复的行已去掉)
  text: string;       // 全部文字拼成一段
  why: string;        // 没识别出来时的原因(给使用者看)
  code: number;       // 没识别出来时系统给的错误码(写日志、区分数值用;成功时是 0)
}

export class BoxOcr {
  // 识别用的图片长边最多这么大:够认字,也不占内存
  private static readonly MAX_SIDE: number = 1600;

  // 拉起系统相机拍一张药盒照片。没拍(取消 / 这台设备打不开相机)返回空路径
  static async takePhoto(ctx: common.UIAbilityContext): Promise<ImportedPhoto> {
    const none: ImportedPhoto = { path: '', sourceName: '' };
    let uri: string = '';
    try {
      const profile: cameraPicker.PickerProfile = {
        cameraPosition: camera.CameraPosition.CAMERA_POSITION_BACK
      };
      const result: cameraPicker.PickerResult =
        await cameraPicker.pick(ctx, [cameraPicker.PickerMediaType.PHOTO], profile);
      if (result.resultCode === 0 && result.resultUri.length > 0) {
        uri = result.resultUri;
      }
    } catch (e) {
      return none;
    }
    if (uri.length === 0) {
      return none;
    }
    // 拷一份到应用沙箱:相机给的那个地址过后会失效,药盒照片要留着给"我的药品"显示
    try {
      const dir: string = `${ctx.filesDir}/box_photos`;
      try {
        fileIo.mkdirSync(dir, true);
      } catch (e) {
        // 目录已经在了
      }
      const dest: string = `${dir}/box_${Date.now()}.jpg`;
      const src = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
      const dst = fileIo.openSync(dest, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY);
      fileIo.copyFileSync(src.fd, dst.fd);
      fileIo.closeSync(src);
      fileIo.closeSync(dst);
      return { path: dest, sourceName: 'camera.jpg' };
    } catch (e) {
      return none;
    }
  }

  // 读出一张照片上的字。失败时 ok = false,why 里写原因
  static async readText(localPath: string): Promise<OcrText> {
    // 个别机型没有本机文字识别这项服务:先问一句,没有就不硬调(由调用方改试后台识别或让使用者手动选)
    const unsupported: OcrText = { ok: false, lines: [], text: '', why: '这台手机暂时用不了认字，可以从下面手动选药名', code: -1 };
    if (!canIUse('SystemCapability.AI.OCR.TextRecognition')) {
      return unsupported;
    }
    let src: image.ImageSource | null = null;
    let pm: image.PixelMap | null = null;
    try {
      src = image.createImageSource(localPath);
      const info: image.ImageInfo = await src.getImageInfo();
      const w: number = info.size.width;
      const h: number = info.size.height;
      const k: number = Math.min(1, BoxOcr.MAX_SIDE / Math.max(w, h));
      pm = await src.createPixelMap({
        desiredSize: { width: Math.max(1, Math.round(w * k)), height: Math.max(1, Math.round(h * k)) },
        desiredPixelFormat: image.PixelMapFormat.RGBA_8888
      });
      const visionInfo: textRecognition.VisionInfo = { pixelMap: pm };
      // 药盒横着竖着拍都有:让识别自己判断文字方向
      const conf: textRecognition.TextRecognitionConfiguration = { isDirectionDetectionSupported: true };
      const res: textRecognition.TextRecognitionResult = await textRecognition.recognizeText(visionInfo, conf);
      const lines: string[] = BoxOcr.splitLines(res.value);
      if (lines.length === 0) {
        return { ok: false, lines: [], text: '', why: '照片上没认出字，离近一点、对准药名再拍一张', code: 0 };
      }
      return { ok: true, lines: lines, text: lines.join('\n'), why: '', code: 0 };
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      const code: number = err.code ?? 0;
      // 1001400002 / 1001400001:这台手机的文字识别服务不可用或出错;200:识别超时;401:图片参数不对
      const why: string = code === 200 ? '认字超时了，换个光线好的地方再拍一张' : '这台手机暂时用不了认字，可以从下面手动选药名';
      return { ok: false, lines: [], text: '', why: why, code: code };
    } finally {
      if (pm !== null) {
        try {
          await pm.release();
        } catch (e) {
          // 忽略释放异常
        }
      }
      if (src !== null) {
        try {
          await src.release();
        } catch (e) {
          // 忽略释放异常
        }
      }
    }
  }

  // 识别结果是一整段文字:按换行拆开、去掉首尾空格,空行和重复的行(药盒几个面印着一样的字)只留一条
  private static splitLines(value: string): string[] {
    const out: string[] = [];
    for (const raw of value.split('\n')) {
      const line: string = raw.trim();
      if (line.length > 0 && !out.includes(line)) {
        out.push(line);
      }
    }
    return out.slice(0, 60);
  }
}
