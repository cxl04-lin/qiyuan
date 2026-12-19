// "今日一杯"卡:养生页四季轮播下面的一张白底小卡——左边是这款茶的照片,右边是"今日一杯"小标、茶名、适合谁,点一下进做法页。
// 2026-12-18 晚以前它是老人首页顶上那条绿色的大卡,用户说"好难看",让它离开首页;现在首页不放了,只在养生页留这一张,和茶类卡一个样式。
// 选哪一杯见 CareCheck.today:当季、适合这个人群、和"在吃的药"没有"先问医生"级别的冲突,按日期轮换。
// 药库是从本机数据库异步读出来的:读完(dbReady 变化)重算一遍,所以订阅了它
import { router } from '@kit.ArkUI';
import { C, fx, shCard } from '../common/Theme';
import { Medication, TeaParams } from '../common/Model';
import { CareDB, Tea } from '../common/CareDB';
import { CareCheck, MedKnown } from '../common/CareCheck';
import { CarePics } from '../common/CarePics';
import { Ic } from '../common/Ui';

@Component
export struct CareHero {
  @StorageLink('meds') meds: Medication[] = [];
  @StorageLink('role') role: string = 'elder';
  @StorageLink('drugDbReady') @Watch('onDb') dbReady: boolean = false;
  @State gen: number = 0;

  private onDb(): void {
    this.gen = this.gen + 1;
  }

  private season(): string {
    return CareDB.seasonNow(new Date().getMonth() + 1);
  }

  private medList(): MedKnown[] {
    return CareCheck.medsOf(this.meds);
  }

  private tea(): Tea | null {
    return CareCheck.today(this.season(), this.audience(), CareCheck.dayIndex(new Date()), this.medList());
  }

  private audience(): string {
    return this.role === 'elder' ? 'elder' : 'worker';
  }

  private t(): Tea {
    return this.tea() as Tea;
  }

  private openDetail(): void {
    if (this.tea() === null) {
      return;
    }
    const p: TeaParams = { id: this.t().id };
    router.pushUrl({ url: 'pages/TeaDetail', params: p });
  }

  build() {
    if (this.tea() !== null) {
      Row({ space: fx(14) }) {
        Image(CarePics.tea(this.t().id))
          .width(fx(84))
          .height(fx(84))
          .borderRadius(fx(20))
          .objectFit(ImageFit.Cover)
          .draggable(false)
        Column({ space: fx(4) }) {
          Row({ space: fx(6) }) {
            Ic({ name: 'sun', sz: fx(16), color: C.CARE_TX, sw: 2.4 })
            Text('今日一杯')
              .fontSize(fx(13))
              .fontWeight(FontWeight.Bold)
              .fontColor(C.CARE_TX)
            // 国家卫健委食养指南里的原方给个描边小标(自己搭配的不标)
            if (this.t().off) {
              Text('食养指南原方')
                .fontSize(fx(12))
                .fontWeight(FontWeight.Bold)
                .fontColor(C.CARE_TX)
                .border({ width: 1, color: C.CARE })
                .borderRadius(999)
                .padding({ left: fx(8), right: fx(8), top: fx(2), bottom: fx(2) })
            }
          }
          .alignItems(VerticalAlign.Center)
          Text(this.t().name)
            .fontSize(fx(21))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.TEXT)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.t().forText)
            .fontSize(fx(14))
            .fontColor(C.MUTED)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .lineHeight(fx(20))
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        Ic({ name: 'right', sz: fx(18), color: C.CHEV, sw: 2.4 })
      }
      .width('100%')
      .constraintSize({ maxWidth: fx(1100) })   // 电脑 / 平板上和上面四季轮播一样宽(轮播最宽 1100),外面那层负责居中
      .padding(fx(14))
      .borderRadius(fx(22))
      .backgroundColor(C.CARD)
      .shadow(shCard())
      .alignItems(VerticalAlign.Center)
      .onClick(() => {
        this.openDetail();
      })
    }
  }
}
