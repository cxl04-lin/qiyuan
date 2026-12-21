// 药品的默认配图:没拍药盒照片的药,给一张"药盒照"—— 真实药盒照片的底,盒面上印着这种药的名字。
//   盒面上留白的那一块由 MedPhoto 把药名压上去(每张图上那一块的位置在下面 LABELS 里);
//   用哪一张按药名算:同一种药每次都一样,一份名单里的药尽量各用一张(见 pickOf)。
// 这些图只是"示意一个药盒",**不是这种药自己的包装**;拍过药盒照片的药用自己的照片(见 MedPhoto,path 优先)。
//
// 来龙去脉:
// 2026-12-18 用户要求:"药品图片可以用真实的吗 就不是要我拍了才显示 而是他本来就有" —— 先按剂型配了散落的药片 / 胶囊的实拍图(med_*.jpg);
// 2026-12-19 凌晨用户说"这个药品的图片还是好难看 能不能是那种药盒那种图片",改成了画出来的药盒(MedBox);
// 2026-12-20 用户说"我想要那种真实的 一个药盒摆好放在那 像茶类这样真实可见 而不是那种画出来的感觉" —— 换成不带品牌的样机药盒实拍(后来只留 13 张单盒);
// 2026-12-20 晚用户说"药品的图片很奇怪 能不能像我上传的那个盐酸米诺环素胶囊的图片一样 真实一点":他拍的那张是真药盒的正面,药名用大字印在盒面上。
//   每种药的真盒子不可能都有照片,所以做成现在这样:拿两张真的药盒照片当底(Pexels 9227786 正对 / 9227784 斜放,不带品牌),
//   把盒面摆正、擦掉原来的外文、重印一个干净的版面,药名由界面印上去 —— 做法 %P%\yangsheng\medbox\boxshot.py(产物和 manifest 在 .\shot\),
//   两种底图 × 三种版面(side 左边斜面板 / band 上面一条色带 / block 左边窄色块)× 六种颜色 = 36 张。
//   前三版的文件都挪到 %P%\backup\medbox-ys-20261220\(散装药片那 40 张 med_*.jpg 还留在 media 里没删,界面不用)。
export class MedPics {
  static readonly SHOTS: Resource[] = [
    $r('app.media.medbox_flat_side_blue'), $r('app.media.medbox_flat_side_green'), $r('app.media.medbox_flat_side_red'),
    $r('app.media.medbox_flat_side_orange'), $r('app.media.medbox_flat_side_purple'), $r('app.media.medbox_flat_side_teal'),
    $r('app.media.medbox_flat_band_blue'), $r('app.media.medbox_flat_band_green'), $r('app.media.medbox_flat_band_red'),
    $r('app.media.medbox_flat_band_orange'), $r('app.media.medbox_flat_band_purple'), $r('app.media.medbox_flat_band_teal'),
    $r('app.media.medbox_flat_block_blue'), $r('app.media.medbox_flat_block_green'), $r('app.media.medbox_flat_block_red'),
    $r('app.media.medbox_flat_block_orange'), $r('app.media.medbox_flat_block_purple'), $r('app.media.medbox_flat_block_teal'),
    $r('app.media.medbox_tilt_side_blue'), $r('app.media.medbox_tilt_side_green'), $r('app.media.medbox_tilt_side_red'),
    $r('app.media.medbox_tilt_side_orange'), $r('app.media.medbox_tilt_side_purple'), $r('app.media.medbox_tilt_side_teal'),
    $r('app.media.medbox_tilt_band_blue'), $r('app.media.medbox_tilt_band_green'), $r('app.media.medbox_tilt_band_red'),
    $r('app.media.medbox_tilt_band_orange'), $r('app.media.medbox_tilt_band_purple'), $r('app.media.medbox_tilt_band_teal'),
    $r('app.media.medbox_tilt_block_blue'), $r('app.media.medbox_tilt_block_green'), $r('app.media.medbox_tilt_block_red'),
    $r('app.media.medbox_tilt_block_orange'), $r('app.media.medbox_tilt_block_purple'), $r('app.media.medbox_tilt_block_teal')
  ];

  // 和 SHOTS 一一对应:每张药盒照上"药名"那一块留白在整张图里的位置(左、上、右、下,0 ~ 1),由 boxshot.py 生成,别手改
  static readonly LABELS: number[][] = [
    [0.3436, 0.2357, 0.9279, 0.6008], [0.3436, 0.2357, 0.9279, 0.6008], [0.3436, 0.2357, 0.9279, 0.6008],
    [0.3436, 0.2357, 0.9279, 0.6008], [0.3436, 0.2357, 0.9279, 0.6008], [0.3436, 0.2357, 0.9279, 0.6008],
    [0.0859, 0.3768, 0.9279, 0.6438], [0.0859, 0.3768, 0.9279, 0.6438], [0.0859, 0.3768, 0.9279, 0.6438],
    [0.0859, 0.3768, 0.9279, 0.6438], [0.0859, 0.3768, 0.9279, 0.6438], [0.0859, 0.3768, 0.9279, 0.6438],
    [0.2148, 0.2357, 0.9279, 0.6008], [0.2148, 0.2357, 0.9279, 0.6008], [0.2148, 0.2357, 0.9279, 0.6008],
    [0.2148, 0.2357, 0.9279, 0.6008], [0.2148, 0.2357, 0.9279, 0.6008], [0.2148, 0.2357, 0.9279, 0.6008],
    [0.3436, 0.2357, 0.9279, 0.6008], [0.3436, 0.2357, 0.9279, 0.6008], [0.3436, 0.2357, 0.9279, 0.6008],
    [0.3436, 0.2357, 0.9279, 0.6008], [0.3436, 0.2357, 0.9279, 0.6008], [0.3436, 0.2357, 0.9279, 0.6008],
    [0.0859, 0.3768, 0.9279, 0.6438], [0.0859, 0.3768, 0.9279, 0.6438], [0.0859, 0.3768, 0.9279, 0.6438],
    [0.0859, 0.3768, 0.9279, 0.6438], [0.0859, 0.3768, 0.9279, 0.6438], [0.0859, 0.3768, 0.9279, 0.6438],
    [0.2148, 0.2357, 0.9279, 0.6008], [0.2148, 0.2357, 0.9279, 0.6008], [0.2148, 0.2357, 0.9279, 0.6008],
    [0.2148, 0.2357, 0.9279, 0.6008], [0.2148, 0.2357, 0.9279, 0.6008], [0.2148, 0.2357, 0.9279, 0.6008]
  ];

  // 上一次算过的名单和结果(名单没变就不重算;列表每画一行都会来问一次)
  private static cacheKey: string = '';
  private static cachePicks: number[] = [];

  static count(): number {
    return MedPics.SHOTS.length;
  }

  // 药名的哈希(非负整数):同一种药每次算出来都一样
  private static hash(name: string): number {
    let h: number = 0;
    for (let i = 0; i < name.length; i++) {
      h = (h * 131 + name.charCodeAt(i)) % 1000003;
    }
    return h;
  }

  // 这种药排第几张(0 ~ 35):pick >= 0 是外面按名单排好的(见 pickOf),否则只按药名算
  static shotAt(name: string, pick: number): number {
    const n: number = MedPics.count();
    if (pick >= 0 && pick < n) {
      return pick;
    }
    return MedPics.hash(name.trim()) % n;
  }

  // 一种药的默认图,只按药名定(不知道名单里别的药)
  static picOf(name: string): Resource {
    return MedPics.SHOTS[MedPics.shotAt(name, -1)];
  }

  static picAt(name: string, k: number): Resource {
    return MedPics.SHOTS[MedPics.shotAt(name, k)];
  }

  // 某一张药盒照上"药名"留白的位置(越界时给第一张的)
  static labelAt(k: number): number[] {
    return MedPics.LABELS[k >= 0 && k < MedPics.LABELS.length ? k : 0];
  }

  // 给一份名单(药名)各定一张:每种药从"按药名算出来的那一张"开始往后找,跳过这份名单里别的药已经用了的那张,
  // 所以同一个列表里的药图各不相同(图够多的话);同名的药(一天几顿的同一个药)共用一张。返回和 names 一一对应的序号
  static assign(names: string[]): number[] {
    const used: Set<number> = new Set<number>();
    const done: Map<string, number> = new Map<string, number>();
    const out: number[] = [];
    const n: number = MedPics.count();
    for (const raw of names) {
      const name: string = raw.trim();
      if (done.has(name)) {
        out.push(done.get(name) as number);
        continue;
      }
      let k: number = MedPics.hash(name) % n;
      for (let t: number = 0; t < n; t++) {
        if (!used.has(k)) {
          break;
        }
        k = (k + 1) % n;
      }
      used.add(k);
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
