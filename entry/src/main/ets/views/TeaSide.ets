// 宽屏二级页左侧导航栏里的"茶类"一组:"全部"+ 每个茶类各一项,样式照主界面侧栏的导航项(views 里没有,是 common/Dash 的 SideNav:
// 一行 44 高、圆角 14、字 16 粗),选中的一块是实心。茶类页、茶饮详情页共用(放在 SubPage 的 side 那一槽里)。
// 2026-12-21 凌晨用户说:"旁边一定要留白吗 看着我好难受 还有那上面那一排挪到旁边 跟首页那些一样"—— 侧栏导航项下面原来空着一大块,
// 茶类页顶上又横着一排茶类胶囊;现在胶囊挪到这里,侧栏不空了,内容也能铺满宽度。
// 每个茶类有自己的颜色(CareDB.toneOf):没选中的是茶类色的圆点 + 灰字,选中的整块是这个茶类的颜色 + 白字(首页那些选中的是品牌色,
// 这里用茶类自己的颜色,是用户 2026-12-20 晚要的"茶类颜色不要看起来都是统一的")。右边的数字是这个茶类适合当前人群(老人 / 上班族)的款数
import { C, fx, shNone, sr } from '../common/Theme';
import { CareDB, TeaNeed } from '../common/CareDB';

@Component
export struct TeaSide {
  @Prop need: string = '';          // 选中的茶类('' = 全部)
  @StorageLink('role') role: string = 'elder';
  onPick: (id: string) => void = (id: string): void => {
  };

  private audience(): string {
    return this.role === 'elder' ? 'elder' : 'worker';
  }

  // 某个茶类里适合这个人群的茶有几款
  private countOf(id: string): number {
    let n: number = 0;
    for (const t of CareDB.teas()) {
      if (CareDB.matchesNeed(t, id) && CareDB.forAudience(t, this.audience())) {
        n++;
      }
    }
    return n;
  }

  private items(): TeaNeed[] {
    const out: TeaNeed[] = [];
    const all: TeaNeed = { id: '', name: '全部', sub: '' };
    out.push(all);
    for (const n of CareDB.needs()) {
      out.push(n);
    }
    return out;
  }

  private on(id: string): boolean {
    return this.need === id;
  }

  // 选中的一块下面的那道影子:和 SideNav 的导航项一样,颜色换成这个茶类自己的
  private shadeOf(id: string): ShadowOptions {
    const hex: string = CareDB.toneOf(id).substring(1);
    const r: number = parseInt(hex.substring(0, 2), 16);
    const g: number = parseInt(hex.substring(2, 4), 16);
    const b: number = parseInt(hex.substring(4, 6), 16);
    const s: ShadowOptions = { radius: fx(14), color: `rgba(${r},${g},${b},0.26)`, offsetY: fx(5) };
    return s;
  }

  @Builder
  item(n: TeaNeed) {
    Row({ space: fx(10) }) {
      // 圆点画在和导航图标一样宽(21)的一块里,文字和上面的"首页 / 养生 / 用药"对齐
      Row() {
        Column()
          .width(fx(10))
          .height(fx(10))
          .borderRadius(999)
          .backgroundColor(this.on(n.id) ? C.WHITE : CareDB.toneOf(n.id))
      }
      .width(fx(21))
      .justifyContent(FlexAlign.Center)
      Text(n.name)
        .fontSize(sr(16, 15))
        .fontWeight(FontWeight.Bold)
        .fontColor(this.on(n.id) ? C.WHITE : C.MUTED)
        .maxLines(1)
      Blank()
      Text(`${this.countOf(n.id)}`)
        .fontSize(fx(13))
        .fontWeight(FontWeight.Bold)
        .fontColor(this.on(n.id) ? 'rgba(255,255,255,0.92)' : C.MUTED)
    }
    .width('100%')
    .height(fx(44))
    .padding({ left: fx(12), right: fx(14) })
    .alignItems(VerticalAlign.Center)
    .borderRadius(fx(14))
    .backgroundColor(this.on(n.id) ? CareDB.toneOf(n.id) : Color.Transparent)
    .shadow(this.on(n.id) ? this.shadeOf(n.id) : shNone())
    .onClick(() => {
      this.onPick(n.id);
    })
  }

  build() {
    Column({ space: fx(4) }) {
      Text('茶类')
        .fontSize(fx(12))
        .fontWeight(FontWeight.Bold)
        .fontColor(C.MUTED)
        .maxLines(1)
        .width('100%')
        .padding({ left: fx(12), top: fx(12), bottom: fx(6) })
      ForEach(this.items(), (n: TeaNeed) => {
        this.item(n)
      }, (n: TeaNeed) => `${n.id}-${this.on(n.id) ? 1 : 0}-${this.countOf(n.id)}`)
    }
    .width('100%')
  }
}
