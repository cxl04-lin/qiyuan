// 家人身份建档/切换:确认"我是老人的哪位家人"。
// 候选仅来源于已真实录入的联系人(不再预置虚构姓名);若暂无候选则直接展示称谓+姓名输入框。
// 亮色版:结构和逻辑不变,只换成新配色和圆角。它用在角色页的弹层和家人端设置里(都不是老人端),
// 所以字号一律用 fx(只按屏幕放大):这时还没进入家人端,按角色取字号会被当成老人端放大。
import { C, fx, gBrand, shBtn } from '../common/Theme';
import { Store } from '../common/Store';
import { Contact } from '../common/Model';
import { Orb } from '../common/Ui';

@Component
export struct FamilyIdentityPicker {
  @Prop preRelation: string = '';
  @Prop preName: string = '';
  @Prop confirmText: string = '进入家人端';
  onConfirm: (relation: string, name: string) => void = () => {};
  @State selRelation: string = '';
  @State selName: string = '';
  @State customMode: boolean = false;
  @State customName: string = '';
  @State customRelation: string = '女儿';
  private readonly relPresets: string[] = ['女儿', '儿子', '配偶', '其他'];

  aboutToAppear(): void {
    const cands: Contact[] = Store.familyCandidates();
    if (cands.length === 0) {
      this.customMode = true;
      this.customRelation = this.preRelation.length > 0 ? this.preRelation : '女儿';
      this.customName = this.preName;
    } else {
      this.selRelation = this.preRelation;
      this.selName = this.preName;
    }
  }

  private label(relation: string, name: string): string {
    return relation.length > 0 ? `${relation} ${name}` : name;
  }

  private currentLabel(): string {
    if (this.customMode) {
      const n: string = this.customName.trim();
      if (n.length === 0) {
        return '';
      }
      return this.label(this.customRelation.trim(), n);
    }
    return this.selName.length > 0 ? this.label(this.selRelation, this.selName) : '';
  }

  private isSelected(c: Contact): boolean {
    return !this.customMode && c.name === this.selName && c.relation === this.selRelation;
  }

  // 底部的主按钮:通栏的品牌色胶囊(这一层唯一的主按钮)。还没确定身份时变淡、点了没反应
  @Builder
  confirmBtn() {
    Row() {
      Text(this.currentLabel().length > 0 ? `${this.confirmText} · ${this.currentLabel()}` : '请先填写您的姓名')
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
      if (this.currentLabel().length === 0) {
        return;
      }
      if (this.customMode) {
        const rel: string = this.customRelation.trim().length > 0 ? this.customRelation.trim() : '家人';
        this.onConfirm(rel, this.customName.trim());
      } else {
        this.onConfirm(this.selRelation, this.selName);
      }
    })
  }

  build() {
    Column({ space: 12 }) {
      Row({ space: 10 }) {
        Orb({ sz: fx(44) })
        Column({ space: 3 }) {
          Text('填写或选择家人身份')
            .fontSize(fx(17))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.TEXT)
          Text(`家人端展示、处理告警与分享周报均以该身份为准 · ${Store.maskedPhone()}`)
            .fontSize(fx(12))
            .fontColor(C.MUTED)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (Store.familyCandidates().length > 0) {
        // 候选家人:选中 = 品牌浅底 + 蓝字,未选 = 浅灰底
        Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
          ForEach(Store.familyCandidates(), (c: Contact) => {
            Text(this.label(c.relation, c.name))
              .fontSize(fx(13))
              .fontWeight(this.isSelected(c) ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.isSelected(c) ? C.PRIMARY_DK : C.TEXT)
              .backgroundColor(this.isSelected(c) ? C.TINT : C.GRAY)
              .border({ width: 1.5, color: this.isSelected(c) ? C.PRIMARY : Color.Transparent })
              .borderRadius(999)
              .padding({ left: 14, right: 14, top: 7, bottom: 7 })
              .margin({ right: 8, bottom: 8 })
              .onClick(() => {
                this.customMode = false;
                this.selRelation = c.relation;
                this.selName = c.name;
              })
          }, (c: Contact) => `${c.relation}-${c.name}`)
          Text('+ 录入新家人')
            .fontSize(fx(13))
            .fontWeight(this.customMode ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.customMode ? C.PRIMARY_DK : C.TEXT)
            .backgroundColor(this.customMode ? C.TINT : C.GRAY)
            .border({ width: 1.5, color: this.customMode ? C.PRIMARY : Color.Transparent })
            .borderRadius(999)
            .padding({ left: 14, right: 14, top: 7, bottom: 7 })
            .margin({ right: 8, bottom: 8 })
            .onClick(() => {
              this.customMode = true;
            })
        }
        .width('100%')
      }

      if (this.customMode) {
        Column({ space: 8 }) {
          // 关系:小一号的同一套胶囊
          Row({ space: 6 }) {
            Text('关系')
              .fontSize(fx(12))
              .fontWeight(FontWeight.Bold)
              .fontColor(C.MUTED)
            ForEach(this.relPresets, (r: string) => {
              Text(r)
                .fontSize(fx(12))
                .fontWeight(this.customRelation === r ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(this.customRelation === r ? C.PRIMARY_DK : C.TEXT)
                .backgroundColor(this.customRelation === r ? C.TINT : C.GRAY)
                .border({ width: 1.5, color: this.customRelation === r ? C.PRIMARY : Color.Transparent })
                .borderRadius(999)
                .padding({ left: 12, right: 12, top: 5, bottom: 5 })
                .onClick(() => {
                  this.customRelation = r;
                })
            }, (r: string) => r)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Row() {
            TextInput({ placeholder: '请输入您的姓名，如：李明', text: this.customName })
              .fontSize(fx(14))
              .fontColor(C.TEXT)
              .placeholderColor(C.CHEV)
              .caretColor(C.PRIMARY)
              .backgroundColor(Color.Transparent)
              .padding({ left: 0, right: 0 })
              .height(42)
              .width('100%')
              .onChange((v: string) => {
                this.customName = v;
              })
          }
          .width('100%')
          .height(fx(46))
          .padding({ left: 14, right: 14 })
          .backgroundColor(C.GRAY)
          .borderRadius(fx(16))
        }
        .width('100%')
      }

      // 还没确定身份时整颗按钮变淡
      Column() {
        this.confirmBtn()
      }
      .width('100%')
      .opacity(this.currentLabel().length > 0 ? 1 : 0.5)
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 8, bottom: 20 })
    .alignItems(HorizontalAlign.Start)
  }
}
