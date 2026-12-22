// 登录页(知音方案):顶部伙伴问候 + 账号验证卡 + 守护老人建档卡 + 隐私协议 + 品牌色胶囊主按钮
// 保留全部鉴权/后台留痕/麦克风权限逻辑,通过后进入角色选择页(Index)
// 验证码以"收到短信"的形式提醒:页面顶部横幅(可一键填入)+ 系统通知中心
// 亮色版:浅色底(C.BG)+ 页面顶部彩色光晕,白卡片圆角 24、中性淡影,输入框和按钮都是胶囊,主按钮用品牌蓝渐变
import { router } from '@kit.ArkUI';
import { C, Dim, fx, gBrand, shBtn, shCard } from '../common/Theme';
import { Notice, NoticeData } from '../common/Notice';
import { Phone } from '../common/Phone';
import { Store } from '../common/Store';
import { Persist } from '../common/Persist';
import { DrugServer } from '../common/DrugServer';
import { Ic, Orb, Tag } from '../common/Ui';
import { Glow } from '../common/Kit';
import { Fit, FitFrame } from '../common/Fit';

@Entry
@Component
struct Login {
  @State phone: string = '';
  @State code: string = '';
  @State agree: boolean = false;
  @State err: string = '';
  @State sent: boolean = false;
  @State counting: number = 0;
  @State realCode: string = '';          // 本次下发的4位验证码
  @State nameInput: string = '';         // 守护老人真实姓名(现场录入)
  @State ageInput: string = '72';        // 守护老人年龄
  @State elderPhoneInput: string = '';   // 老人手机号(选填):家人端"打电话"时拨打这个号码
  @State isFemale: boolean = true;       // 称谓选择: true=奶奶, false=爷爷
  @State liveAlone: boolean = true;      // 居住方式: true=独居, false=与家人同住
  @State famRelInput: string = '女儿';    // 登录人(家人)与老人关系
  @State famNameInput: string = '';      // 登录人(家人)姓名(绑定当前手机号)
  @State autoSkipping: boolean = false;  // 已登录时直接跳角色选择页,不闪烁登录表单
  @StorageLink('fitAreaW') areaW: number = 0;    // 页面可用宽度(vp):宽屏上表单居中限宽(FitFrame 量到尺寸后写进来)
  private readonly relOptions: string[] = ['女儿', '儿子', '配偶', '其他'];
  private timerId: number = -1;

  aboutToAppear(): void {
    Store.init();
    Notice.attach(this.getUIContext());   // 本页的提示(含验证码短信横幅)从页面顶部弹出
    // 只有首次登录(或主动退出登录后)才展示建档登录页;后续打开直接进角色选择页
    if (Persist.isLoggedIn()) {
      this.autoSkipping = true;
      router.replaceUrl({ url: 'pages/Index' });
      return;
    }
    // 之前填过老人手机号则回显
    this.elderPhoneInput = Phone.elderNumber();
    const savedPhone: string = Store.loginPhone();
    const savedName: string = (AppStorage.get('elderName') as string) ?? '';
    // 已有真实登录记录时回显,首次全新打开保持留白等待现场录入
    this.nameInput = (savedPhone.length > 0 && savedName.length > 0) ? savedName : '';
    this.ageInput = `${(AppStorage.get('elderAge') as number) ?? 72}`;
    this.isFemale = this.nameInput.length > 0 ? this.guessIsFemale(this.nameInput) : true;
    const savedAlone: boolean | undefined = AppStorage.get<boolean>('elderLiveAlone');
    if (savedAlone !== undefined) {
      this.liveAlone = savedAlone;
    }
    const savedFamName: string = Store.familyName();
    const savedFamRel: string = Store.familyRelation();
    if (savedPhone.length > 0 && savedFamName.length > 0) {
      this.famNameInput = savedFamName;
      this.famRelInput = savedFamRel.length > 0 ? savedFamRel : '女儿';
    }
  }

  private guessIsFemale(name: string): boolean {
    if (name.includes('奶奶') || name.includes('阿姨')) {
      return true;
    }
    if (name.includes('爷爷') || name.includes('大叔')) {
      return false;
    }
    const given: string = name.length >= 2 ? name.substring(name.length - 1) : name;
    const femaleChars: string = '芳兰娟敏静丽桂英华霞秀珍琴云凤梅玲红燕艳娜琳雪莉婷慧玉萍娥媛妮婵婉媚姣妹姐嫂娘婢蓉芙蕊薇茹翠巧妍娣娅婀香杏菊芝芬芸蕾洁璐晶菲茜曼倩怡欣悦佳欢玥涵暖秋'
      + '妇女好妈姑姨婆媳姊';
    if (femaleChars.includes(given)) { return true; }
    return true;
  }

  // 根据输入姓名 + 称谓偏好生成 App 内统一显示的称谓("张桂芳" → "张奶奶"/"张爷爷")
  private elderTitle(raw: string): string {
    const n: string = raw.trim();
    if (n.length === 0) {
      return '';
    }
    const compound: string[] = ['欧阳', '司马', '诸葛', '上官', '东方', '皇甫', '公孙', '慕容', '尉迟', '长孙'];
    let sur: string = n.substring(0, 1);
    for (const s of compound) {
      if (n.startsWith(s) && n.length > s.length) {
        sur = s;
        break;
      }
    }
    return this.isFemale ? `${sur}奶奶` : `${sur}爷爷`;
  }

  private previewLabel(): string {
    const t: string = this.elderTitle(this.nameInput);
    const ageStr: string = this.ageInput.trim().length > 0 ? `${this.ageInput.trim()}岁` : '';
    const liveStr: string = this.liveAlone ? '独居' : '同住';
    if (t.length === 0) {
      return '待填写老人信息';
    }
    return ageStr.length > 0 ? `${t} · ${ageStr} · ${liveStr}` : `${t} · ${liveStr}`;
  }

  aboutToDisappear(): void {
    if (this.timerId >= 0) {
      clearInterval(this.timerId);
    }
  }

  // 申请4位验证码:优先调后台 /api/auth/send_code 留痕,离线自动降级本地随机码
  private async sendCode(): Promise<void> {
    if (this.phone.length !== 11) {
      this.err = '请输入11位手机号';
      return;
    }
    const srv = await DrugServer.sendCode(this.phone);
    this.realCode = srv.ok && srv.code.length === 4
      ? srv.code
      : `${Math.floor(1000 + Math.random() * 9000)}`;
    this.sent = true;
    this.err = '';
    this.counting = 30;
    this.timerId = setInterval(() => {
      this.counting = this.counting - 1;
      if (this.counting <= 0 && this.timerId >= 0) {
        clearInterval(this.timerId);
        this.timerId = -1;
      }
    }, 1000);

    // 验证码像"收到一条短信"一样提醒:页面顶部横幅(点「填入」直接填进验证码框,上滑或到时自动收起)
    // + 系统通知中心留档(下拉可见)。说明:这是本应用模拟的短信提醒——鸿蒙不允许第三方应用读取或
    // 发送真实短信,要收到真短信需要后台接入短信服务(见 server/server.py 的说明)
    const sms: NoticeData = Notice.make('新短信 · 1069053571',
      `【颐养四季】您的验证码为 ${this.realCode}，10分钟内有效，请勿泄露给他人。`, 'sms', '短信', 12000);
    sms.actionLabel = '填入';
    sms.onAction = (): void => {
      this.code = this.realCode;
    };
    Notice.push(sms);
  }

  private async login(): Promise<void> {
    if (!this.agree) {
      this.err = '请先阅读并同意《隐私政策》';
      return;
    }
    if (this.phone.length !== 11) {
      this.err = '请输入11位手机号';
      return;
    }
    if (!this.sent) {
      this.err = '请先获取验证码';
      return;
    }
    if (this.code !== this.realCode) {
      this.err = '验证码不正确,请查看顶部的短信提醒或通知栏';
      return;
    }
    const name: string = this.nameInput.trim();
    if (name.length === 0) {
      this.err = '请填写老人姓名';
      return;
    }
    const age: number = Number(this.ageInput);
    if (!Number.isInteger(age) || age < 40 || age > 120) {
      this.err = '年龄请填40-120之间的数字';
      return;
    }
    // 老人手机号选填;填了就必须是完整的 11 位手机号(家人端"打电话"要拨这个号码)
    const elderPhone: string = this.elderPhoneInput.trim();
    if (elderPhone.length > 0 && !/^1\d{10}$/.test(elderPhone)) {
      this.err = '老人手机号格式不正确,请填写 11 位手机号';
      return;
    }
    this.err = '';
    const prevElder: string = (AppStorage.get('elderName') as string) ?? '';
    const title: string = this.elderTitle(name);
    const famName: string = this.famNameInput.trim();
    const famRel: string = famName.length > 0 ? this.famRelInput : '';
    const authRes = await DrugServer.login(this.phone, this.code, title, age, famRel, famName);
    Persist.setLoggedIn(this.phone);
    // 先写入新老人姓名与居住方式,再做姓氏联动和联系人更新
    Persist.setElder(title, age);
    Persist.setElderPhone(elderPhone);   // 没填则保持原样(登录手机号)
    // 两台真机:后台已经有另一台手机(比如老人手机)传上来的数据时,先拿它当本机底稿,再做下面的联系人联动和上传,
    // 新登录的这台才不会拿本机的演示数据把另一台传上去的真实数据盖掉。
    // 后台没连上(登录没同步成功)就跳过,不耽误登录
    if (authRes.ok) {
      await Store.adoptServerBaseline();
    }
    AppStorage.setOrCreate('elderLiveAlone', this.liveAlone);
    // 换手机号登录时先清掉上一账号的本地家人身份
    if ((AppStorage.get('familyPhone') as string) !== this.phone) {
      AppStorage.setOrCreate('familyRelation', '');
      AppStorage.setOrCreate('familyName', '');
    }
    if (authRes.ok && authRes.token.length > 0) {
      AppStorage.setOrCreate('authToken', authRes.token);
    }
    // 先同步默认2位联系人的女儿姓氏;若更换了不同老人,恢复新姓氏的2位默认联系人
    if (prevElder.length > 0 && prevElder !== title) {
      Store.resetContactsToCurrentFamily();
    } else {
      Store.applySurname();
    }
    // 登录页填写的家人身份单独再追加为一位紧急联系人(保留原有2位默认联系人)
    if (famName.length > 0) {
      Store.setFamilyIdentity(famRel, famName);
    } else if (authRes.ok && authRes.familyName.length > 0) {
      Store.adoptServerFamilyIdentity(authRes.familyRelation, authRes.familyName);
    }
    Store.syncToServer();
    if (authRes.ok) {
      Notice.toast(this.getUIContext(), '登录成功(已同步后台)');
    } else {
      // 后台没连上:这台设备现在是"单机"状态,和另一台设备之间不会互通,得说清楚
      Notice.toast(this.getUIContext(), '登录成功,但没有连上后台:和另一台设备之间暂时不能互通。请确认这台设备能访问后台后重新登录', 4200);
    }
    router.replaceUrl({ url: 'pages/Index' });
  }

  // 分段胶囊按钮(紧凑一屏尺寸)
  @Builder
  segPill(label: string, on: boolean, onTap: () => void) {
    Text(label)
      .fontSize(fx(12))
      .fontWeight(on ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(on ? C.PRIMARY_DK : C.MUTED)
      .backgroundColor(on ? C.TINT : C.BG)
      .border({ width: 1.2, color: on ? C.PRIMARY : Color.Transparent })
      .borderRadius(999)
      .padding({ left: 13, right: 13, top: 6, bottom: 6 })
      .onClick(() => {
        onTap();
      })
  }

  // 页面主体:外面套一层适配外框,平板上按手机版式等比放大(见下面的 build)
  @Builder
  pageBody() {
    if (this.autoSkipping) {
      // 已登录自动跳转角色页的短暂过渡背景,避免闪烁登录表单(浅色底,和外面的页面底色一样)
      Column() {
        Orb({ sz: fx(88) })
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
    } else {
    Column() {
      // 顶部伙伴问候:伙伴 + 大标题 + 一句说明(亮色版是深色字,直接放在浅色底和光晕上)
      Row({ space: 14 }) {
        Orb({ sz: fx(56) })
        Column({ space: 5 }) {
          Row({ space: 8 }) {
            Text('欢迎使用颐养四季')
              .fontSize(fx(24))
              .fontWeight(FontWeight.Bold)
              .fontColor(C.TEXT)
            Tag({ text: '药食同源 · 日常养生', kind: 'primary', sz: fx(11) })
          }
          .alignItems(VerticalAlign.Center)
          Text('每日一杯养生茶,温柔陪伴长辈居家每一天')
            .fontSize(fx(13))
            .fontWeight(FontWeight.Medium)
            .fontColor(C.MUTED)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ left: fx(16), right: fx(16), top: 20, bottom: 18 })

      // 主表单内容区:放在可滚动区域里,屏幕较小或弹出键盘时可以上下滑动,登录按钮不会被挤出屏幕
      Scroll() {
        Column({ space: 12 }) {
          // 卡片 1:账号验证
          Column({ space: 10 }) {
            Row({ space: 6 }) {
              Ic({ name: 'shield', sz: fx(16), color: C.PRIMARY })
              Text('账号验证')
                .fontSize(fx(15))
                .fontWeight(FontWeight.Bold)
                .fontColor(C.TEXT)
              Blank()
              Text('登录后可选老人/家人端')
                .fontSize(fx(11))
                .fontColor(C.MUTED)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
  
            // 手机号
            Row({ space: 8 }) {
              Ic({ name: 'phone', sz: fx(16), color: C.PRIMARY })
              TextInput({ placeholder: '请输入 11 位手机号', text: this.phone })
                .type(InputType.PhoneNumber)
                .maxLength(11)
                .fontSize(fx(14))
                .fontColor(C.TEXT)
                .placeholderColor(C.MUTED)
                .backgroundColor(Color.Transparent)
                .padding({ left: 0, right: 0 })
                .height(42)
                .layoutWeight(1)
                .onChange((v: string) => { this.phone = v; })
            }
            .width('100%')
            .height(44)
            .padding({ left: 16, right: 16 })
            .backgroundColor(C.BG)
            .borderRadius(999)
  
            // 验证码
            Row({ space: 8 }) {
              Row() {
                TextInput({ placeholder: '请输入 4 位短信验证码', text: this.code })
                  // 系统的"验证码"输入模式:收到真实验证码短信时,键盘可直接选取短信里的验证码填入
                  .type(InputType.ONE_TIME_CODE)
                  .inputFilter('^[0-9]{0,4}$')
                  .maxLength(4)
                  .fontSize(fx(14))
                  .fontColor(C.TEXT)
                  .placeholderColor(C.MUTED)
                  .backgroundColor(Color.Transparent)
                  .padding({ left: 0, right: 0 })
                  .height(42)
                  .width('100%')
                  .onChange((v: string) => { this.code = v; })
              }
              .layoutWeight(1)
              .height(44)
              .padding({ left: 16, right: 16 })
              .backgroundColor(C.BG)
              .borderRadius(999)
  
              Text(this.counting > 0 ? `${this.counting}s 重发` : '获取验证码')
                .fontSize(fx(12))
                .fontWeight(FontWeight.Bold)
                .fontColor(this.counting > 0 ? C.MUTED : C.PRIMARY_DK)
                .backgroundColor(this.counting > 0 ? C.BG : C.TINT)
                .border({ width: 1.2, color: this.counting > 0 ? C.LINE : C.PRIMARY })
                .borderRadius(999)
                .height(44)
                .textAlign(TextAlign.Center)
                .padding({ left: 14, right: 14 })
                .onClick(() => {
                  if (this.counting <= 0) {
                    this.sendCode();
                  }
                })
            }
            .width('100%')
          }
          .width('100%')
          .padding(16)
          .backgroundColor(C.CARD)
          .borderRadius(fx(Dim.CARD_R))
          .shadow(shCard())
  
          // 卡片 2:守护对象档案
          Column({ space: 10 }) {
            Row({ space: 6 }) {
              Ic({ name: 'user', sz: fx(16), color: C.PRIMARY })
              Text('守护对象档案')
                .fontSize(fx(15))
                .fontWeight(FontWeight.Bold)
                .fontColor(C.TEXT)
              Blank()
              Tag({ text: this.previewLabel(), kind: 'primary', sz: 10 })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
  
            // 姓名 + 年龄并排一行
            Row({ space: 8 }) {
              Row() {
                TextInput({ placeholder: '老人姓名，如：张桂芳', text: this.nameInput })
                  .maxLength(12)
                  .fontSize(fx(14))
                  .fontColor(C.TEXT)
                  .placeholderColor(C.MUTED)
                  .backgroundColor(Color.Transparent)
                  .padding({ left: 0, right: 0 })
                  .height(42)
                  .width('100%')
                  .onChange((v: string) => {
                    this.nameInput = v;
                    if (v.trim().length > 0) {
                      this.isFemale = this.guessIsFemale(v.trim());
                    }
                  })
              }
              .height(44)
              .padding({ left: 16, right: 16 })
              .backgroundColor(C.BG)
              .borderRadius(999)
              .layoutWeight(1.5)
  
              Row({ space: 4 }) {
                TextInput({ placeholder: '72', text: this.ageInput })
                  .type(InputType.NUMBER_DECIMAL)
                  .maxLength(3)
                  .fontSize(fx(14))
                  .fontColor(C.TEXT)
                  .placeholderColor(C.MUTED)
                  .backgroundColor(Color.Transparent)
                  .padding({ left: 0, right: 0 })
                  .height(42)
                  .layoutWeight(1)
                  .onChange((v: string) => { this.ageInput = v; })
                Text('岁')
                  .fontSize(fx(12))
                  .fontColor(C.MUTED)
              }
              .height(44)
              .padding({ left: 16, right: 12 })
              .backgroundColor(C.BG)
              .borderRadius(999)
              .layoutWeight(0.9)
            }
            .width('100%')
  
            // 老人手机号(选填):家人端"打电话"时拨打这个号码;不填则沿用本次登录的手机号
            TextInput({ placeholder: '老人手机号（选填，家人端打电话时拨打）', text: this.elderPhoneInput })
              .type(InputType.PhoneNumber)
              .maxLength(11)
              .fontSize(fx(14))
              .fontColor(C.TEXT)
              .placeholderColor(C.MUTED)
              .backgroundColor(C.BG)
              .borderRadius(999)
              .height(44)
              .width('100%')
              .onChange((v: string) => { this.elderPhoneInput = v; })
  
            // 称谓与居住方式
            Row() {
              Row({ space: 6 }) {
                Text('称谓').fontSize(fx(12)).fontColor(C.MUTED)
                this.segPill('奶奶', this.isFemale, () => { this.isFemale = true; })
                this.segPill('爷爷', !this.isFemale, () => { this.isFemale = false; })
              }
              Blank()
              Row({ space: 6 }) {
                this.segPill('独居', this.liveAlone, () => { this.liveAlone = true; })
                this.segPill('同住', !this.liveAlone, () => { this.liveAlone = false; })
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }
          .width('100%')
          .padding(16)
          .backgroundColor(C.CARD)
          .borderRadius(fx(Dim.CARD_R))
          .shadow(shCard())
  
          // 卡片 3:登录人身份(家人建档)
          Column({ space: 10 }) {
            Row({ space: 6 }) {
              Ic({ name: 'user', sz: fx(16), color: C.PRIMARY })
              Text('登录人身份')
                .fontSize(fx(15))
                .fontWeight(FontWeight.Bold)
                .fontColor(C.TEXT)
              Blank()
              Tag({ text: '家人端建档', kind: 'primary', sz: 10 })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
  
            Row({ space: 6 }) {
              Text('关系').fontSize(fx(12)).fontColor(C.MUTED)
              ForEach(this.relOptions, (r: string) => {
                Text(r)
                  .fontSize(fx(12))
                  .fontWeight(this.famRelInput === r ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(this.famRelInput === r ? C.PRIMARY_DK : C.MUTED)
                  .backgroundColor(this.famRelInput === r ? C.TINT : C.BG)
                  .border({ width: 1.2, color: this.famRelInput === r ? C.PRIMARY : Color.Transparent })
                  .borderRadius(999)
                  .padding({ left: 12, right: 12, top: 5, bottom: 5 })
                  .onClick(() => { this.famRelInput = r; })
              }, (r: string) => r)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
  
            Row() {
              TextInput({ placeholder: '您的姓名，如：张明（老人本人可留空）', text: this.famNameInput })
                .maxLength(12)
                .fontSize(fx(14))
                .fontColor(C.TEXT)
                .placeholderColor(C.MUTED)
                .backgroundColor(Color.Transparent)
                .padding({ left: 0, right: 0 })
                .height(42)
                .width('100%')
                .onChange((v: string) => { this.famNameInput = v; })
            }
            .width('100%')
            .height(44)
            .padding({ left: 16, right: 16 })
            .backgroundColor(C.BG)
            .borderRadius(999)
          }
          .width('100%')
          .padding(16)
          .backgroundColor(C.CARD)
          .borderRadius(fx(Dim.CARD_R))
          .shadow(shCard())
  
          if (this.err.length > 0) {
            Row({ space: 6 }) {
              Ic({ name: 'warn', sz: fx(14), color: C.DANGER })
              Text(this.err).fontSize(fx(12)).fontWeight(FontWeight.Medium).fontColor(C.DANGER).layoutWeight(1)
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 8, bottom: 8 })
            .backgroundColor(C.RED_TINT)
            .borderRadius(14)
          }
  
          // 底部协议 + 登录按钮(紧随表单自然排布,不脱节)
          Column({ space: 10 }) {
            Row({ space: 6 }) {
              Checkbox()
                .select(this.agree)
                .selectedColor(C.PRIMARY)
                .width(17).height(17)
                .onChange((v: boolean) => { this.agree = v; })
              Text('已阅读并同意')
                .fontSize(fx(12)).fontColor(C.MUTED)
              Text('《隐私政策》')
                .fontSize(fx(12)).fontWeight(FontWeight.Medium).fontColor(C.PRIMARY)
                .onClick(() => {
                  Notice.toast(this.getUIContext(), '本应用仅收集必要守护信息,不用于其他用途');
                })
            }
            .width('100%')
            .padding({ left: 4 })
  
            Row({ space: 6 }) {
              Text('登 录 并 进 入')
                .fontSize(fx(16))
                .fontWeight(FontWeight.Bold)
                .fontColor(C.WHITE)
                .letterSpacing(3)
            }
            .width('100%')
            .height(50)
            .justifyContent(FlexAlign.Center)
            .borderRadius(999)
            .linearGradient(gBrand())
            .shadow(shBtn())
            .onClick(() => {
              this.login();
            })
  
            Text('账号与守护档案自动同步自建后台 · 保护隐私安全')
              .fontSize(fx(10))
              .fontColor(C.MUTED)
              .width('100%')
              .textAlign(TextAlign.Center)
          }
          .width('100%')
          .margin({ top: 4 })
        }
        // 表单两侧留出页面边距(和其他页面一样 16),白卡片的圆角和淡影不会被屏幕两边切掉
        .width('100%')
        .padding({ left: fx(16), right: fx(16), bottom: fx(16) })
      }
      .width('100%')
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .align(Alignment.Top)
    }
    .width('100%')
    .height('100%')
    }
  }

  // 宽屏(电脑 / 平板横屏 / 平板竖屏):表单居中、最宽 640,不拉成通栏;手机上就是原来的整页
  @Builder
  loginSlot() {
    Row() {
      Column() {
        this.pageBody()
      }
      .width('100%')
      .height('100%')
      .constraintSize({ maxWidth: this.areaW >= Fit.BREAK_MD ? fx(640) : '100%' })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
  }

  build() {
    // 页面底色和顶部的彩色光晕画在最外面一层;页面主体自己不铺底色,光晕才透得出来。
    // 顶端对齐:光晕(220 高)钉在页面顶部,不会被 Stack 默认的居中对齐挪到页面中间。
    // 宽屏上表单是居中的一栏,光晕装进一个手机宽度的盒子里跟着居中(Glow 自己是贴着左上角画的);手机上原样
    Stack({ alignContent: Alignment.Top }) {
      if (this.areaW >= Fit.BREAK_MD) {
        Stack({ alignContent: Alignment.TopStart }) {
          Glow()
        }
        .width(fx(388))
        .height(fx(220))
        .hitTestBehavior(HitTestMode.None)
      } else {
        Glow()
      }
      Column() {
        // 页面主体:外面套一层适配外框,平板上按屏幕放大;宽屏上再套一层居中限宽
        FitFrame() { this.loginSlot() }
      }
      .width('100%')
      .height('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C.BG)
  }
}
