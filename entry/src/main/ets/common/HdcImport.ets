// 本机图片读取工具:
//   1) pickFromGallery(ctx): 拉起 OpenHarmony 原生系统相册(PhotoViewPicker)挑图并拷贝到沙箱(无需相册权限);
//   2) importPhoto(ctx): 兼容读取通过 hdc 推送到应用沙箱的药盒/体检单照片。
import { fileIo, picker } from '@kit.CoreFileKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';

export interface ImportedPhoto {
  path: string;        // 应用留档目录中的本地绝对路径
  sourceName: string;  // 原始文件名(来自 meta.txt 或扫描到的文件名)
}

export class HdcImport {
  // 约定的固定路径(相对 filesDir)
  static readonly INBOX_REL: string = 'hdc_inbox/import.jpg';
  private static readonly META_REL: string = 'hdc_inbox/meta.txt';
  private static readonly ARCHIVE_REL: string = 'hdc_imports';

  static inboxPath(ctx: common.UIAbilityContext): string {
    return `${ctx.filesDir}/${HdcImport.INBOX_REL}`;
  }

  private static candidateRoots(ctx: common.UIAbilityContext): string[] {
    const out: string[] = [ctx.filesDir];
    try {
      const appDir: string = ctx.getApplicationContext().filesDir;
      if (appDir.length > 0 && appDir !== ctx.filesDir) {
        out.push(appDir);
      }
    } catch (e) {
      // 忽略异常
    }
    return out;
  }

  private static readMetaNameIn(rootDir: string): string {
    const metaPath: string = `${rootDir}/${HdcImport.META_REL}`;
    try {
      fileIo.accessSync(metaPath);
      const f = fileIo.openSync(metaPath, fileIo.OpenMode.READ_ONLY);
      const stat = fileIo.statSync(f.fd);
      const size: number = Math.min(stat.size, 512);
      if (size <= 0) {
        fileIo.closeSync(f);
        return '';
      }
      const buf: ArrayBuffer = new ArrayBuffer(size);
      fileIo.readSync(f.fd, buf);
      fileIo.closeSync(f);
      try {
        fileIo.unlinkSync(metaPath);
      } catch (e) {
        // 真机 root 推送文件可能无删除权限
      }
      const decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
      return decoder.decodeToString(new Uint8Array(buf)).trim();
    } catch (e) {
      return '';
    }
  }

  // 读取 inbox 中的图片(兼容 haps/entry/files 与 application/files 两种推送路径)→ 留档 → 消费 inbox
  static importPhoto(ctx: common.UIAbilityContext): ImportedPhoto {
    const empty: ImportedPhoto = { path: '', sourceName: '' };
    let matchedRoot: string = '';
    let srcPath: string = '';
    let scannedName: string = 'import.jpg';

    for (const rootDir of HdcImport.candidateRoots(ctx)) {
      const inboxDir: string = `${rootDir}/hdc_inbox`;
      const fixedPath: string = `${rootDir}/${HdcImport.INBOX_REL}`;
      try {
        fileIo.accessSync(fixedPath);
        const st = fileIo.statSync(fixedPath);
        if (st.isFile()) {
          matchedRoot = rootDir;
          srcPath = fixedPath;
          scannedName = 'import.jpg';
          break;
        }
      } catch (e) {
        // 继续扫描目录
      }
      try {
        const names: string[] = fileIo.listFileSync(inboxDir);
        for (const name of names) {
          const low: string = name.toLowerCase();
          if (low.endsWith('.jpg') || low.endsWith('.jpeg') || low.endsWith('.png')) {
            const full: string = `${inboxDir}/${name}`;
            try {
              const st = fileIo.statSync(full);
              if (st.isFile()) {
                matchedRoot = rootDir;
                srcPath = full;
                scannedName = name;
                break;
              }
            } catch (e2) {
              // 跳过非文件项
            }
          }
        }
        if (srcPath.length > 0) {
          break;
        }
      } catch (e) {
        // 目录不存在则尝试下一个候选根
      }
    }

    if (srcPath.length === 0) {
      return empty;
    }

    const metaName: string = HdcImport.readMetaNameIn(matchedRoot);
    const sourceName: string = metaName.length > 0 ? metaName : scannedName;

    try {
      const dir: string = `${ctx.filesDir}/${HdcImport.ARCHIVE_REL}`;
      try {
        fileIo.mkdirSync(dir, true);
      } catch (e) {
        // 目录已存在
      }
      const ext: string = srcPath.toLowerCase().endsWith('.png') ? '.png' : '.jpg';
      const dest: string = `${dir}/import_${Date.now()}${ext}`;
      const src = fileIo.openSync(srcPath, fileIo.OpenMode.READ_ONLY);
      const dst = fileIo.openSync(dest, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY);
      fileIo.copyFileSync(src.fd, dst.fd);
      fileIo.closeSync(src);
      fileIo.closeSync(dst);
      try {
        fileIo.unlinkSync(srcPath);
      } catch (e) {
        // 忽略权限差异
      }
      return { path: dest, sourceName: sourceName };
    } catch (e) {
      return empty;
    }
  }

  // 拉起 OpenHarmony 系统本地相册选择一张图片并拷贝至应用沙箱(无需申请相册存储权限)
  static async pickFromGallery(ctx: common.UIAbilityContext): Promise<ImportedPhoto> {
    const empty: ImportedPhoto = { path: '', sourceName: '' };
    let uri: string = '';
    try {
      const opts: photoAccessHelper.PhotoSelectOptions = new photoAccessHelper.PhotoSelectOptions();
      opts.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
      opts.maxSelectNumber = 1;
      const photoPicker: photoAccessHelper.PhotoViewPicker = new photoAccessHelper.PhotoViewPicker();
      const result: photoAccessHelper.PhotoSelectResult = await photoPicker.select(opts);
      if (result && result.photoUris && result.photoUris.length > 0) {
        uri = result.photoUris[0];
      }
    } catch (e) {
      // 某些定制 ROM 若 PhotoViewPicker 异常,自动降级到系统文件选择器挑图片
      try {
        const docOpts: picker.DocumentSelectOptions = new picker.DocumentSelectOptions();
        docOpts.maxSelectNumber = 1;
        docOpts.fileSuffixFilters = ['.jpg', '.jpeg', '.png'];
        const docPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(ctx);
        const uris: string[] = await docPicker.select(docOpts);
        if (uris && uris.length > 0) {
          uri = uris[0];
        }
      } catch (e2) {
        return empty;
      }
    }
    if (uri.length === 0) {
      return empty;
    }
    try {
      const dir: string = `${ctx.filesDir}/${HdcImport.ARCHIVE_REL}`;
      try {
        fileIo.mkdirSync(dir, true);
      } catch (e) {
        // 目录已存在
      }
      const rawName: string = decodeURIComponent(uri.split('/').pop() ?? 'gallery.jpg');
      const ext: string = rawName.toLowerCase().endsWith('.png') ? '.png' : '.jpg';
      const dest: string = `${dir}/gallery_${Date.now()}${ext}`;
      const src = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
      const dst = fileIo.openSync(dest, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY);
      fileIo.copyFileSync(src.fd, dst.fd);
      fileIo.closeSync(src);
      fileIo.closeSync(dst);
      return { path: dest, sourceName: rawName };
    } catch (e) {
      return empty;
    }
  }

  // 兼容旧调用:只返回路径
  static importImage(ctx: common.UIAbilityContext): string {
    return HdcImport.importPhoto(ctx).path;
  }
}
