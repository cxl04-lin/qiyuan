// 添加药品(亮色版):顶部导航 + 照片区(拍一下药盒 / 从相册选)+ 药品信息表单 + “手动输入 / 问助手”两行 + 底部一个“保存到药箱”。
// 认药名:拉起系统相机拍药盒 → 本机文字识别读出盒子上的字 → 从字里认出药名(DrugNameFinder),
// 药名、剂量、服药时间自动填好;认出几个可能时列在"也可能是"里,点一下换。
// 页面上显示的都是真实的识别结果或使用者自己填的内容,不写死演示数据;认不出就如实说,让人手动选。
import { router } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { C, fx, gBrand, shBtn, shCard, shNone, shSm } from '../common/Theme';
import { Store } from '../common/Store';
import { AiAskParams, DietParams } from '../common/Model';
import { DrugDB, DrugInfo } from '../common/DrugDB';
import { DietList } from '../common/DietKit';
import { DrugServer } from '../common/DrugServer';
import { HdcImport, ImportedPhoto } from '../common/HdcImport';
import { BoxOcr } from '../common/BoxOcr';
import { BoxPhoto, MedPhoto } from '../common/MedPhoto';
import { NameHit } from '../common/DrugNameFinder';
import { OnDeviceDrugAI, OnDeviceDrugResult } from '../common/OnDeviceDrugAI';
import { Ic } from '../common/Ui';
import { Notice } from '../common/Notice';
import { FitFrame } from '../common/Fit';
import { CircleBtn, Glow, RowItem, TextLink, WhiteCard } from '../common/Kit';
import { goMainTab, SubPage } from '../common/Dash';
import { Fit } from '../common/Fit';
import { NAV_ITEMS as ELDER_NAV } from './ElderMain';
import { NAV_ITEMS as FAMILY_NAV } from './FamilyMain';

// 顶部导航:左边一个白色圆钮(返回),标题居中(不是标签页那种大标题),右上角留空
@Component
struct AddMedNavBar {
  @Prop title: string = '';
  onTap: () => void = (): void => {
  };

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Row() {
        CircleBtn({
          icon: 'left', kind: 'white', d: 40, onTap: () => {
            this.onTap();
          }
        })
      }
      .width('100%')
      Text(this.title)
        .fontSize(fx(23))
        .fontWeight(FontWeight.Bold)
        .fontColor(C.TEXT)
        .maxLines(1)
    }
    .width('100%')
  }
}

// 页面底部唯一的实心主按钮:和 Kit 的 Pill(brand)同款配色,只是拉通整行(设计稿底部操作栏的大按钮)。
// 还不能保存时(药名是空的)是灰底;点了照样走 save(),由它给出提示
@Component
struct AddMedPrimaryBtn {
  @Prop label: string = '';
  @Prop icon: string = '';
  @Prop canSave: boolean = true;      // 现在能不能保存(不叫 enabled,和组件自带的属性重名)
  onTap: () => void = (): void => {
  };

  private bg(): LinearGradientOptions {
    if (this.canSave) {
      return gBrand();
    }
    return { angle: 135, colors: [[C.CHEV, 0], [C.DOT_OFF, 1]] };
  }

  build() {
    Row({ space: fx(8) }) {
      if (this.icon.length > 0) {
        Ic({ name: this.icon, sz: fx(24), color: C.WHITE, sw: 2.6 })
      }
      Text(this.label)
        .fontSize(fx(21))
        .fontWeight(FontWeight.Bold)
        .fontColor(C.WHITE)
        .maxLines(1)
    }
    .width('100%')
    .height(fx(58))
    .justifyContent(FlexAlign.Center)
    .borderRadius(999)
    .linearGradient(this.bg())
    .shadow(this.canSave ? shBtn() : shNone())
    .onClick(() => {
      this.onTap();
    })
  }
}

@Entry
@Component
struct AddMedicine {
  @StorageLink('role') role: string = 'elder';
  @StorageLink('fitAreaW') areaW: number = 0;    // 页面可用宽度(vp):宽屏上左边拍药盒、右边填表单(FitFrame 量到尺寸后写进来)
  @State name: string = '';
  @State dose: string = '';
  @State timeSel: string[] = ['早 8:00'];   // 每天哪几顿吃(可多选,一天几次就选几个);至少留一个
  @State category: string = '';
  @State note: string = '';         // 保存进用药计划的服药方式(短,首页主卡上显示)
  @State remark: string = '';       // 药库里的注意事项("问助手"那一行的副标题)
  @State query: string = '';
  @State photoUri: string = '';
  @State recognizing: boolean = false;
  @State recognized: boolean = false;   // 本次认出了药名
  @State engineLabel: string = '';
  @State aiTip: string = '';
  @State hits: NameHit[] = [];          // 认出的药名,第 0 个是当前填的,其余是"也可能是"
  @State doseOnBox: string = '';        // 盒子上印的规格
  @State serverDrugs: DrugInfo[] = [];
  @State err: string = '';
  @State showTime: boolean = false;     // 服药时间那一行展开着(选常用时间)
  @State showManual: boolean = false;   // “手动输入药名”展开着
  // 这一页拍过 / 选过、还没保存成药品的照片文件:换照片、或者不保存就离开时删掉,免得沙箱里越积越多
  private unsaved: string[] = [];

  private readonly timePresets: string[] = ['早 8:00', '午 12:00', '晚 18:30', '睡前 21:00'];
  // 不想打字时点一下:按类别找药
  private readonly quickPicks: string[] = ['降压', '降糖', '降脂', '抗凝', '胃药'];

  aboutToAppear(): void {
    Store.init();
  }

  // 离开这一页:没保存成药品的照片文件删掉(保存过的在 save() 里已经从不删的名单里拿掉了)
  aboutToDisappear(): void {
    this.dropUnsaved();
  }

  private dropUnsaved(): void {
    for (const p of this.unsaved) {
      BoxPhoto.drop(p);
    }
    this.unsaved = [];
  }

  // ---------- 认药名 ----------

  // 拍一下药盒:拉起系统相机,拍完直接认
  private async takeAndRecognize(): Promise<void> {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const shot: ImportedPhoto = await BoxOcr.takePhoto(ctx);
    if (shot.path.length === 0) {
      // 没拍(点了取消,或者这台设备打不开相机):第一次给一句提示,免得以为点了没反应
      if (this.photoUri.length === 0) {
        Notice.toast(this.getUIContext(), '没有拍到照片，可以点下面的「从相册选一张」', 2600);
      }
      return;
    }
    await this.runRecognize(shot);
  }

  // 从系统相册选一张药盒照片(以前拍好的、家人发来的)
  private async pickGalleryAndRecognize(): Promise<void> {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const picked: ImportedPhoto = await HdcImport.pickFromGallery(ctx);
    if (picked.path.length === 0) {
      return;
    }
    await this.runRecognize(picked);
  }

  // 现场调试用:读取通过 hdc 推送到应用沙箱的照片
  private async importAndRecognize(): Promise<void> {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const imported: ImportedPhoto = HdcImport.importPhoto(ctx);
    if (imported.path.length === 0) {
      Notice.toast(this.getUIContext(), '暂未检测到待读取照片，可以直接拍一张', 2400);
      return;
    }
    await this.runRecognize(imported);
  }

  private async runRecognize(photo: ImportedPhoto): Promise<void> {
    // 上一张还没保存的照片不要了
    this.dropUnsaved();
    this.photoUri = photo.path;
    this.recognizing = true;
    this.recognized = false;
    this.aiTip = '';
    this.err = '';
    const res: OnDeviceDrugResult = await OnDeviceDrugAI.recognizeDrug(photo.path);
    this.recognizing = false;
    this.engineLabel = res.engine;
    this.aiTip = res.tip;
    this.hits = res.drug !== null ? [res.drug].concat(res.candidates) : [];
    this.doseOnBox = res.doseOnBox;
    if (res.drug !== null) {
      this.applyHit(res.drug);
      this.recognized = true;
    }
    // 没认出药名时不清掉已经填着的内容:换一张照片重认的中途,表单里可能已经手填过
    // 这张照片记下来:不保存就离开时删掉文件(调试时用 hdc 导入的留档不删)
    if (photo.path.indexOf('/import_') < 0) {
      this.unsaved.push(photo.path);
    }
  }

  // 把认出的药名填进表单。药库里有这种药:剂量(盒子上的规格优先)、时间、吃法一起带出来。
  // 药是"早晚各一次""三餐后"这类一天几次的,几个时间一起预选上,并把时间那一行展开让人看见
  private applyHit(h: NameHit): void {
    this.name = h.name;
    this.category = h.info !== null ? h.info.category : '';
    this.remark = h.info !== null ? h.info.remark : '';
    if (h.info !== null) {
      const box: string = this.doseOnBox;
      const useBox: boolean = box.length > 0 && h.info.dose.indexOf('/') < 0 && h.info.dose.indexOf(box) !== 0;
      this.dose = useBox ? box : h.info.dose;
      this.timeSel = this.presetTimes(h.info);
      this.showTime = this.timeSel.length > 1;
      this.note = h.info.usage;
    } else {
      this.dose = this.doseOnBox;
      if (this.timeSel.length === 0) {
        this.timeSel = ['早 8:00'];
      }
      this.note = '';
    }
    this.err = '';
  }

  // ---------- 服药时间(可多选) ----------

  // 药库里的药每天吃哪几顿:服用方式里写了"三餐 / 早中晚"预选早、午、晚,写了"早晚 / 每天 2 次"预选早、晚;
  // 其余按药库记的那一个时间。只是预选,下面一排时间里可以随便改
  private presetTimes(info: DrugInfo): string[] {
    const u: string = info.usage;
    if (u.indexOf('三餐') >= 0 || u.indexOf('早中晚') >= 0 || u.indexOf('每天3次') >= 0 || u.indexOf('每日3次') >= 0) {
      return ['早 8:00', '午 12:00', '晚 18:30'];
    }
    if (u.indexOf('早晚') >= 0 || u.indexOf('每天2次') >= 0 || u.indexOf('每日2次') >= 0 || u.indexOf('两次') >= 0) {
      return ['早 8:00', '晚 18:30'];
    }
    return [info.defaultTime];
  }

  // 时间那一行右边的字:选中的几顿,"早 8:00、晚 18:30"
  private timeLabel(): string {
    return this.timeSel.join('、');
  }

  // "早 8:00" → 480(当天的第几分钟),用来把选中的时间按先后排
  private minutesOf(t: string): number {
    const at: RegExpMatchArray | null = t.match(/(\d{1,2}):(\d{2})/);
    if (at === null) { return -1; }
    return Number(at[1]) * 60 + Number(at[2]);
  }

  // 按时间先后排(早 → 午 → 晚 → 睡前);写得不认识的排在最后
  private sortTimes(list: string[]): string[] {
    const out: string[] = list.slice();
    out.sort((a: string, b: string): number => {
      const ta: number = this.minutesOf(a);
      const tb: number = this.minutesOf(b);
      if (ta < 0 && tb >= 0) { return 1; }
      if (tb < 0 && ta >= 0) { return -1; }
      return ta - tb;
    });
    return out;
  }

  // 点一下一个时间:没选就选上,选了就取消。至少留一个(一种药每天至少吃一顿)
  private toggleTime(t: string): void {
    if (this.timeSel.indexOf(t) >= 0) {
      if (this.timeSel.length === 1) {
        Notice.toast(this.getUIContext(), '至少留一个服药时间', 2000);
        return;
      }
      this.timeSel = this.timeSel.filter((v: string): boolean => v !== t);
      return;
    }
    this.timeSel = this.sortTimes(this.timeSel.concat([t]));
  }

  // "也可能是"里点了一个:和当前的对调,再填进表单
  private pickCandidate(idx: number): void {
    const list: NameHit[] = this.hits.slice();
    if (idx <= 0 || idx >= list.length) {
      return;
    }
    const top: NameHit = list[0];
    list[0] = list[idx];
    list[idx] = top;
    this.hits = list;
    this.applyHit(list[0]);
  }

  // 手动选了药库里的一种药
  private applyDrug(d: DrugInfo): void {
    this.doseOnBox = '';
    const one: NameHit = { name: d.name, info: d, score: 100 };
    this.hits = [one];
    this.applyHit(one);
  }

  // ---------- 手动输入 ----------

  private async onQueryChange(v: string): Promise<void> {
    this.query = v;
    if (v.trim().length === 0) {
      this.serverDrugs = [];
      return;
    }
    const res = await DrugServer.search(v);
    if (res.ok && res.drugs.length > 0) {
      this.serverDrugs = res.drugs.slice(0, 6);
    } else {
      this.serverDrugs = [];
    }
  }

  // 本机药库里对得上输入的药(打一两个字就弹出完整药名)
  private localHits(): DrugInfo[] {
    const q: string = this.query.trim();
    if (q.length === 0) {
      return [];
    }
    const byName: DrugInfo[] = DrugDB.suggest(q);
    return byName.length > 0 ? byName : DrugDB.match(q).slice(0, 6);
  }

  // 后台药库里、本机药库没有的
  private extraHits(): DrugInfo[] {
    const out: DrugInfo[] = [];
    for (const d of this.serverDrugs) {
      if (!this.localHits().some((x: DrugInfo): boolean => x.name === d.name)) {
        out.push(d);
      }
    }
    return out.slice(0, 3);
  }

  // ---------- 其他 ----------

  // 把识别出的药名带进智能体:跳到智能体页并预填输入框(只预填不自动发,可核对后再问)
  // 药名用「」包起来:端侧药库没有这种药时,规则引擎也能认出"是在问这个药的吃法"而不会答成今日用药进度
  private askAi(): void {
    const n: string = this.name.trim();
    if (n.length === 0) {
      return;
    }
    const params: AiAskParams = { ask: `「${n}」这药怎么吃？` };
    router.pushUrl({ url: 'pages/AiAssistant', params: params });
  }

  private save(): void {
    const n: string = this.name.trim();
    if (n.length === 0) {
      this.err = '请先拍一下药盒，或在“药品名称”里填写';
      return;
    }
    const finalDose: string = this.dose.trim().length > 0 ? this.dose.trim() : '按医嘱';
    // 每天哪几顿:一个都没选时按"早 8:00"(同一时间在 Store.addMedication 里只存一份)
    const times: string[] = this.timeSel.length > 0 ? this.timeSel : ['早 8:00'];
    Store.addMedication(n, finalDose, times, this.photoUri, this.note);
    this.unsaved = [];   // 照片归这种药了,离开页面时不要删
    Notice.toast(this.getUIContext(), times.length > 1 ? `已添加「${n}」· 每天 ${times.length} 次` : `已添加「${n}」`);
    router.back();
  }

  // 服药时间展开后的可选时间:识别带出、又不在常用时间里的时间(如"早 7:30")排在最前面,选中的都是高亮的
  private timeChoices(): string[] {
    const extra: string[] = [];
    for (const t of this.timeSel) {
      if (this.timePresets.indexOf(t) < 0) {
        extra.push(t);
      }
    }
    return extra.concat(this.timePresets);
  }

  // 照片区左上角的标签:真的认出了药名才说"认出了药名";只读到字就说"读到了字"
  private photoBadge(): string {
    if (this.recognized) {
      return '认出了药名';
    }
    return this.engineLabel.length > 0 ? '读到了字，没认出药名' : '照片已读取';
  }

  // “问助手这药怎么吃”的副标题:药库里的注意事项;没有就写一句引导
  private askSub(): string {
    return this.remark.length > 0 ? `贴士：${this.remark}` : '问问怎么吃、要注意什么';
  }

  // 照片区:没选照片时整块是"拍一下药盒"的入口;选了照片就显示照片,左上角是识别结果标签,右下角“重拍”
  @Builder
  photoArea() {
    Stack({ alignContent: Alignment.TopStart }) {
      Stack({ alignContent: Alignment.Center }) {
        Column()
          .width('100%')
          .height(fx(150))
          .borderRadius(fx(26))
          .linearGradient({ angle: 135, colors: [[C.TINT, 0], [C.BG, 1]] })
          .shadow(shCard())
        if (this.photoUri.length > 0) {
          // 照片由 MedPhoto 自己解出来再显示(系统的 Image 直接给沙箱路径在这台手机上不出图)
          MedPhoto({ path: this.photoUri, d: fx(150), fill: true, radius: fx(26) })
        } else {
          Column({ space: fx(6) }) {
            Column() {
              Ic({ name: 'cam', sz: fx(44), color: C.PRIMARY_DK, sw: 1.6 })
            }
            .width(fx(72))
            .height(fx(72))
            .justifyContent(FlexAlign.Center)
            .borderRadius(999)
            .backgroundColor(C.CARD)
            Text('点这里，拍一下药盒')
              .fontSize(fx(19))
              .fontWeight(FontWeight.Bold)
              .fontColor(C.TEXT)
            Text('自动认出药名、剂量和服药时间')
              .fontSize(fx(14))
              .fontColor(C.MUTED)
          }
          .width('100%')
          .height(fx(150))
          .justifyContent(FlexAlign.Center)
          .onClick(() => {
            this.takeAndRecognize();
          })
        }
        // 识别中:中间一块白色的“正在认”
        if (this.recognizing) {
          Row({ space: fx(10) }) {
            LoadingProgress().width(fx(24)).height(fx(24)).color(C.PRIMARY)
            Text('正在认药盒上的字…')
              .fontSize(fx(15))
              .fontWeight(FontWeight.Bold)
              .fontColor(C.PRIMARY_DK)
          }
          .padding({ left: fx(18), right: fx(18), top: fx(10), bottom: fx(10) })
          .backgroundColor(C.WHITE)
          .borderRadius(999)
          .shadow(shSm())
        }
      }
      .width('100%')

      if (this.photoUri.length > 0) {
        // 左上角:识别结果标签
        if (!this.recognizing) {
          Row({ space: fx(5) }) {
            Ic({ name: this.recognized ? 'check' : 'info', sz: fx(15), color: this.recognized ? C.OK : C.MUTED, sw: 2.6 })
            Text(this.photoBadge())
              .fontSize(fx(13))
              .fontWeight(FontWeight.Bold)
              .fontColor(this.recognized ? C.OK : C.MUTED)
          }
          .padding({ left: fx(11), right: fx(11), top: fx(6), bottom: fx(6) })
          .backgroundColor(C.WHITE)
          .borderRadius(999)
          .shadow(shSm())
          .margin(fx(12))
        }
        // 右下角:“重拍”(再拍一张)
        Column() {
          Blank()
          Row() {
            Blank()
            Row({ space: fx(5) }) {
              Ic({ name: 'refresh', sz: fx(15), color: C.WHITE, sw: 2.4 })
              Text('重拍')
                .fontSize(fx(13))
                .fontWeight(FontWeight.Bold)
                .fontColor(C.WHITE)
            }
            .padding({ left: fx(12), right: fx(12), top: fx(7), bottom: fx(7) })
            .backgroundColor('rgba(23,34,59,0.72)')
            .borderRadius(999)
            .onClick(() => {
              this.takeAndRecognize();
            })
          }
          .width('100%')
        }
        .width('100%')
        .height(fx(150))
        .padding(fx(12))
      }
    }
    .width('100%')
  }

  // 照片区 + 下面一行:左边是识别说明(没识别时是一句建议),右边是"从相册选一张"
  @Builder
  photoBlock() {
    Column({ space: fx(4) }) {
      this.photoArea()
      Row({ space: fx(8) }) {
        Text(this.aiTip.length > 0 ? this.aiTip : '对准药名、光线足，认得更准')
          .fontSize(fx(14))
          .fontColor(C.MUTED)
          .lineHeight(fx(20))
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        TextLink({
          text: '从相册选一张', onTap: () => {
            this.pickGalleryAndRecognize();
          }
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ left: fx(4) })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  // 药品信息:一行一个字段,值靠右。药名和剂量点一下就能改
  @Builder
  formCard() {
    WhiteCard() {
      Column() {
        // 药品名称
        Column({ space: fx(6) }) {
          Row() {
            Column({ space: fx(2) }) {
              Text('药品名称')
                .fontSize(fx(15))
                .fontWeight(FontWeight.Bold)
                .fontColor(C.MUTED)
              if (this.category.length > 0) {
                Text(`${this.category}用药`)
                  .fontSize(fx(12))
                  .fontColor(C.MUTED)
                  .maxLines(1)
              }
            }
            .alignItems(HorizontalAlign.Start)
            TextInput({ placeholder: '拍一下药盒自动填入，也可手填', text: this.name })
              .fontSize(fx(17))
              .fontWeight(FontWeight.Bold)
              .fontColor(C.TEXT)
              .placeholderColor(C.MUTED)
              .placeholderFont({ size: fx(14) })
              .textAlign(TextAlign.End)
              .backgroundColor(Color.Transparent)
              .padding({ left: fx(12), right: 0 })
              .height(fx(46))
              .layoutWeight(1)
              .onChange((v: string) => {
                this.name = v;
                if (v.trim().length > 0) {
                  this.err = '';
                }
              })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          // 也可能是:认出几个可能时列在这里,点一下换
          if (this.hits.length > 1) {
            Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
              Text('也可能是：')
                .fontSize(fx(13))
                .fontWeight(FontWeight.Bold)
                .fontColor(C.MUTED)
                .margin({ right: fx(6), bottom: fx(6) })
              ForEach(this.hits, (h: NameHit, idx: number) => {
                if (idx > 0) {
                  Text(h.name)
                    .fontSize(fx(14))
                    .fontWeight(FontWeight.Bold)
                    .fontColor(C.PRIMARY_DK)
                    .backgroundColor(C.TINT)
                    .borderRadius(999)
                    .padding({ left: fx(11), right: fx(11), top: fx(6), bottom: fx(6) })
                    .margin({ right: fx(6), bottom: fx(6) })
                    .onClick(() => {
                      this.pickCandidate(idx);
                    })
                }
              }, (h: NameHit, idx: number) => `c-${idx}-${h.name}`)
            }
            .width('100%')
          }
        }
        .width('100%')
        .padding({ top: fx(2), bottom: fx(10) })
        .border({ width: { bottom: 0.8 }, color: { bottom: C.LINE } })

        // 单次剂量
        Row() {
          Text('单次剂量')
            .fontSize(fx(15))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.MUTED)
          TextInput({ placeholder: '例如：5mg 或 1 片', text: this.dose })
            .fontSize(fx(17))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.TEXT)
            .placeholderColor(C.MUTED)
            .textAlign(TextAlign.End)
            .backgroundColor(Color.Transparent)
            .padding({ left: fx(12), right: 0 })
            .height(fx(46))
            .layoutWeight(1)
            .onChange((v: string) => {
              this.dose = v;
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .border({ width: { bottom: 0.8 }, color: { bottom: C.LINE } })

        // 服药时间:点一下展开常用时间,再点一下收起。可以多选:一天吃几次就点几个
        Row({ space: fx(4) }) {
          Text('服药时间')
            .fontSize(fx(15))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.MUTED)
          Blank()
          Text(this.timeLabel())
            .fontSize(fx(17))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.TEXT)
            .maxLines(1)
          Ic({ name: this.showTime ? 'down' : 'right', sz: fx(18), color: C.CHEV, sw: 2.2 })
        }
        .width('100%')
        .constraintSize({ minHeight: fx(46) })
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          this.showTime = !this.showTime;
        })
        if (this.showTime) {
          Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
            ForEach(this.timeChoices(), (t: string) => {
              Text(t)
                .fontSize(fx(15))
                .fontWeight(this.timeSel.indexOf(t) >= 0 ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(this.timeSel.indexOf(t) >= 0 ? C.PRIMARY_DK : C.TEXT)
                .backgroundColor(this.timeSel.indexOf(t) >= 0 ? C.TINT : C.GRAY)
                .borderRadius(999)
                .padding({ left: fx(14), right: fx(14), top: fx(8), bottom: fx(8) })
                .margin({ right: fx(8), bottom: fx(8) })
                .onClick(() => {
                  this.toggleTime(t);
                })
            }, (t: string) => `t-${t}-${this.timeSel.indexOf(t) >= 0 ? 1 : 0}`)
          }
          .width('100%')
          .padding({ top: fx(8), bottom: fx(2) })
          // 多选不点开看不出来:留一句说明
          Text('一天吃几次就点几个，可以多选')
            .fontSize(fx(13))
            .fontColor(C.MUTED)
            .width('100%')
            .padding({ bottom: fx(6) })
        }
      }
      .width('100%')
    }
  }

  // 手动选药的一行:点整行就填入表单
  @Builder
  pickRow(d: DrugInfo, last: boolean) {
    Row({ space: fx(10) }) {
      Column({ space: fx(2) }) {
        Text(d.name)
          .fontSize(fx(15))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.TEXT)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(`${d.category} · ${d.dose} · ${d.defaultTime}`)
          .fontSize(fx(12))
          .fontColor(C.MUTED)
          .maxLines(1)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Row({ space: fx(3) }) {
        Ic({ name: 'plus', sz: fx(15), color: C.PRIMARY_DK, sw: 2.6 })
        Text('填入')
          .fontSize(fx(14))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.PRIMARY_DK)
      }
      .flexShrink(0)
    }
    .width('100%')
    .constraintSize({ minHeight: fx(46) })
    .alignItems(VerticalAlign.Center)
    .border({ width: { bottom: last ? 0 : 0.8 }, color: { bottom: C.LINE } })
    .onClick(() => {
      this.applyDrug(d);
      this.query = '';
      this.serverDrugs = [];
      Notice.toast(this.getUIContext(), `已填入 ${d.name}`);
    })
  }

  // “手动输入药名”展开后的内容:输入框 + 本机药库里对得上的药(点一下填入)+ 按类别找
  @Builder
  manualBody() {
    Column({ space: fx(10) }) {
      Row({ space: fx(8) }) {
        TextInput({ placeholder: '打一两个字，如：氨氯、降压', text: this.query })
          .fontSize(fx(15))
          .fontColor(C.TEXT)
          .placeholderColor(C.MUTED)
          .backgroundColor(Color.Transparent)
          .padding({ left: 0, right: 0 })
          .height(fx(42))
          .layoutWeight(1)
          .onChange((v: string) => {
            this.onQueryChange(v);
          })
        if (this.query.length > 0) {
          TextLink({
            text: '清空', muted: true, onTap: () => {
              this.query = '';
              this.serverDrugs = [];
            }
          })
        }
      }
      .width('100%')
      .padding({ left: fx(16), right: fx(6) })
      .backgroundColor(C.GRAY)
      .borderRadius(999)

      if (this.query.trim().length === 0) {
        Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
          ForEach(this.quickPicks, (k: string) => {
            Text(k)
              .fontSize(fx(14))
              .fontWeight(FontWeight.Medium)
              .fontColor(C.PRIMARY_DK)
              .backgroundColor(C.TINT)
              .borderRadius(999)
              .padding({ left: fx(12), right: fx(12), top: fx(7), bottom: fx(7) })
              .margin({ right: fx(8), bottom: fx(8) })
              .onClick(() => {
                this.query = k;
              })
          }, (k: string) => `q-${k}`)
        }
        .width('100%')
      } else if (this.localHits().length === 0 && this.extraHits().length === 0) {
        Text('药库里没找到，可以在上面“药品名称”里直接填写')
          .fontSize(fx(14))
          .fontColor(C.MUTED)
          .width('100%')
      } else {
        Column() {
          ForEach(this.localHits(), (d: DrugInfo, idx: number) => {
            this.pickRow(d, idx === this.localHits().length - 1 && this.extraHits().length === 0)
          }, (d: DrugInfo) => `sr-${d.name}`)
          ForEach(this.extraHits(), (d: DrugInfo, idx: number) => {
            this.pickRow(d, idx === this.extraHits().length - 1)
          }, (d: DrugInfo) => `sv-${d.name}`)
        }
        .width('100%')
      }

      Row() {
        TextLink({
          text: '读取已传到手机里的照片', icon: 'refresh', muted: true, onTap: () => {
            this.importAndRecognize();
          }
        })
      }
      .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ top: fx(10), bottom: fx(8) })
    .border({ width: { bottom: 0.8 }, color: { bottom: C.LINE } })
  }

  // 两行安静的动作:“手动输入药名”(打一两个字弹出完整药名,或按类别找)和“问助手这药怎么吃”
  @Builder
  actionCard() {
    WhiteCard({ list: true }) {
      RowItem({
        icon: 'search',
        title: '手动输入药名',
        sub: '打一两个字就会弹出完整药名',
        chevron: false,
        onTap: () => {
          this.showManual = !this.showManual;
        }
      }) {
        Ic({ name: this.showManual ? 'down' : 'right', sz: fx(18), color: C.CHEV, sw: 2.2 })
      }
      if (this.showManual) {
        this.manualBody()
      }
      RowItem({
        icon: 'spark',
        title: '问助手这药怎么吃',
        sub: this.askSub(),
        last: true,
        onTap: () => {
          // 药名还是空的:先说一声该做什么,不然点了没反应
          if (this.name.trim().length === 0) {
            Notice.toast(this.getUIContext(), '先拍一下药盒，或填上药名，助手才知道您问的是哪种药', 2400);
            return;
          }
          this.askAi();
        }
      })
    }
  }

  // 当前填的这种药在药库里的记录(认出来的、手动选的,或者手填的药名正好对得上)。药库没有、或者没有忌口记录返回 null
  private dietInfo(): DrugInfo | null {
    if (this.hits.length > 0 && this.hits[0].info !== null && this.hits[0].info.avoidLevel > 0) {
      return this.hits[0].info;
    }
    const byName: DrugInfo | null = DrugDB.find(this.name);
    return byName !== null && byName.avoidLevel > 0 ? byName : null;
  }

  // 这种药的忌口:认出药名之后出现,保存前先扫一眼"千万不要"和"这些要忌";点"看全部"进忌口页
  @Builder
  dietCard() {
    if (this.dietInfo() !== null) {
      WhiteCard() {
        Row({ space: fx(8) }) {
          Ic({ name: 'warn', sz: fx(18), color: C.ORANGE_TX, sw: 2.4 })
          Text('吃这种药要忌口')
            .fontSize(fx(17))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.TEXT)
            .layoutWeight(1)
          TextLink({
            text: '看全部', onTap: () => {
              const p: DietParams = { name: this.dietInfo() !== null ? (this.dietInfo() as DrugInfo).name : '', food: '' };
              router.pushUrl({ url: 'pages/DietPage', params: p });
            }
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .padding({ top: fx(4), bottom: fx(2) })
        DietList({ info: this.dietInfo(), avoidOnly: true })
      }
    }
  }

  // 页面主体:外面套一层适配外框,平板上按手机版式等比放大(见下面的 build)
  @Builder
  pageBody() {
    // 光晕只有 220 高、按贴着页面顶部画的,所以 Stack 写明顶部对齐(默认是居中,会把光晕放到屏幕中部)
    Stack({ alignContent: Alignment.Top }) {
      Glow()
      Column() {
        AddMedNavBar({
          title: '添加药品', onTap: () => {
            router.back();
          }
        })
          .width('100%')
          .padding({ left: fx(16), right: fx(16), top: fx(10), bottom: fx(6) })

        // 主滚动内容区
        Scroll() {
          Column({ space: fx(14) }) {
            if (Fit.isLg(this.areaW)) {
              // 宽屏(电脑 / 平板横屏):左边拍药盒 + 手动输入 / 问助手,右边填表单
              Row({ space: fx(14) }) {
                Column({ space: fx(14) }) {
                  this.photoBlock()
                  this.actionCard()
                  this.dietCard()
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                Column() {
                  this.formCard()
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')
              .alignItems(VerticalAlign.Top)
            } else {
              this.photoBlock()
              this.formCard()
              this.actionCard()
              this.dietCard()
            }
          }
          .width('100%')
          .padding({ left: fx(16), right: fx(16), top: fx(4), bottom: fx(20) })
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .align(Alignment.Top)

        // 底部:错误提示 + 这一屏唯一的主按钮
        Column({ space: fx(10) }) {
          if (this.err.length > 0) {
            Row({ space: fx(6) }) {
              Ic({ name: 'warn', sz: fx(16), color: C.SOS_TX, sw: 2.4 })
              Text(this.err)
                .fontSize(fx(14))
                .fontColor(C.SOS_TX)
                .lineHeight(fx(20))
                .layoutWeight(1)
            }
            .width('100%')
            .padding({ left: fx(4), right: fx(4) })
          }
          AddMedPrimaryBtn({
            label: this.name.trim().length > 0 ? '保存到药箱' : '请先拍药盒，或填写药名',
            icon: 'check',
            canSave: this.name.trim().length > 0,
            onTap: () => {
              this.save();
            }
          })
        }
        .width('100%')
        .padding({ left: fx(16), right: fx(16), top: fx(8), bottom: fx(16) })
      }
      .width('100%')
      .height('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C.BG)
  }

  build() {
    Column() {
      // 宽屏(平板 / 电脑):左边是主界面那条侧边导航,这一页的内容居中限宽;手机上就是原来的整页
      FitFrame() {
        SubPage({
          maxW: 1040,
          items: this.role === 'family' ? FAMILY_NAV : ELDER_NAV,
          role: this.role,
          name: this.role === 'family' ? Store.familyName() : Store.elderName(),
          onPick: (idx: number): void => {
            goMainTab(this.role, idx);
          },
          content: (): void => {
            this.pageBody();
          }
        })
      }
    }
    .width('100%')
    .height('100%')
  }
}
