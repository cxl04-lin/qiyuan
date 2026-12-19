// 药品的默认配图:没拍药盒照片的药,按"剂型"给一张实拍的示意图。
//   剂型先去药品库里对(DrugDB.find:简称 / 商品名 / 去掉剂型以后的名字,"缬沙坦" → 缬沙坦胶囊),对不上再按药名的结尾认
//   (…片 / …胶囊 / …丸 / …颗粒 / …喷雾·吸入 / …口服液·糖浆),都认不出的给"其它"那几张;
//   每种剂型有好几张图(resources/base/media/med_<剂型>.jpg、med_<剂型>_2.jpg …,Pexels 上的实拍照片,画面里没有品牌和药盒):
//   同一种药固定从其中一张开始(按药名算),一份名单里同剂型的药尽量各用一张(见 pickOf / assign)。
// 这些图只是"这一类药大概长这样",**不是这种药自己的包装**;拍过药盒照片的药用自己的照片(见 MedPhoto,path 优先)。
// 2026-12-18 用户要求:"药品图片可以用真实的吗 就不是要我拍了才显示 而是他本来就有";
// 同晚又反馈"每个药品的图片怎么都一样":那时药名后面不带"片 / 胶囊"的药(苯磺酸氨氯地平、缬沙坦、阿托伐他汀)全被归到"其它"那一张,
// 而且每种剂型只有一张图 —— 所以改成先对药品库、每种剂型多张、名单里不重复。
// 图的清单在 %P%\care-photos\med-pics.py;增减图的话下面每个数组要跟着改(文件名和数组一一对应)。
import { DrugDB, DrugInfo } from './DrugDB';

export class MedPics {
  static readonly PIAN: Resource[] = [
    $r('app.media.med_pian'), $r('app.media.med_pian_2'), $r('app.media.med_pian_3'), $r('app.media.med_pian_4'),
    $r('app.media.med_pian_5'), $r('app.media.med_pian_6'), $r('app.media.med_pian_7'), $r('app.media.med_pian_8'),
    $r('app.media.med_pian_9'), $r('app.media.med_pian_10')
  ];
  static readonly JIAONANG: Resource[] = [
    $r('app.media.med_jiaonang'), $r('app.media.med_jiaonang_2'), $r('app.media.med_jiaonang_3'),
    $r('app.media.med_jiaonang_4'), $r('app.media.med_jiaonang_5'), $r('app.media.med_jiaonang_6'),
    $r('app.media.med_jiaonang_7'), $r('app.media.med_jiaonang_8'), $r('app.media.med_jiaonang_9')
  ];
  static readonly WAN: Resource[] = [
    $r('app.media.med_wan'), $r('app.media.med_wan_2'), $r('app.media.med_wan_3'), $r('app.media.med_wan_4'),
    $r('app.media.med_wan_5')
  ];
  static readonly KELI: Resource[] = [$r('app.media.med_keli'), $r('app.media.med_keli_2'), $r('app.media.med_keli_3')];
  static readonly PENWU: Resource[] = [$r('app.media.med_penwu')];
  static readonly KOUFUYE: Resource[] = [$r('app.media.med_koufuye'), $r('app.media.med_koufuye_2')];
  static readonly OTHER: Resource[] = [
    $r('app.media.med_other'), $r('app.media.med_other_2'), $r('app.media.med_other_3'), $r('app.media.med_other_4'),
    $r('app.media.med_other_5'), $r('app.media.med_other_6'), $r('app.media.med_other_7'), $r('app.media.med_other_8'),
    $r('app.media.med_other_9'), $r('app.media.med_other_10')
  ];

  // 上一次算过的名单和结果(名单没变就不重算;列表每画一行都会来问一次)
  private static cacheKey: string = '';
  private static cachePicks: number[] = [];
  private static formCache: Map<string, string> = new Map<string, string>();

  // 药名 → 剂型:片 / 胶囊 / 丸 / 颗粒 / 喷雾 / 口服液 / 其它。先对药品库(规范全名后面带剂型),再按药名本身的结尾认。
  // 结果记在 formCache 里(药库装进来以后才记;刚启动、药库还是空的那一会儿算出来的不算)
  static formOf(name: string): string {
    const key: string = name.trim();
    if (DrugDB.size() > 0 && MedPics.formCache.has(key)) {
      return MedPics.formCache.get(key) as string;
    }
    let form: string = 'other';
    const d: DrugInfo | null = DrugDB.find(key);
    if (d !== null) {
      form = MedPics.formByName(d.name);
    }
    if (form === 'other') {
      form = MedPics.formByName(key);
    }
    if (DrugDB.size() > 0) {
      MedPics.formCache.set(key, form);
    }
    return form;
  }

  // 只看一个名字的结尾认剂型(去掉结尾括号里的字和剂量)
  private static formByName(raw: string): string {
    const n: string = raw.replace(/[（(][^）)]*[）)]/g, '').replace(/[0-9.,]+\s*(mg|g|ml|μg|ug|iu|%)/gi, '').trim();
    if (n.length === 0) {
      return 'other';
    }
    if (n.indexOf('胶囊') >= 0 || n.indexOf('胶丸') >= 0) {
      return 'jiaonang';
    }
    if (n.indexOf('喷雾') >= 0 || n.indexOf('吸入') >= 0 || n.indexOf('气雾') >= 0 || n.indexOf('粉雾') >= 0) {
      return 'penwu';
    }
    if (n.indexOf('口服液') >= 0 || n.indexOf('口服溶液') >= 0 || n.indexOf('合剂') >= 0 || n.indexOf('糖浆') >= 0 ||
      n.indexOf('混悬') >= 0 || n.indexOf('滴剂') >= 0 || n.indexOf('酊') >= 0 ||
      /水$|露$|膏$|饮$/.test(n)) {
      return 'koufuye';
    }
    if (n.indexOf('颗粒') >= 0 || n.indexOf('冲剂') >= 0 || n.indexOf('散剂') >= 0 || /散$|粉$/.test(n)) {
      return 'keli';
    }
    if (n.indexOf('丸') >= 0) {
      return 'wan';
    }
    if (n.indexOf('片') >= 0) {
      return 'pian';
    }
    return 'other';
  }

  // 某个剂型有哪几张图
  static pool(form: string): Resource[] {
    switch (form) {
      case 'pian':
        return MedPics.PIAN;
      case 'jiaonang':
        return MedPics.JIAONANG;
      case 'wan':
        return MedPics.WAN;
      case 'keli':
        return MedPics.KELI;
      case 'penwu':
        return MedPics.PENWU;
      case 'koufuye':
        return MedPics.KOUFUYE;
      default:
        return MedPics.OTHER;
    }
  }

  // 某个剂型的第一张图
  static pic(form: string): Resource {
    return MedPics.pool(form)[0];
  }

  // 药名的哈希(非负整数):同一种药每次算出来都一样
  private static hash(name: string): number {
    let h: number = 0;
    for (let i = 0; i < name.length; i++) {
      h = (h * 131 + name.charCodeAt(i)) % 1000003;
    }
    return h;
  }

  // 这种药在它那个剂型里排第几张图
  static picAt(name: string, k: number): Resource {
    const p: Resource[] = MedPics.pool(MedPics.formOf(name));
    return p[k >= 0 && k < p.length ? k : 0];
  }

  // 一种药的默认图,只按药名定(不知道名单里别的药):从哈希算出来的那一张
  static picOf(name: string): Resource {
    return MedPics.picAt(name, MedPics.hash(name.trim()) % MedPics.pool(MedPics.formOf(name)).length);
  }

  // 给一份名单(药名)各定一张:每种药从"按药名算出来的那一张"开始往后找,跳过这份名单里同剂型的药已经用了的,
  // 所以同一个列表里同剂型的药图各不相同(图够多的话);同名的药(一天几顿的同一个药)共用一张。返回和 names 一一对应的序号
  static assign(names: string[]): number[] {
    const used: Set<string> = new Set<string>();
    const done: Map<string, number> = new Map<string, number>();
    const out: number[] = [];
    for (const raw of names) {
      const name: string = raw.trim();
      if (done.has(name)) {
        out.push(done.get(name) as number);
        continue;
      }
      const form: string = MedPics.formOf(name);
      const n: number = MedPics.pool(form).length;
      let k: number = MedPics.hash(name) % n;
      for (let t: number = 0; t < n; t++) {
        if (!used.has(`${form}:${k}`)) {
          break;
        }
        k = (k + 1) % n;
      }
      used.add(`${form}:${k}`);
      done.set(name, k);
      out.push(k);
    }
    return out;
  }

  // 页面里用这个:names = 这一页药的全部药名(去重以后的),name = 正在画的这一种药;返回它用第几张。
  // 名单没变就不重算(每画一行都会来问)
  static pickOf(names: string[], name: string): number {
    const i: number = names.indexOf(name);
    if (i < 0) {
      return -1;
    }
    const key: string = names.join('\n');
    if (key !== MedPics.cacheKey) {
      MedPics.cacheKey = key;
      MedPics.cachePicks = MedPics.assign(names);
    }
    return MedPics.cachePicks[i];
  }

  // 一个药名列表(去重,保持原来的顺序)
  static unique(names: string[]): string[] {
    const out: string[] = [];
    for (const n of names) {
      const s: string = n.trim();
      if (s.length > 0 && out.indexOf(s) < 0) {
        out.push(s);
      }
    }
    return out;
  }
}
