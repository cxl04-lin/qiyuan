// 测血压(亮色版):把血压计上的两个数字填进来(高压 / 低压),心率可以不填;保存后这一页当场显示结果。
// 体温这一项已经去掉了(2026-12-16 用户要求):不再录入,也不再显示。
// 2026-12-17 加了蓝牙血压计(common/BleBp):点“连接”后读数自动填进 sys / dia / hr,再由使用者核对、点保存(和手填走的是同一个 save())。
//   · 标准协议的血压计(A&D 这类):搜到 → 连上 → 测完自动填;
//   · 米家智能电子血压计(用户买的这台):不连接,页面开着监听最多 3 分钟,测完它广播读数,这里解开自动填(要绑定一次,见 BpBind)。
// 保存走 Store.addRecord:偏高照旧生成"关注"告警通知家人,数据同步到家人端。
// 页面上只显示使用者填的数字和真实的判定结果,没有写死的演示数据。
import { router, window } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { C, fx, gBrand, shBtn, shNone } from '../common/Theme';
import { Store } from '../common/Store';
import { DayLog } from '../common/Model';
import { Ic } from '../common/Ui';
import { Notice } from '../common/Notice';
import { Fit, FitFrame } from '../common/Fit';
import { CircleBtn, Glow, Pill, St, Tile, WhiteCard } from '../common/Kit';
import { goMainTab, SubPage } from '../common/Dash';
import { NAV_ITEMS as ELDER_NAV } from './ElderMain';
import { NAV_ITEMS as FAMILY_NAV } from './FamilyMain';
import { BpBle, BpCbs, BlePeer, BpReading } from '../common/BleBp';
import { BpBind } from '../common/BpBind';
import { MI_PID_BPX1 } from '../common/MiBeacon';

@Entry
@Component
struct MeasureVitals {
  @StorageLink('role') role: string = 'elder';
  @StorageLink('fitAreaW') areaW: number = 0;    // 页面可用宽度(vp):宽屏上左边填数字、右边连血压计(FitFrame 量到尺寸后写进来)
  @State sys: string = '';
  @State dia: string = '';
  @State hr: string = '';
  @State err: string = '';
  @State saved: boolean = false;      // 保存后这一页改成显示结果
  @State savedAt: string = '';
  @State rSys: number = 0;
  @State rDia: number = 0;
  @State rHr: number = 0;             // 0 = 没填
  @State rAbn: boolean = false;
  @State bars: DayLog[] = [];         // 最近 7 次收缩压(结果页的小柱状图)
  // 蓝牙血压计:点“连接”才开始搜,平时不开蓝牙
  @State bpStatus: string = '';       // 连接状态那一行字;'' = 还没开始
  @State bpBusy: boolean = false;     // 正在找 / 正在连 / 正在等读数
  @State bpLinked: boolean = false;
  @State bpPeers: BlePeer[] = [];     // 搜到的设备(像血压计的在前,最多 8 台)
  @State bpBound: boolean = false;    // 米家血压计绑定了密钥(绑了就改成一直听广播)
  @State showBind: boolean = false;   // 绑定弹层
  @State bindMac: string = '';
  @State bindKey: string = '';
  @State bindErr: string = '';
  private awake: boolean = false;     // 屏幕常亮开着没有

  aboutToAppear(): void {
    Store.init();
    this.loadBind();
  }

  aboutToDisappear(): void {
    // 离开这一页就停掉扫描、断开血压计、恢复屏幕超时
    BpBle.release();
    this.keepAwake(false);
  }

  // ---------- 蓝牙血压计 ----------
  // 米家血压计的绑定信息(地址 + 密钥)交给蓝牙模块;绑过密钥的,页面按"一直听广播"的方式工作
  private loadBind(): void {
    const mac: string = BpBind.mac();
    const key: string = BpBind.key();
    this.bpBound = BpBind.ready();
    BpBle.setMiBind(mac, key);
  }

  private bpCbs(): BpCbs {
    const cbs: BpCbs = {
      onFound: (peers: BlePeer[]): void => {
        // 绑定了米家血压计时是在等它的读数,别的蓝牙设备(耳机、电脑)不列出来,免得把数字挤到下面去
        this.bpPeers = peers.filter((p: BlePeer): boolean => !this.bpBound || p.bpx1 || p.std).slice(0, 8);
      },
      onStatus: (s: string): void => {
        this.bpStatus = s;
        this.bpBusy = this.listening(s);
        this.bpLinked = BpBle.linked;
        // 开始连某一台了,设备清单就收起来
        if (s.indexOf('正在连接') === 0) {
          this.bpPeers = [];
        }
        if (!this.bpBusy) {
          this.keepAwake(false);
        }
      },
      onReading: (r: BpReading): void => {
        // 读数只负责填进来,保存还是让使用者点(数字要和血压计屏幕上对得上)
        this.sys = `${r.sys}`;
        this.dia = `${r.dia}`;
        this.hr = r.hr > 0 ? `${r.hr}` : '';
        this.err = '';
        this.bpBusy = false;
        this.bpPeers = [];
        Notice.toast(this.getUIContext(),
          `血压计测得 ${r.sys}/${r.dia}${r.hr > 0 ? `，脉率 ${r.hr}` : ''}，核对后点保存`, 3200);
        if (r.irregular) {
          Notice.toast(this.getUIContext(), '血压计提示这次有心律不齐，建议休息一会儿再测一次', 4200);
        }
      },
      onMac: (mac: string): void => {
        // 从心跳广播里认出了血压计的地址:记下来,以后一开机就能解
        BpBind.setMac(mac);
        this.bindMac = mac;
      },
      onNeedBind: (reason: string): void => {
        this.bpBusy = false;
        this.bpPeers = [];
        this.openBind(reason === 'decrypt' ? '密钥解不开这台血压计的读数，请核对后重新填' : '');
      }
    };
    return cbs;
  }

  // 这一行的状态是不是"还在找 / 还在等"。按钮此时要显示"停止"(2026-12-17 真机上:等读数时按钮还写着"连接",用户又点了一下,监听被重新开始)
  private listening(s: string): boolean {
    return s.indexOf('正在') === 0 || s.indexOf('已找到血压计') === 0 || s.indexOf('血压计报的数不像血压') === 0;
  }

  // 听广播的时候屏幕别灭:血压计只在测完的一两秒内广播,这一页得一直在屏上
  private keepAwake(on: boolean): void {
    if (on === this.awake) {
      return;
    }
    const ctx = this.getUIContext().getHostContext();
    if (ctx === undefined) {
      return;
    }
    this.awake = on;
    window.getLastWindow(ctx).then((w: window.Window): void => {
      w.setWindowKeepScreenOn(on);
    }).catch((): void => {
      this.awake = false;
    });
  }

  // 点“连接”:先要蓝牙权限(第一次弹系统授权框)、看蓝牙开没开。
  //   · 绑定了米家血压计:听广播最多 3 分钟,期间按血压计的按钮测,测完自动填;
  //   · 没绑定:找 20 秒。标准协议的血压计直接连上;找到米家血压计就提示先绑定;别的设备列出来让使用者点。
  // 正在找 / 正在连 / 正在等读数时再点 = 停
  private async bpToggle(): Promise<void> {
    if (this.bpBusy || this.bpLinked) {
      this.stopBle();
      return;
    }
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const ok: boolean = await BpBle.ensurePerm(ctx);
    if (!ok) {
      this.bpStatus = '没有蓝牙权限。请在系统设置里允许颐安守护使用蓝牙';
      return;
    }
    if (!BpBle.btOn()) {
      this.bpStatus = '手机蓝牙没开。下拉通知栏打开蓝牙，再点一次';
      return;
    }
    this.loadBind();
    this.bpPeers = [];
    this.bpStatus = '';
    if (this.bpBound) {
      this.keepAwake(true);
      BpBle.scan(180, true, this.bpCbs());
    } else {
      BpBle.scan(20, true, this.bpCbs());
    }
  }

  private stopBle(): void {
    BpBle.release();
    this.keepAwake(false);
    this.bpBusy = false;
    this.bpLinked = false;
    this.bpStatus = '';
    this.bpPeers = [];
  }

  // 清单里点了一台。米家血压计是听广播的,点了 = 绑定了就开始听、没绑定就去绑定
  private bpPick(p: BlePeer): void {
    if (p.bpx1) {
      this.bpPeers = [];
      this.bpStatus = '';
      if (this.bpBound) {
        this.bpToggle();
      } else {
        this.openBind('');
      }
      return;
    }
    BpBle.stopScan();
    this.bpBusy = false;
    this.bpPeers = [];
    BpBle.connect(p.id, p.name);
  }

  // ---------- 绑定米家血压计 ----------
  private openBind(err: string): void {
    this.bindMac = BpBind.mac();
    this.bindKey = BpBind.key();
    this.bindErr = err;
    this.showBind = true;
  }

  // 地址可以空着(开着血压计等一帧心跳就能自动认出来),密钥必须是 32 位十六进制
  private canBind(): boolean {
    const macOk: boolean = this.bindMac.replace(/[^0-9a-fA-F]/g, '').length === 0
      || this.bindMac.replace(/[^0-9a-fA-F]/g, '').length === 12;
    return macOk && this.bindKey.replace(/[^0-9a-fA-F]/g, '').length === 32;
  }

  private saveBind(): void {
    if (!this.canBind()) {
      this.bindErr = '密钥要填 32 位字母数字（0–9、a–f），地址是 6 段或者先空着';
      return;
    }
    BpBind.set(this.bindMac, this.bindKey);
    this.showBind = false;
    this.loadBind();
    this.bpStatus = '绑定好了。点“连接”开始等血压计的读数';
  }

  private clearBind(): void {
    BpBind.clear();
    this.showBind = false;
    this.loadBind();
    this.bindMac = '';
    this.bindKey = '';
    this.bpStatus = '已解除绑定';
  }

  // 搜到的设备在页面上叫什么:有名字用名字,没有名字就用地址后 4 位
  private peerName(p: BlePeer): string {
    if (p.name.length > 0) {
      return p.name;
    }
    return '未命名设备 ' + p.id.replace(/:/g, '').slice(-4);
  }

  private canSave(): boolean {
    return this.sys.trim().length > 0 && this.dia.trim().length > 0;
  }

  // 填的数合不合理。返回 '' = 可以保存,否则是给使用者看的原因
  private check(): string {
    if (this.sys.trim().length === 0 || this.dia.trim().length === 0) {
      return '请把血压计上的高压和低压都填进来';
    }
    const s: number = Number(this.sys);
    const d: number = Number(this.dia);
    if (!(s >= 60 && s <= 250)) {
      return '高压一般在 60～250 之间，请对照血压计再填一次';
    }
    if (!(d >= 40 && d <= 150)) {
      return '低压一般在 40～150 之间，请对照血压计再填一次';
    }
    if (s <= d) {
      return '高压应该比低压大，请看一下是不是填反了';
    }
    return '';
  }

  private save(): void {
    const why: string = this.check();
    if (why.length > 0) {
      this.err = why;
      return;
    }
    const s: number = Number(this.sys);
    const d: number = Number(this.dia);
    const h: number = Number(this.hr);
    // 心率没填、或者填得离谱:不记这一项(0 = 没测),不替使用者编一个数
    const hrV: number = (this.hr.trim().length > 0 && h >= 30 && h <= 220) ? h : 0;
    this.rSys = s;
    this.rDia = d;
    this.rHr = hrV;
    this.err = '';
    this.rAbn = Store.addRecord(s, d, hrV);
    this.bars = Store.recentLogs(7);
    this.savedAt = Store.nowHM();
    this.saved = true;
    // 偏高时 addRecord 已经生成"关注"告警通知家人;这里再口头说一声
    if (this.rAbn) {
      Notice.toast(this.getUIContext(), '血压偏高，已提醒家人留意', 2600);
    }
  }

  private finish(): void {
    router.back();
  }

  // 偏高线画在哪个值上(和设置里的血压预警标准一致)
  private thVal(): number {
    return ((AppStorage.get('thStd') as boolean) ?? true) ? 140 : 135;
  }

  private btnBg(enabled: boolean): LinearGradientOptions {
    if (enabled) {
      return gBrand();
    }
    return { angle: 135, colors: [[C.CHEV, 0], [C.DOT_OFF, 1]] };
  }

  // 收缩压 100~175 映射到柱高 8~96(图高 96)
  private barH(sys: number): number {
    const t: number = Math.max(0, Math.min(1, (sys - 100) / 75));
    return Math.round(fx(8) + t * fx(88));
  }

  private thY(): number {
    const t: number = Math.max(0, Math.min(1, (this.thVal() - 100) / 75));
    return fx(96) - Math.round(fx(8) + t * fx(88));
  }

  private advice(): string {
    return this.rAbn ? '静坐 5 分钟后可以再测一次' : '血压正常，继续保持';
  }

  // 高压 / 低压:大号数字,点一下弹数字键盘直接填。
  // 两个框各写一遍,是因为文字要用 $$ 双向绑定,血压计读数来了才能自动填进去(这个 SDK 的输入框控制器没有写入文字的方法)
  @Builder
  bpField(label: string, hi: boolean) {
    Column() {
      Text(label)
        .fontSize(fx(14))
        .fontWeight(FontWeight.Bold)
        .fontColor(C.MUTED)
      if (hi) {
        TextInput({ placeholder: '---', text: $$this.sys })
          .type(InputType.Number)
          .maxLength(3)
          .fontSize(fx(56))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.BP_TX)
          .placeholderColor(C.DOT_OFF)
          .placeholderFont({ size: fx(40), weight: FontWeight.Bold })
          .textAlign(TextAlign.Center)
          .caretColor(C.BP)
          .backgroundColor(Color.Transparent)
          .padding(0)
          .height(fx(74))
          .onChange(() => {
            this.err = '';
          })
      } else {
        TextInput({ placeholder: '---', text: $$this.dia })
          .type(InputType.Number)
          .maxLength(3)
          .fontSize(fx(56))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.TEXT)
          .placeholderColor(C.DOT_OFF)
          .placeholderFont({ size: fx(40), weight: FontWeight.Bold })
          .textAlign(TextAlign.Center)
          .caretColor(C.BP)
          .backgroundColor(Color.Transparent)
          .padding(0)
          .height(fx(74))
          .onChange(() => {
            this.err = '';
          })
      }
      Column()
        .width('100%')
        .height(3)
        .borderRadius(2)
        .backgroundColor(hi ? C.BP : '#D5DCE8')
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Center)
  }

  // 可选的心率:一行一个字段,值靠右,后面跟单位
  @Builder
  hrField() {
    Row() {
      Text('脉率')
        .fontSize(fx(15))
        .fontWeight(FontWeight.Bold)
        .fontColor(C.MUTED)
        .flexShrink(0)
      TextInput({ placeholder: '可不填', text: $$this.hr })
        .type(InputType.Number)
        .maxLength(3)
        .fontSize(fx(17))
        .fontWeight(FontWeight.Bold)
        .fontColor(C.TEXT)
        .placeholderColor(C.MUTED)
        .placeholderFont({ size: fx(15) })
        .textAlign(TextAlign.End)
        .backgroundColor(Color.Transparent)
        .padding(0)
        .height(fx(46))
        .layoutWeight(1)
        .onChange((v: string) => {
          this.hr = v;
        })
      Text('次/分')
        .fontSize(fx(15))
        .fontWeight(FontWeight.Bold)
        .fontColor(C.MUTED)
        .margin({ left: fx(6) })
        .flexShrink(0)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .constraintSize({ minHeight: fx(50) })
    .border({ width: { bottom: 0.8 }, color: { bottom: C.LINE } })
  }

  // 最近 7 次收缩压:偏高的柱子是琥珀色,最右一根(刚存的这次)是血压蓝,虚线是偏高线
  @Builder
  bar7() {
    Stack({ alignContent: Alignment.Bottom }) {
      Row({ space: fx(8) }) {
        ForEach(this.bars, (d: DayLog, idx: number) => {
          Column()
            .layoutWeight(1)
            .height(this.barH(d.sys))
            .borderRadius({ topLeft: fx(3), topRight: fx(3) })
            .backgroundColor(idx === this.bars.length - 1 ? C.BP : (Store.abnormal(d.sys, d.dia) ? C.WARN_BAR : C.BAR_BG))
        }, (d: DayLog) => `b-${d.day}`)
      }
      .width('100%')
      .height(fx(96))
      .alignItems(VerticalAlign.Bottom)

      Column()
        .width('100%')
        .height(0)
        .border({ width: { top: 1.5 }, color: { top: C.WARN_BAR }, style: { top: BorderStyle.Dashed } })
        .position({ x: 0, y: this.thY() })
    }
    .width('100%')
    .height(fx(96))
  }

  // 底部唯一的实心主按钮(保存 / 完成)。还不能保存时是灰底,点了照样走 save(),由它给出提示
  @Builder
  primaryBtn(label: string, enabled: boolean) {
    Row({ space: fx(8) }) {
      Ic({ name: 'check', sz: fx(24), color: C.WHITE, sw: 2.6 })
      Text(label)
        .fontSize(fx(21))
        .fontWeight(FontWeight.Bold)
        .fontColor(C.WHITE)
        .maxLines(1)
    }
    .width('100%')
    .height(fx(58))
    .justifyContent(FlexAlign.Center)
    .borderRadius(999)
    .linearGradient(this.btnBg(enabled))
    .shadow(enabled ? shBtn() : shNone())
    .onClick(() => {
      if (this.saved) {
        this.finish();
      } else {
        this.save();
      }
    })
  }

  @Builder
  navBar() {
    Row({ space: fx(10) }) {
      Column({ space: fx(2) }) {
        Text('测血压')
          .fontSize(fx(26))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.TEXT)
        Text(this.saved ? `今天 ${this.savedAt} · 已保存`
          : (this.bpBound ? '点“连接”等血压计自动传，或者把数字填进来' : '量完后，把血压计上的两个数字填进来'))
          .fontSize(fx(14))
          .fontColor(C.MUTED)
          .maxLines(1)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      CircleBtn({
        icon: 'x', kind: 'white', d: 40, onTap: () => {
          router.back();
        }
      })
    }
    .width('100%')
    .padding({ left: fx(16), right: fx(16), top: fx(10), bottom: fx(6) })
    .alignItems(VerticalAlign.Center)
  }

  // 没开始连接时状态那一行写什么
  private bpHint(): string {
    if (this.bpStatus.length > 0) {
      return this.bpStatus;
    }
    if (this.bpBound) {
      return '点“连接”后开始等米家血压计，按它的按钮测，测完自动填进来';
    }
    return '标准蓝牙血压计（如 A&D）开机后点“连接”，测完自动填进来';
  }

  // 连蓝牙血压计:一行入口(图标块 + 标题 + 状态,右边一个小按钮),下面是搜到的设备,点一台就连它
  @Builder
  bleCard() {
    WhiteCard() {
      Column({ space: fx(10) }) {
        Row({ space: fx(12) }) {
          Tile({ icon: 'bt' })
          Column({ space: fx(2) }) {
            Text('用血压计直接传')
              .fontSize(fx(17))
              .fontWeight(FontWeight.Bold)
              .fontColor(C.TEXT)
              .maxLines(1)
            Text(this.bpHint())
              .fontSize(fx(13))
              .fontColor(this.bpLinked ? C.OK : C.MUTED)
              .maxLines(3)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          Pill({
            label: this.bpBusy ? '停止' : (this.bpLinked ? '断开' : '连接'),
            icon: this.bpBusy || this.bpLinked ? 'x' : 'bt',
            kind: this.bpBusy || this.bpLinked ? 'line' : 'brand',
            small: true,
            onTap: (): void => {
              this.bpToggle();
            }
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        // 米家血压计的绑定入口:绑了显示"已绑定 / 修改",没绑显示"先绑定"(不用等扫到血压计才能进绑定弹层)
        Row({ space: fx(6) }) {
          Ic({ name: this.bpBound ? 'checkc' : 'info', sz: fx(15), color: this.bpBound ? C.OK : C.MUTED, sw: 2.2 })
          Text(this.bpBound ? '已绑定米家血压计' : '用的是米家血压计？要先绑定一次')
            .fontSize(fx(13))
            .fontWeight(FontWeight.Medium)
            .fontColor(C.MUTED)
            .layoutWeight(1)
          Text(this.bpBound ? '修改' : '绑定')
            .fontSize(fx(13))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.PRIMARY)
            .onClick(() => {
              this.openBind('');
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        ForEach(this.bpPeers, (p: BlePeer) => {
          Row({ space: fx(10) }) {
            Text(this.peerName(p))
              .fontSize(fx(15))
              .fontWeight(FontWeight.Bold)
              .fontColor(C.TEXT)
              .maxLines(1)
              .layoutWeight(1)
            Text(p.std ? '标准血压协议' : (p.bpx1 ? (this.bpBound ? '米家 · 听广播' : '米家 · 点这里绑定') : `信号 ${p.rssi}`))
              .fontSize(fx(13))
              .fontWeight(FontWeight.Medium)
              .fontColor(p.std || p.bpx1 ? (p.std ? C.OK : C.PRIMARY) : C.MUTED)
              .flexShrink(0)
            Ic({ name: 'right', sz: fx(16), color: C.CHEV, sw: 2.4 })
          }
          .width('100%')
          .padding({ top: fx(10), bottom: fx(10) })
          .border({ width: { top: 0.8 }, color: { top: C.LINE } })
          .alignItems(VerticalAlign.Center)
          .onClick(() => {
            this.bpPick(p);
          })
        }, (p: BlePeer) => p.id)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: fx(16), right: fx(16), top: fx(14), bottom: fx(14) })
    }
  }

  // 保存前:填数字(先连血压计,再填数字)
  @Builder
  fillBody() {
    this.bleCard()
    this.inputCards()
  }

  // 填数字的几张卡:高压 / 低压、脉率,和最下面的一句提示(宽屏上它们在左边一栏,血压计在右边)
  @Builder
  inputCards() {
    WhiteCard() {
      Row({ space: fx(12) }) {
        this.bpField('高压（收缩压）', true)
        this.bpField('低压（舒张压）', false)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
      .padding({ left: fx(16), right: fx(16), top: fx(18), bottom: fx(24) })
    }

    WhiteCard() {
      Column() {
        this.hrField()
      }
      .width('100%')
      .padding({ left: fx(16), right: fx(16) })
    }

    Text('坐稳、手臂放松，量完再填；保存后会自动告诉家人')
      .fontSize(fx(14))
      .fontColor(C.MUTED)
      .textAlign(TextAlign.Center)
      .width('100%')
  }

  // 保存后:当场出结果
  @Builder
  resultBody() {
    WhiteCard() {
      Column({ space: fx(8) }) {
        Row({ space: fx(6) }) {
          Text(`${this.rSys}`)
            .fontSize(fx(64))
            .fontWeight(FontWeight.Bold)
            .fontColor(this.rAbn ? C.ORANGE_TX : C.BP_TX)
          Text('/')
            .fontSize(fx(64))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.CHEV)
          Text(`${this.rDia}`)
            .fontSize(fx(64))
            .fontWeight(FontWeight.Bold)
            .fontColor(this.rAbn ? C.ORANGE_TX : C.BP_TX)
          Text('mmHg')
            .fontSize(fx(15))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.MUTED)
            .margin({ bottom: fx(10) })
        }
        .alignItems(VerticalAlign.Bottom)

        Row({ space: fx(8) }) {
          St({ text: this.rAbn ? '偏高' : '正常', kind: this.rAbn ? 'warn' : 'ok' })
          Text(this.advice())
            .fontSize(fx(15))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.MUTED)
        }
        .alignItems(VerticalAlign.Center)

        // 心率:填了才显示数字,没填写"没测"
        Row() {
          Text('脉率')
            .fontSize(fx(15))
            .fontWeight(FontWeight.Bold)
            .fontColor(C.MUTED)
          Text(this.rHr > 0 ? `${this.rHr}` : '没测')
            .fontSize(fx(19))
            .fontWeight(FontWeight.Bold)
            .fontColor(this.rHr > 0 ? C.TEXT : C.DOT_OFF)
            .margin({ left: fx(4) })
        }
        .width('100%')
        .margin({ top: fx(4), bottom: fx(4) })
        .padding({ top: fx(12) })
        .border({ width: { top: 0.8 }, color: { top: C.LINE } })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: fx(16), right: fx(16) })
    }

    WhiteCard() {
      Column({ space: fx(8) }) {
        Row() {
          Column({ space: fx(1) }) {
            Text('最近 7 次收缩压')
              .fontSize(fx(19))
              .fontWeight(FontWeight.Bold)
              .fontColor(C.TEXT)
            Text(`虚线是 ${this.thVal()} 偏高线`)
              .fontSize(fx(13))
              .fontColor(C.MUTED)
              .maxLines(1)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
        }
        .width('100%')
        .margin({ bottom: fx(6) })

        this.bar7()
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }

    Row({ space: fx(6) }) {
      Ic({ name: 'checkc', sz: fx(18), color: C.OK, sw: 2.4 })
      Text(this.rAbn ? '已记入健康数据，偏高的情况已告诉家人' : '已记入健康数据，并同步给家人')
        .fontSize(fx(15))
        .fontWeight(FontWeight.Bold)
        .fontColor(C.OK)
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
  }

  // 绑定米家血压计:填一次密钥(使用者自己小米账号里这台设备的 bindkey,32 位);设备地址多数时候能从血压计的广播里自动认出来,所以可以空着
  @Builder
  bindOverlay() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('rgba(12,20,44,0.55)')
        .onClick(() => {
          this.showBind = false;
        })
      Column() {
        WhiteCard() {
          Column({ space: fx(12) }) {
            Text('绑定米家血压计')
              .fontSize(fx(20))
              .fontWeight(FontWeight.Bold)
              .fontColor(C.TEXT)
            Text('密钥是你小米账号里这台血压计的 bindkey（32 位字母数字）。设备地址可以空着：开着血压计等几秒，App 会自己认出来。')
              .fontSize(fx(13))
              .fontColor(C.MUTED)
              .lineHeight(fx(19))
            TextInput({ placeholder: '设备地址（可不填），如 98:17:1A:80:78:52', text: $$this.bindMac })
              .fontSize(fx(15))
              .fontColor(C.TEXT)
              .placeholderColor(C.MUTED)
              .placeholderFont({ size: fx(13) })
              .backgroundColor(C.GRAY)
              .borderRadius(12)
              .height(fx(46))
              .onChange(() => {
                this.bindErr = '';
              })
            TextInput({ placeholder: '密钥，32 位字母数字', text: $$this.bindKey })
              .fontSize(fx(15))
              .fontColor(C.TEXT)
              .placeholderColor(C.MUTED)
              .placeholderFont({ size: fx(13) })
              .backgroundColor(C.GRAY)
              .borderRadius(12)
              .height(fx(46))
              .onChange(() => {
                this.bindErr = '';
              })
            if (this.bindErr.length > 0) {
              Text(this.bindErr)
                .fontSize(fx(13))
                .fontColor(C.SOS_TX)
                .lineHeight(fx(19))
            }
            Row({ space: fx(10) }) {
              if (this.bpBound) {
                Pill({
                  label: '解除绑定', kind: 'line', small: true,
                  onTap: (): void => {
                    this.clearBind();
                  }
                })
              }
              Blank()
              Pill({
                label: '取消', kind: 'line', small: true,
                onTap: (): void => {
                  this.showBind = false;
                }
              })
              Pill({
                label: '保存', kind: 'brand', small: true, icon: 'check',
                onTap: (): void => {
                  this.saveBind();
                }
              })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
        }
      }
      .width('88%')
      .constraintSize({ maxWidth: fx(560) })
    }
    .width('100%')
    .height('100%')
  }

  // 页面主体:外面套一层适配外框,平板上按手机版式等比放大(见下面的 build)
  @Builder
  pageBody() {
    // 光晕只有 220 高、按贴着页面顶部画的,所以 Stack 写明顶部对齐(默认是居中,会把光晕放到屏幕中部)
    Stack({ alignContent: Alignment.Top }) {
      Glow()
      Column() {
        this.navBar()

        // 主滚动内容区
        Scroll() {
          Column({ space: fx(14) }) {
            if (this.saved) {
              this.resultBody()
            } else if (Fit.isLg(this.areaW)) {
              // 宽屏(电脑 / 平板横屏):左边填数字,右边连血压计
              Row({ space: fx(14) }) {
                Column({ space: fx(14) }) {
                  this.inputCards()
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                Column() {
                  this.bleCard()
                }
                .width(fx(400))
              }
              .width('100%')
              .alignItems(VerticalAlign.Top)
            } else {
              this.fillBody()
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
          this.primaryBtn(this.saved ? '完成' : '保存', this.saved || this.canSave())
        }
        .width('100%')
        .padding({ left: fx(16), right: fx(16), top: fx(8), bottom: fx(16) })
      }
      .width('100%')
      .height('100%')

      // 绑定米家血压计的弹层,盖在整个页面上
      if (this.showBind) {
        this.bindOverlay()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C.BG)
  }

  build() {
    Column() {
      // 宽屏(平板 / 电脑):左边是主界面那条侧边导航,这一页的内容居中限宽(填数字时宽一点,放得下两栏);手机上就是原来的整页
      FitFrame() {
        SubPage({
          maxW: this.saved ? 860 : 1040,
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
