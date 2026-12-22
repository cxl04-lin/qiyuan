// 养生页"看什么"的对照:四季轮播每个季节推荐哪一款茶、每款茶有没有真人实操拍的教学视频。配图对照在 CarePics。
// 四季这四款是按"当季最常喝"挑的(春明目、夏清热、秋润燥、冬温补),老人和上班族都能喝;
// 这是编辑推荐,不是统计出来的销量。底图 season_chun / xia / qiu / dong 就是这四款茶的实拍照片的横版裁切
// (2026-12-18 换成了实拍图,来源和挑图记录在 %P%\care-photos\manifest.json);换茶的话底图要跟着换。
import { CareDB, Tea } from './CareDB';

export class CareShow {
  static readonly SEASONS: string[] = ['春', '夏', '秋', '冬'];
  // 和 SEASONS 一一对应(CareDB 里茶饮的编号)
  static readonly PICKS: string[] = ['gouqi_juhua', 'jinyinhua', 'baihe_xueli', 'guiyuan_hongzao'];

  static seasonIndex(season: string): number {
    const i: number = CareShow.SEASONS.indexOf(season);
    return i >= 0 ? i : 0;
  }

  // 轮播的第几张是哪款茶(idx 超出范围就绕回来)
  static pickAt(idx: number): Tea | null {
    const n: number = CareShow.PICKS.length;
    return CareDB.tea(CareShow.PICKS[((idx % n) + n) % n]);
  }

  static seasonOf(idx: number): string {
    const n: number = CareShow.SEASONS.length;
    return CareShow.SEASONS[((idx % n) + n) % n];
  }

  // 某个季节的底图(2026-12-18 起是实拍照片:就是这一季推荐的那款茶的照片,横版裁切,见 %P%\care-photos)
  static seasonPic(season: string): Resource {
    switch (season) {
      case '春':
        return $r('app.media.season_chun');
      case '夏':
        return $r('app.media.season_xia');
      case '秋':
        return $r('app.media.season_qiu');
      default:
        return $r('app.media.season_dong');
    }
  }

  // 这款茶的教学视频:真人实操拍的。填了才有"视频讲解"这一块(见 views/TeaLesson);'' = 还没有视频,详情页不显示这一块
  // (2026-12-18 用户要求视频要真人实操拍的,原来没有视频时放的动画讲解已经拿掉)。
  // 下面 switch 里的 case 不用手改:把拍好的视频按 tea_<编号>.mp4 命名放进 %P%\care-videos\,运行 install-videos.cjs,
  // 它会拷进 resources/rawfile 并把 case 生成好;要放服务器的话也可以直接在 case 里写 'https://…'
  static videoOf(id: string): string | Resource {
    // <<VIDEOS 这一段由 install-videos.cjs 生成,别手改
    switch (id) {
      default:
        return '';
    }
    // VIDEOS>>
  }

  static hasVideo(id: string): boolean {
    return CareShow.videoOf(id) !== '';
  }
}
