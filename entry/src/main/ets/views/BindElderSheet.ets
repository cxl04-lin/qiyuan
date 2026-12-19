// 家人端「添加守护老人」底部弹层(亮色版):上面是后台已建档的老人(点一行选中,右边是单选圆点),
// 中间是信息填写卡(老人称呼 / 年龄 · 手机号 / 独居老人),底部这一层只有一个主按钮“确定添加”。
// 原来的“手动新建 / 后台关联”两个分页合成了一屏:选中哪位后台老人,就把那位老人的档案带进填写卡(还能再改);
// 没有可关联的后台老人时,这块只给一行提示,直接在下面手动填写。
// 入口只在设置页「守护老人 → 添加老人」;总览页不放绑定入口。
// 新绑定的老人是空档案(不自动填演示数据),数据以老人端真实录入 / 后台同步为准。
import { C, fx, gBrand, shBtn } from '../common/Theme';
import { Store } from '../common/Store';
import { ServerElderItem } from '../common/DrugServer';
import { ElderProfile } from '../common/Model';
import { Ic } from '../common/Ui';
import { Notice } from '../common/Notice';
import { Avatar, CircleBtn, TextLink, WhiteCard } from '../common/Kit';

@Component
export struct BindElderSheet {
  onClose: () => void = () => {};
  onBound: (name: string) => void = () => {};
  @StorageLink('boundElders') boundElders: ElderProfile[] = [];
  // 原来是“手动新建 / 后台关联”分页;两个分页合成一屏后,它表示候选列表是收起(0,只露出前几位)还是展开(1)
  @State tab: number = 0;
  @State serverElders: ServerElderItem[] = [];
  @State loadingElders: boolean = true;
  @State bindName: string = '';
  @State bindAge: string = '75';
  @State bindPhone: string = '';
  @State bindAlone: boolean = true;
  @State submitting: boolean = false;
  @State pickId: string = '';               // 选中的那位后台老人('' = 没选,手动填写)
  private readonly shownMax: number = 3;    // 候选列表收起时最多露出几位

  aboutToAppear(): void {
    this.loadServerElders();
  }

  private candidates(): ServerElderItem[] {
    return this.serverElders.filter((se: ServerElderItem): boolean => !this.isAlreadyBound(se));
  }

  private isAlreadyBound(se: ServerElderItem): boolean {
    return this.boundElders.some((e: ElderProfile): boolean =>
      e.id === se.id || (se.phone.length > 0 && e.phone === se.phone) || e.name === se.name);
  }

  private maskPhone(p: string): string {
    if (p.length === 11) {
      return `${p.slice(0, 3)}****${p.slice(7)}`;
    }
    return p.length > 0 ? p : '未留手机号';
  }

  // 候选列表收起时只露出前几位
  private shownCands(): ServerElderItem[] {
    const list: ServerElderItem[] = this.candidates();
    if (this.tab === 0 && list.length > this.shownMax) {
      return list.slice(0, this.shownMax);
    }
    return list;
  }

  private loadServerElders(): void {
    this.loadingElders = true;
    Store.fetchServerElders().then((list: ServerElderItem[]) => {
      this.serverElders = list;
      this.loadingElders = false;
    }).catch(() => {
      this.serverElders = [];
      this.loadingElders = false;
    });
  }

  private toast(msg: string): void {
    Notice.toast(this.getUIContext(), msg);
  }

  // 选中一位后台老人:把这位老人的档案带进下面的填写卡(还能再改),点“确定添加”时以填写卡为准
  private pick(se: ServerElderItem): void {
    this.pickId = se.id;
    this.bindName = se.name;
    this.bindAge = `${se.age}`;
    this.bindPhone = se.phone;
    this.bindAlone = se.liveAlone;
  }

  // “确定添加”:手动填写和从后台选的都走这里,以填写卡上的内容为准
  private async submitManual(): Promise<void> {
    if (this.submitting) {
      return;
    }
    const n: string = this.bindName.trim();
    if (n.length === 0) {
      this.toast('请先填写老人称呼');
      return;
    }
    const ph: string = this.bindPhone.trim();
    if (ph.length > 0 && ph.length !== 11) {
      this.toast('手机号需为 11 位，不需要可留空');
      return;
    }
    const ageNum: number = parseInt(this.bindAge, 10);
    const fromServer: boolean = this.pickId.length > 0;
    this.submitting = true;
    try {
      await Store.bindElder(n, isNaN(ageNum) ? 75 : ageNum, ph, this.bindAlone, false);
    } catch (e) {
      this.submitting = false;
      this.toast(fromServer ? '关联失败，请稍后重试' : '绑定失败，请稍后重试');
      return;
    }
    this.submitting = false;
    this.onBound(n);
  }

  // 底部的主按钮:通栏的品牌色胶囊(和共用组件里的胶囊按钮同一个样子,这里要撑满一行所以自己画)
  @Builder
  primaryBtn() {
    Row() {
      Text('确定添加')
        .fontSize(fx(16))
        .fontWeight(FontWeight.Bold)
        .fontColor(C.WHITE)
        .maxLines(1)
    }
    .width('100%')
    .height(fx(42))
    .justifyContent(FlexAlign.Center)
    .borderRadius(999)
    .linearGradient(gBrand())
    .shadow(shBtn())
    .onClick(() => {
      this.submitManual();
    })
  }

  // 一位候选老人:头像 + 名字 / 年龄 + 手机号 / 最近血压,右边是单选圆点(选中 = 品牌色粗环)
  @Builder
  candRow(se: ServerElderItem, last: boolean) {
    Row({ space: fx(12) }) {
      Avatar({ text: se.name.length > 0 ? se.name.slice(0, 1) : '老', d: 42 })
      Column({ space: fx(1) }) {
        Row({ space: fx(6) }) {
          Text(se.name.length > 0 ? se.name : '未命名老人')
            .fontSize(fx(16))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.TEXT)
            .maxLines(1)
          Text(`${se.age}岁`)
            .fontSize(fx(13))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.MUTED)
        }
        .alignItems(VerticalAlign.Center)
        Text(`${this.maskPhone(se.phone)} · 最近血压 ${se.lastBp}`)
          .fontSize(fx(13))
          .fontColor(C.MUTED)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Column()
        .width(fx(24))
        .height(fx(24))
        .borderRadius(999)
        .backgroundColor(Color.Transparent)
        .border({ width: this.pickId === se.id ? 7.5 : 2.5, color: this.pickId === se.id ? C.PRIMARY : C.DOT_OFF })
        .flexShrink(0)
    }
    .width('100%')
    .constraintSize({ minHeight: fx(62) })
    .padding({ top: fx(10), bottom: fx(10) })
    .alignItems(VerticalAlign.Center)
    .border({ width: { bottom: last ? 0 : 0.8 }, color: { bottom: C.LINE } })
    .onClick(() => {
      this.pick(se);
    })
  }

  // 后台已建档、还没绑定的老人:读取中 / 空态(可重试) / 候选列表
  @Builder
  candCard() {
    WhiteCard({ list: true }) {
      if (this.loadingElders) {
        Column({ space: fx(10) }) {
          LoadingProgress()
            .width(fx(28))
            .height(fx(28))
            .color(C.PRIMARY)
          Text('正在读取后台已建档的老人…')
            .fontSize(fx(13))
            .fontColor(C.MUTED)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
        .padding({ top: fx(14), bottom: fx(14) })
      } else if (this.candidates().length === 0) {
        Column({ space: fx(8) }) {
          Ic({ name: 'users', sz: fx(30), color: C.MUTED, sw: 2 })
          Text('暂无可关联的后台老人')
            .fontSize(fx(15))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.TEXT)
          Text('老人在老人端登录并同步后，会出现在这里；现在可以直接在下面手动填写')
            .fontSize(fx(13))
            .fontColor(C.MUTED)
            .maxLines(2)
            .textAlign(TextAlign.Center)
          TextLink({
            text: '重新读取', icon: 'refresh', onTap: () => {
              this.loadServerElders();
            }
          })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
        .padding({ top: fx(14), bottom: fx(10) })
      } else {
        ForEach(this.shownCands(), (se: ServerElderItem, idx: number) => {
          this.candRow(se, idx === this.shownCands().length - 1)
        }, (se: ServerElderItem) => `${se.id}-${se.name}-${se.phone}-${this.pickId === se.id}`)
        // 候选多的时候先收着,弹层里不至于把填写卡挤出去
        if (this.candidates().length > this.shownMax) {
          Row() {
            TextLink({
              text: this.tab === 0 ? `查看全部 ${this.candidates().length} 位` : '收起', onTap: () => {
                this.tab = this.tab === 0 ? 1 : 0;
              }
            })
          }
          .width('100%')
          .justifyContent(FlexAlign.Center)
          .padding({ top: fx(2), bottom: fx(4) })
        }
      }
    }
  }

  // 信息填写卡:老人称呼 / 年龄 · 手机号 / 独居老人(值在右边,直接点进去改)
  @Builder
  formCard() {
    WhiteCard({ list: true }) {
      // 老人称呼
      Row({ space: fx(12) }) {
        Text('老人称呼')
          .fontSize(fx(14))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.MUTED)
          .flexShrink(0)
        TextInput({ placeholder: '如：李爷爷', text: this.bindName })
          .height(fx(40))
          .fontSize(fx(16))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.TEXT)
          .placeholderColor(C.CHEV)
          .caretColor(C.PRIMARY)
          .textAlign(TextAlign.End)
          .backgroundColor(Color.Transparent)
          .padding({ left: fx(4), right: 0 })
          .layoutWeight(1)
          .onChange((v: string) => {
            this.bindName = v;
          })
      }
      .width('100%')
      .constraintSize({ minHeight: fx(52) })
      .alignItems(VerticalAlign.Center)
      .border({ width: { bottom: 0.8 }, color: { bottom: C.LINE } })

      // 年龄 · 手机号
      Row({ space: fx(6) }) {
        Text('年龄 · 手机号')
          .fontSize(fx(14))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.MUTED)
          .flexShrink(0)
        TextInput({ placeholder: '75', text: this.bindAge })
          .type(InputType.Number)
          .maxLength(3)
          .width(fx(44))
          .height(fx(40))
          .fontSize(fx(16))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.TEXT)
          .placeholderColor(C.CHEV)
          .caretColor(C.PRIMARY)
          .textAlign(TextAlign.End)
          .backgroundColor(Color.Transparent)
          .padding({ left: 0, right: 0 })
          .onChange((v: string) => {
            this.bindAge = v;
          })
        Text('岁 ·')
          .fontSize(fx(14))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.MUTED)
          .flexShrink(0)
        TextInput({ placeholder: '老人端登录的手机号，选填', text: this.bindPhone })
          .type(InputType.PhoneNumber)
          .maxLength(11)
          .height(fx(40))
          .fontSize(fx(16))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.TEXT)
          .placeholderColor(C.CHEV)
          .caretColor(C.PRIMARY)
          .textAlign(TextAlign.End)
          .backgroundColor(Color.Transparent)
          .padding({ left: 0, right: 0 })
          .layoutWeight(1)
          .onChange((v: string) => {
            this.bindPhone = v;
          })
      }
      .width('100%')
      .constraintSize({ minHeight: fx(52) })
      .alignItems(VerticalAlign.Center)
      .border({ width: { bottom: 0.8 }, color: { bottom: C.LINE } })

      // 独居老人
      Row({ space: fx(12) }) {
        Text('独居老人')
          .fontSize(fx(15))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.MUTED)
        Blank()
        Toggle({ type: ToggleType.Switch, isOn: this.bindAlone })
          .selectedColor(C.PRIMARY)
          .switchPointColor(C.WHITE)
          .onChange((v: boolean) => {
            this.bindAlone = v;
          })
      }
      .width('100%')
      .constraintSize({ minHeight: fx(52) })
      .alignItems(VerticalAlign.Center)
    }
  }

  build() {
    Column() {
      // 标题 + 一行说明;右边一个白色圆钮关闭(半模态也可以直接下滑关闭)
      Row({ space: fx(12) }) {
        Column({ space: fx(3) }) {
          Text('添加守护老人')
            .fontSize(fx(24))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.TEXT)
          Text('一人一份独立档案，可随时切换查看')
            .fontSize(fx(13))
            .fontColor(C.MUTED)
            .maxLines(1)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        CircleBtn({
          icon: 'x', kind: 'white', d: 36, onTap: () => {
            this.onClose();
          }
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      // 内容区:候选老人 + 信息填写卡。设置页给的弹层高度是 500,两位候选时正好一屏放下;候选多时在这一块里滚动
      Scroll() {
        Column({ space: fx(12) }) {
          this.candCard()

          this.formCard()
        }
        .width('100%')
        .padding({ top: fx(10) })
      }
      .width('100%')
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .align(Alignment.Top)

      // 底部主按钮:常驻,不随内容滚动。称呼还没填 / 正在提交时变淡
      Column() {
        this.primaryBtn()
      }
      .width('100%')
      .margin({ top: fx(12) })
      .opacity(this.bindName.trim().length === 0 || this.submitting ? 0.5 : 1)
    }
    .width('100%')
    .height('100%')
    .padding({ left: fx(20), right: fx(20), top: fx(12), bottom: fx(16) })
    .backgroundColor(C.CARD)
  }
}
