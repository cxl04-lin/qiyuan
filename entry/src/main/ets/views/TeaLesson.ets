// 茶饮详情页"做法"上面那一块:视频讲解。
// 只放真人实操拍的视频:common/CareShow 的 videoOf 里给这款茶填了地址(https://… 或者 $rawfile('xxx.mp4'))才有,
// 详情页也只在有视频时才显示这一块(pages/TeaDetail)。拍好的视频怎么放进工程见 %P%\care-videos\说明.md。
// 2026-12-18 晚用户看过真机后要求:"视频我需要真实材料 真人实操制作而成,而不是这种动漫风格"——原来没有视频时放的
// "做法讲解"(一步一句大字的动画 + 朗读)已经整套拿掉,没有视频就不显示。
// 播放器是系统的 Video:播放 / 暂停、进度条、全屏都是它自带的;离开页面就暂停。
import { fx } from '../common/Theme';
import { CarePics } from '../common/CarePics';
import { CareShow } from '../common/CareShow';

@Component
export struct TeaLesson {
  @Prop teaId: string = '';
  private vc: VideoController = new VideoController();

  aboutToDisappear(): void {
    this.vc.pause();
  }

  build() {
    Video({
      src: CareShow.videoOf(this.teaId),
      previewUri: CarePics.tea(this.teaId),
      controller: this.vc
    })
      .width('100%')
      .aspectRatio(1.78)
      .objectFit(ImageFit.Contain)
      .controls(true)
      .autoPlay(false)
      .borderRadius(fx(20))
      .clip(true)
  }
}
