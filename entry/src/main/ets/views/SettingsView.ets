// 页9 · 我的 / 设置(亮色版,按角色差异化):
//   - 老人端:个人资料 + 只读的紧急联系人(点一下呼叫)+ 设置(血压预警标准、语音提醒、外观、关于)+ 需确认的模式切换;
//     呼救记录、家人手机在不在线这两项老人端不显示(2026-12-17 用户要求);
//     消息通知、退出登录 / 切换账号不放在这里,统一交给家人在家人端设置
//   - 家人端:完整远程配置权限(守护老人添加 / 切换 / 解绑 + 紧急联系人增改 + 告警阈值 + 监测参数 + 切换身份 / 账号)
// 已移除不合理的"API Key"配置项。
import { router } from '@kit.ArkUI';
import { C, Dim, fs, fx, shSm, sr } from '../common/Theme';
import { Store } from '../common/Store';
import { Persist } from '../common/Persist';
import { DrugServer } from '../common/DrugServer';
import { DrugRepo } from '../common/DrugRepo';
import { ServerConfig } from '../common/ServerConfig';
import { SyncService } from '../common/SyncService';
import { Notice } from '../common/Notice';
import { Phone } from '../common/Phone';
import { Contact, ElderProfile } from '../common/Model';
import { Ic, Tag } from '../common/Ui';
import { Avatar, CircleBtn, Glow, RowItem, Sec, St, TextLink, WhiteCard } from '../common/Kit';
import { FamilyIdentityPicker } from './FamilyIdentityPicker';
import { BindElderSheet } from './BindElderSheet';
import { Fit } from '../common/Fit';
import { UserPrefs } from '../common/UserPrefs';
import { Appearance } from '../common/Appearance';
import { Presence } from '../common/Presence';
import { DashCols, DashPage, DashPanel, Note, PadList, QPill, sheetAt, StatRow, sv, StatVal } from '../common/Dash';

// 布尔型分段选择(标准 / 灵敏)
@Component
struct BoolSeg {
  @Link value: boolean;
  labels: string[] = [];

  build() {
    Row({ space: sr(2, 2) }) {
      ForEach(this.labels, (t: string, i: number) => {
        Text(t)
          .fontSize(sr(13, 12))
          .fontWeight((this.value ? 0 : 1) === i ? FontWeight.Bold : FontWeight.Medium)
          .fontColor((this.value ? 0 : 1) === i ? C.PRIMARY_DK : C.MUTED)
          .backgroundColor((this.value ? 0 : 1) === i ? C.RAISED : Color.Transparent)
          .borderRadius(999)
          .padding({ left: sr(12, 10), right: sr(12, 10), top: sr(6, 5), bottom: sr(6, 5) })
          .onClick(() => {
            this.value = (i === 0);
          })
      }, (t: string, i: number) => `${t}-${i}`)
    }
    .padding(sr(3, 2))
    .borderRadius(999)
    .backgroundColor(C.GRAY)
    .flexShrink(0)
  }
}

// 外观的三档分段选择:跟随系统 / 浅色 / 深色。点哪档就立刻换成哪档(见 common/Appearance),下次启动还记得
@Component
struct ModeSeg {
  @Prop value: number = -1;

  build() {
    Row({ space: sr(2, 2) }) {
      this.seg('跟随系统', UserPrefs.COLOR_FOLLOW)
      this.seg('浅色', UserPrefs.COLOR_LIGHT)
      this.seg('深色', UserPrefs.COLOR_DARK)
    }
    .padding(sr(3, 2))
    .borderRadius(999)
    .backgroundColor(C.GRAY)
    .flexShrink(0)
  }

  @Builder
  seg(label: string, mode: number) {
    Text(label)
      .fontSize(sr(13, 12))
      .fontWeight(this.value === mode ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(this.value === mode ? C.PRIMARY_DK : C.MUTED)
      .backgroundColor(this.value === mode ? C.RAISED : Color.Transparent)
      .borderRadius(999)
      .padding({ left: sr(12, 10), right: sr(12, 10), top: sr(6, 5), bottom: sr(6, 5) })
      .onClick(() => {
        Appearance.set(mode);
        this.value = mode;
      })
  }
}

// 弹层底板:白色大圆角卡,垫在半透明遮罩上
@Component
struct SheetBox {
  @BuilderParam content: () => void = this.none;

  @Builder
  none() {
  }

  build() {
    Column() {
      this.content()
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(fx(22))
    .backgroundColor(C.CARD)
    .borderRadius(fx(26))
  }
}

// 弹层遮罩:点空白处关闭
@Component
struct Mask {
  onClose: () => void = (): void => {
  };
  @BuilderParam content: () => void = this.none;

  @Builder
  none() {
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('rgba(23,34,59,0.42)')
        .onClick(() => {
          this.onClose();
        })
      Column() {
        this.content()
      }
      .width('86%')
      .constraintSize({ maxWidth: fx(560) })
      .onClick(() => {})
    }
    .width('100%')
    .height('100%')
  }
}

@Component
export struct SettingsView {
  @StorageLink('contacts') contacts: Contact[] = [];
  // 血压判定标准老人手机和家人手机都能改:一改就同步给另一台(改在另一台手机上时这里不会再回传)
  @StorageLink('thStd') @Watch('onGuardChanged') thStd: boolean = true;
  @StorageLink('role') role: string = 'elder';
  @StorageLink('elderName') elderName: string = '张奶奶';
  @StorageLink('elderAge') elderAge: number = 72;
  @StorageLink('elderLiveAlone') elderLiveAlone: boolean = true;
  @StorageLink('familyRelation') familyRelation: string = '';
  @StorageLink('familyName') familyName: string = '';
  @StorageLink('boundElders') boundElders: ElderProfile[] = [];
  @StorageLink('activeElderId') activeElderId: string = '';
  @StorageLink('familyTab') familyTab: number = 0;
  @StorageLink('fitAreaW') areaW: number = 0;    // 页面可用宽度(vp):够宽时走看板版式(FitFrame 量到尺寸后写进来)
  @State showBindSheet: boolean = false;
  @State goOverviewAfterBind: boolean = false;
  @State addDialog: boolean = false;
  @State identityDialog: boolean = false;
  @State ipDialog: boolean = false;
  @State ipInput: string = '';
  @State mqttInput: string = '';   // MQTT 中转地址:127.0.0.1 = 本机托管 broker(手机自己当中转站)
  // 本机 MQTT broker 与开发板的实时状态(联调弹层里显示)
  @StorageLink('brokerState') brokerState: string = '';
  @StorageLink('brokerError') brokerError: string = '';
  @StorageLink('boardOnline') boardOnline: boolean = false;
  @StorageLink('boardAddress') boardAddress: string = '';
  @StorageLink('hotspotIp') hotspotIp: string = '';
  // 语音提醒 / 外观 这两个本机开关(见 common/UserPrefs),以及对方手机在不在线(见 common/Presence)
  @StorageLink('voiceOn') voiceOn: boolean = true;
  @StorageLink('colorMode') colorMode: number = -1;
  @StorageLink('peerOnline') peerOnline: boolean = false;
  @StorageLink('peerLast') peerLast: string = '';
  @State aboutTaps: number = 0;
  @State editIdx: number = -1;
  @State editKey: string = '';   // 正在编辑的那位联系人的查找标识(列表显示时排过序,不能靠序号找人)
  @State newName: string = '';
  @State newPhone: string = '';

  private handleAboutTap(): void {
    this.aboutTaps = this.aboutTaps + 1;
    if (this.aboutTaps >= 5) {
      this.aboutTaps = 0;
      this.ipInput = ServerConfig.getHost();
      this.mqttInput = ServerConfig.getMqttHost();
      this.ipDialog = true;
      return;
    }
    Notice.toast(this.getUIContext(), `颐安守护 v1.0 · 守护${Store.elderName()}`);
  }

  // 联调弹层里的状态行:本机 MQTT broker 在不在监听、开发板接上了没、手机在热点里的地址
  @Builder
  brokerStatusLine() {
    Column({ space: 3 }) {
      Row({ space: 6 }) {
        Column()
          .width(7)
          .height(7)
          .borderRadius(999)
          .backgroundColor(this.brokerState === 'ok' ? C.OK : C.WARN_BAR)
        Text(this.brokerState === 'ok' ? '本机 MQTT:监听中 0.0.0.0:1883' :
          (this.brokerState === 'error' ? '本机 MQTT:启动失败' : '本机 MQTT:未开启(连的是别处的中转)'))
          .fontSize(fs(11)).fontColor(C.TEXT)
      }
      .width('100%')
      if (this.brokerState === 'error') {
        Text(`1883 端口被占用(电脑上 hdc 的 1883 转发要关掉):${this.brokerError}`)
          .fontSize(fs(10)).fontColor(C.SOS_TX).width('100%')
      }
      Text(this.boardOnline ? `开发板:已接入 ${this.boardAddress}` : '开发板:未接入')
        .fontSize(fs(11)).fontColor(this.boardOnline ? C.OK : C.MUTED).width('100%')
      if (this.hotspotIp.length > 0) {
        Text(`本机热点地址:${this.hotspotIp}(开发板连它的 1883)`)
          .fontSize(fs(10)).fontColor(C.MUTED).width('100%')
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding(10)
    .backgroundColor(C.GRAY)
    .borderRadius(12)
  }

  aboutToAppear(): void {
    Store.init();
  }

  onGuardChanged(): void {
    Store.guardChanged();
  }

  private loginPhoneText(): string {
    const p: string = (AppStorage.get('loginPhone') as string) ?? '';
    return p.length === 11 ? `${p.slice(0, 3)}****${p.slice(7)}` : '未绑定手机号';
  }

  private currentFamilyText(): string {
    if (this.familyName.length === 0) {
      return '未确认身份';
    }
    return this.familyRelation.length > 0 ? `${this.familyRelation} ${this.familyName}` : this.familyName;
  }

  private familyInitial(): string {
    return this.familyName.length > 0 ? this.familyName.slice(0, 1) : '家';
  }

  private thText(): string {
    return this.thStd ? '收缩压 ≥ 140 或舒张压 ≥ 90 算偏高' : '收缩压 ≥ 135 或舒张压 ≥ 85 算偏高';
  }

  // ---------- 语音提醒 / 外观 / 对方手机 ----------
  // 对方手机那一行的副标题:这次运行里见过它,就写最后在线是几点
  private peerSub(): string {
    if (this.peerOnline) {
      return '和这台手机连着，提醒马上能送到';
    }
    if (this.peerLast.length > 0) {
      return `最后在线 ${this.peerLast}`;
    }
    return '两台手机连到同一个网络后自动发现';
  }

  // ==================== 老人端(极简、大字、只读) ====================
  // 呼救记录、家人手机在不在线这两项老人端不显示(2026-12-17 用户要求:老人用不上);家人端的"老人手机"一行照旧
  @Builder
  elderSettings() {
    Column({ space: fx(14) }) {
      // 个人资料
      WhiteCard({ soft: true }) {
        Row({ space: fx(14) }) {
          Avatar({ text: Store.surname(), kind: 'brand', d: 60 })
          Column({ space: fx(2) }) {
            Text(Store.elderName())
              .fontSize(fx(22))
              .fontWeight(FontWeight.Bold)
              .fontColor(C.TEXT)
            Text(`${this.elderAge}岁 · ${this.elderLiveAlone ? '独居' : '家人同住'}`)
              .fontSize(fx(14))
              .fontColor(C.MUTED)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }

      // 紧急联系人(老人端只读):有号码的排前面、点一下直接呼叫;没填号码的排在后面只做展示
      Sec({ text: '紧急联系人' })
      WhiteCard({ list: true }) {
        this.elderContactList()
      }

      // 设置(只读展示,避免老人误改;由家人在家人端配置)。呼救记录原来在"求助"页,那一页并进了底栏的红钮(红钮 2026-12-18 也去掉了);
      // 记录一度挪到这里,2026-12-17 按用户要求从老人端去掉了(和家人手机在不在线一样,老人用不上)
      Sec({ text: '设置' })
      WhiteCard({ list: true }) {
        this.elderSettingList()
      }

      // 切换角色加确认框防误触
      Text('切换为家人模式')
        .fontSize(fx(16))
        .fontWeight(FontWeight.Bold)
        .fontColor(C.PRIMARY_DK)
        .padding({ left: fx(16), right: fx(16), top: fx(12), bottom: fx(12) })
        .onClick(() => {
          this.confirmSwitchRole();
        })
    }
    .width('100%')
    .padding({ left: fx(16), right: fx(16), top: fx(10), bottom: fx(6) })
  }

  // 紧急联系人的几行(手机的白卡里、宽屏的面板里共用)
  @Builder
  elderContactList() {
    if (this.contacts.length === 0) {
      Text('还没有紧急联系人，可请家人在家人端添加')
        .fontSize(fx(14))
        .fontColor(C.MUTED)
        .width('100%')
        .padding({ top: fx(16), bottom: fx(16) })
    } else {
      ForEach(Store.sortedContacts(this.contacts), (p: Contact, idx: number) => {
        Row({ space: fx(12) }) {
          Avatar({ text: p.name.length > 0 ? p.name.substring(0, 1) : '家' })
          Column({ space: fx(2) }) {
            Text(`${p.relation} ${p.name}`)
              .fontSize(fx(17))
              .fontWeight(FontWeight.Medium)
              .fontColor(Phone.canDial(p.phone) ? C.TEXT : C.MUTED)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(Store.displayPhone(p.phone))
              .fontSize(fx(13))
              .fontColor(Phone.canDial(p.phone) ? C.MUTED : C.ORANGE_TX)
              .maxLines(1)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          if (Phone.canDial(p.phone)) {
            CircleBtn({
              icon: 'phone', onTap: () => {
                Store.dialContact(this.getUIContext(), p);
              }
            })
          }
        }
        .width('100%')
        .constraintSize({ minHeight: fx(62) })
        .padding({ top: fx(10), bottom: fx(10) })
        .border({ width: { bottom: 0.8 }, color: { bottom: C.LINE } })
        .onClick(() => {
          // 有号码:拉起系统通话拨打其真实号码;没填号码的只是展示,点一下说明原因
          Store.dialContact(this.getUIContext(), p);
        })
      }, (p: Contact, idx: number) => `${idx}-${p.relation}-${p.name}-${p.phone}`)
    }
  }

  // 设置的四行(手机的白卡里、宽屏的面板里共用)
  @Builder
  elderSettingList() {
    RowItem({ icon: 'activity', title: '血压预警标准', sub: this.thText(), chevron: false }) {
      St({ text: this.thStd ? '标准' : '灵敏', kind: this.thStd ? 'muted' : 'warn' })
    }
    // 语音提醒:提醒吃药时用手机自带的语音念出该吃的药(不依赖电脑)
    RowItem({
      icon: 'volume', title: '语音提醒', sub: '提醒吃药时念出该吃的药', chevron: false, onTap: () => {
        UserPrefs.setVoiceOn(!this.voiceOn);
      }
    }) {
      St({ text: this.voiceOn ? '已开启' : '已关闭', kind: this.voiceOn ? 'ok' : 'muted' })
    }
    // 外观:跟随系统 / 浅色 / 深色,随时切换
    RowItem({ icon: 'moon', title: '外观', sub: '随时切换', chevron: false }) {
      ModeSeg({ value: this.colorMode })
    }
    RowItem({
      icon: 'info', title: '关于颐安守护', sub: 'v1.0', onTap: () => {
        this.handleAboutTap();
      }
    })
    // 药品与忌口库:多少种药、多少条忌口、存在哪(本机关系型数据库)。点一下进忌口页
    RowItem({
      icon: 'search', title: '药品与忌口库', sub: DrugRepo.infoShort(), last: true, onTap: () => {
        router.pushUrl({ url: 'pages/DietPage' });
      }
    })
  }

  // 切换角色加确认框防误触
  private confirmSwitchRole(): void {
    AlertDialog.show({
      title: '切换角色模式',
      message: '确定要退出老人模式,返回角色选择页吗?',
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: {
        value: '确定切换',
        action: () => {
          router.clear();
          router.replaceUrl({ url: 'pages/Index' });
        }
      }
    });
  }

  // ==================== 宽屏(平板 / 电脑):看板版式 ====================
  private wide(): boolean {
    return this.areaW >= Fit.BREAK_MD;
  }

  // 老人端"我的":页头是头像 + 姓名 + 年龄,右边一个语音提醒开关;左"紧急联系人"右"设置"。不放数据卡
  @Builder
  elderWide() {
    DashPage({
      title: Store.elderName(),
      sub: `${this.elderAge}岁 · ${this.elderLiveAlone ? '独居' : '家人同住'}`,
      avatar: Store.surname(),
      right: (): void => { this.voicePill(); },
      content: (): void => { this.elderWideMain(); }
    })
  }

  // 页头右边的语音提醒开关:和设置里那一行是同一个开关
  @Builder
  voicePill() {
    Row({ space: fx(8) }) {
      Ic({ name: 'volume', sz: sr(18, 17), color: C.PRIMARY_DK, sw: 2.2 })
      Text('语音提醒')
        .fontSize(sr(14, 13))
        .fontWeight(FontWeight.Bold)
        .fontColor(C.PRIMARY_DK)
      St({ text: this.voiceOn ? '已开启' : '已关闭', kind: this.voiceOn ? 'ok' : 'muted' })
    }
    .height(fx(38))
    .padding({ left: sr(15, 14), right: sr(12, 11) })
    .alignItems(VerticalAlign.Center)
    .borderRadius(999)
    .backgroundColor(C.CARD)
    .border({ width: 1, color: C.LINE })
    .shadow(shSm())
    .onClick(() => {
      UserPrefs.setVoiceOn(!this.voiceOn);
    })
  }

  @Builder
  elderWideMain() {
    DashCols({ ratio: 1, equal: true, left: (): void => { this.elderWideLeft(); }, right: (): void => { this.elderWideRight(); } })
    // "切换为家人模式"不放在栏里(栏的最后要是卡片,DashCols 才好把矮的那一栏补齐),通栏放在两栏的下面;md 的上下排法顺序一样
    this.switchFamilyRow()
  }

  // 老人端"我的"的两栏:左"紧急联系人"右"设置"(原来左边那张很矮、右边很长,左下一大片空 —— 2026-12-18 用户说电脑上不整齐)。
  // 两栏的最后都是面板:DashCols(equal: true)会把矮的那一张面板的底边补到和另一栏对齐
  @Builder
  elderWideLeft() {
    DashPanel({ title: '紧急联系人', sub: '点一下就能打', pad: 0, content: (): void => { this.elderWideContacts(); } })
  }

  @Builder
  elderWideContacts() {
    PadList() {
      this.elderContactList()
    }
  }

  @Builder
  elderWideRight() {
    DashPanel({ title: '设置', sub: '这些由家人在家人端配置', pad: 0, content: (): void => { this.elderWideSettingRows(); } })
  }

  // "切换为家人模式"那一张(浅蓝底的整行)
  @Builder
  switchFamilyRow() {
    Row({ space: fx(8) }) {
      Ic({ name: 'switch', sz: sr(19, 18), color: C.PRIMARY_DK, sw: 2.4 })
      Text('切换为家人模式')
        .fontSize(sr(16, 15))
        .fontWeight(FontWeight.Bold)
        .fontColor(C.PRIMARY_DK)
      Blank()
      Ic({ name: 'right', sz: sr(18, 17), color: C.CHEV, sw: 2.2 })
    }
    .width('100%')
    .height(fx(52))
    .padding({ left: fx(18), right: fx(14) })
    .alignItems(VerticalAlign.Center)
    .borderRadius(fx(18))
    .backgroundColor(C.TINT)
    .onClick(() => {
      this.confirmSwitchRole();
    })
  }

  @Builder
  elderWideSettingRows() {
    PadList() {
      this.elderSettingList()
    }
  }

  // ==================== 家人端(完整守护配置权限) ====================
  @Builder
  familySettings() {
    Column({ space: fx(12) }) {
      // 当前登录的家人
      WhiteCard({ soft: true }) {
        Row({ space: fx(12) }) {
          Avatar({ text: this.familyInitial(), kind: 'heart', d: 52 })
          Column({ space: fx(2) }) {
            Text(this.currentFamilyText())
              .fontSize(fx(20))
              .fontWeight(FontWeight.Bold)
              .fontColor(C.TEXT)
            Text(`${this.loginPhoneText()} · 家人端`)
              .fontSize(fx(13))
              .fontColor(C.MUTED)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }

      // 守护老人管理:右上角「添加」弹出半模态;行内可切换查看 / 解绑
      Sec({ text: '守护老人' }) {
        TextLink({
          text: '添加', icon: 'plus', onTap: () => {
            this.showBindSheet = true;
          }
        })
      }
      WhiteCard({ list: true }) {
        this.familyElderList()
      }

      // 联系人、阈值、监测参数、身份和关于:一张设置卡
      Sec({ text: '设置' })
      WhiteCard({ list: true }) {
        this.familyContactList()
        this.familySettingList()
      }

      // 消息通知、退出登录 / 切换账号都不放在老人端:统一由家人在家人端的设置里管理
      Column({ space: fx(2) }) {
        Text('切换为老人模式')
          .fontSize(fx(16))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.PRIMARY_DK)
          .padding({ left: fx(16), right: fx(16), top: fx(10), bottom: fx(6) })
          .onClick(() => {
            router.clear();
            router.replaceUrl({ url: 'pages/Index' });
          })
        Text('切换账号 / 重新登录')
          .fontSize(fx(14))
          .fontWeight(FontWeight.Bold)
          .fontColor(C.MUTED)
          .padding({ left: fx(16), right: fx(16), top: fx(4), bottom: fx(10) })
          .onClick(() => {
            Persist.logout();
            router.clear();
            router.replaceUrl({ url: 'pages/Login' });
          })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)
    }
    .width('100%')
    .padding({ left: fx(16), right: fx(16), top: fx(10), bottom: fx(6) })
  }

  // 守护老人的几行(手机的白卡里、宽屏的面板里共用)
  @Builder
  familyElderList() {
    ForEach(this.boundElders, (e: ElderProfile, idx: number) => {
      Row({ space: fx(10) }) {
        Avatar({ text: e.name.length > 0 ? e.name.slice(0, 1) : '张' })
        Column({ space: fx(2) }) {
          Row({ space: fx(6) }) {
            Text(e.name)
              .fontSize(fx(17))
              .fontWeight(FontWeight.Bold)
              .fontColor(C.TEXT)
              .maxLines(1)
            if (e.id === this.activeElderId) {
              St({ text: '正在查看', kind: 'ok' })
            }
          }
          .alignItems(VerticalAlign.Center)
          Text(`${e.age}岁 · ${e.liveAlone ? '独居' : '家人同住'}`)
            .fontSize(fx(13))
            .fontColor(C.MUTED)
            .maxLines(1)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        if (e.id === this.activeElderId) {
          CircleBtn({
            icon: 'phone', onTap: () => {
              Store.dialElder(this.getUIContext());
            }
          })
        }
        if (e.id !== this.activeElderId) {
          TextLink({
            text: '切换查看', onTap: () => {
              Store.switchElder(e.id).then(() => {
                Notice.toast(this.getUIContext(), `已切换查看：${e.name}`);
              });
            }
          })
        }
        if (this.boundElders.length > 1) {
          TextLink({
            text: '解绑', muted: true, onTap: () => {
              Store.unbindElder(e.id).then((ok: boolean) => {
                Notice.toast(this.getUIContext(), ok ? `已解绑 ${e.name}` : '至少保留 1 位老人');
              });
            }
          })
        }
      }
      .width('100%')
      .constraintSize({ minHeight: fx(64) })
      .padding({ top: fx(8), bottom: fx(8) })
      .border({ width: { bottom: idx === this.boundElders.length - 1 ? 0 : 0.8 }, color: { bottom: C.LINE } })
      }, (e: ElderProfile) => `${e.id}-${e.name}-${this.activeElderId === e.id}-${this.boundElders.length}`)
  }

  // 联系人的几行 + "添加联系人"(共用)
  @Builder
  familyContactList() {
      // 有号码的排前面(同老人端);没填号码的排在后面,只留"编辑"去填写
    ForEach(Store.sortedContacts(this.contacts), (p: Contact, idx: number) => {
      Row({ space: fx(10) }) {
        Avatar({ text: p.name.length > 0 ? p.name.substring(0, 1) : '家', d: 38 })
        Column({ space: fx(2) }) {
          Text(`${p.relation} ${p.name}`)
            .fontSize(fx(16))
            .fontWeight(FontWeight.Medium)
            .fontColor(Phone.canDial(p.phone) ? C.TEXT : C.MUTED)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(Store.displayPhone(p.phone))
            .fontSize(fx(12))
            .fontColor(Phone.canDial(p.phone) ? C.MUTED : C.ORANGE_TX)
            .maxLines(1)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        if (Phone.canDial(p.phone)) {
          // 有号码才显示拨号键:直接拨打这位联系人的真实号码
          CircleBtn({
            icon: 'phone', d: 38, onTap: () => {
              Store.dialContact(this.getUIContext(), p);
            }
          })
        }
        TextLink({
          text: '编辑', onTap: () => {
            this.editIdx = idx;
            // 按人记住被编辑的是哪一位(列表显示时排过序,序号和存储顺序对不上)
            this.editKey = Store.contactKey(p);
            this.newName = p.name;
            // 旧的打码号码/占位文本不能当号码用,留空让家人重新填写完整号码
            this.newPhone = Phone.canDial(p.phone) ? p.phone : '';
            this.addDialog = true;
          }
        })
      }
      .width('100%')
      .constraintSize({ minHeight: fx(58) })
      .border({ width: { bottom: 0.8 }, color: { bottom: C.LINE } })
    }, (p: Contact, idx: number) => `${idx}-${p.relation}-${p.name}-${p.phone}`)

    RowItem({
      icon: 'plus', title: '添加联系人', chevron: false, onTap: () => {
        this.editIdx = -1;
        this.newName = '';
        this.newPhone = '';
          this.addDialog = true;
        }
      })
  }

  // 设置的各行:告警阈值、消息通知、后台提醒、外观、老人手机、身份、关于、药品与忌口库(共用)
  @Builder
  familySettingList() {
      // 告警阈值(血压判定标准)
      RowItem({ icon: 'shield', title: '告警阈值', sub: this.thText(), chevron: false }) {
        BoolSeg({ value: this.thStd, labels: ['标准', '灵敏'] })
      }

      // 消息通知:打开系统通知设置,可开启通知、横幅、铃声(来电/用药/告警提醒靠它在后台提醒)
      RowItem({
        icon: 'bell', title: '消息通知', sub: '来电、用药、告警、周报', chevron: false, onTap: () => {
          Notice.openSettings();
        }
      }) {
        St({ text: Notice.authorized() ? '已开启' : '未开启', kind: Notice.authorized() ? 'ok' : 'warn' })
      }

      // 鸿蒙的规矩:应用退到后台一小会儿就被系统暂停(靠静音音频流硬撑的"保活"也会被认出来照样冻结,
      // 所以没做)。这里如实告诉家人:老人不开着颐安时,提醒要等老人打开才收得到
      RowItem({
        icon: 'shield', title: '后台提醒',
        sub: '老人手机退到后台一小会儿会被系统暂停，那时发的提醒要等老人打开颐安才收得到', chevron: false
      })

      // 外观:跟随系统 / 浅色 / 深色,随时切换
      RowItem({ icon: 'moon', title: '外观', sub: '随时切换', chevron: false }) {
        ModeSeg({ value: this.colorMode })
      }

      // 老人手机在不在(心跳报上来的真实状态):离线时发出去的提醒可能收不到
      RowItem({ icon: 'wifi', title: '老人手机', sub: this.peerSub(), chevron: false }) {
        St({ text: this.peerOnline ? '在线' : '离线', kind: this.peerOnline ? 'ok' : 'muted' })
      }

      RowItem({
        icon: 'users', title: '切换家人身份', sub: this.currentFamilyText(), chevron: false, onTap: () => {
          this.identityDialog = true;
        }
      })
      RowItem({
        icon: 'info', title: '关于颐安守护', sub: 'v1.0', chevron: false, onTap: () => {
          this.handleAboutTap();
        }
      })
      // 药品与忌口库:多少种药、多少条忌口、存在哪(本机关系型数据库)。点一下进忌口页
      RowItem({
        icon: 'search', title: '药品与忌口库', sub: DrugRepo.infoShort(), chevron: false, last: true, onTap: () => {
          router.pushUrl({ url: 'pages/DietPage' });
        }
      })
  }

  // 家人端"我的"(宽屏):页头是这位家人 + "添加老人",两张数据卡,左"守护老人"右"联系人",整行"设置"
  private familyStats(): StatVal[] {
    const elders: number = this.boundElders.length;
    const people: number = Store.sortedContacts(this.contacts).length;
    return [
      sv('守护老人', `${elders}`, '位', elders === 0 ? '还没有绑定老人' : `正在查看 ${Store.elderName()}`, 'brand', 'users'),
      sv('联系人', `${people}`, '人', people === 0 ? '还没有添加联系人' : '老人端的紧急联系人', '', 'phone')
    ];
  }

  @Builder
  familyWideHead() {
    QPill({
      label: '添加老人', icon: 'plus', onTap: (): void => {
        this.showBindSheet = true;
      }
    })
  }

  @Builder
  familyWide() {
    DashPage({
      title: this.currentFamilyText(),
      sub: `${this.loginPhoneText()} · 家人端`,
      avatar: this.familyInitial(),
      right: (): void => {
        this.familyWideHead();
      },
      content: (): void => {
        this.familyWideMain();
      }
    })
  }

  @Builder
  familyWideMain() {
    StatRow({ vals: this.familyStats() })
    DashCols({
      ratio: 1, equal: true, left: (): void => {
        this.familyWideLeft();
      }, right: (): void => {
        this.familyWideRight();
      }
    })
    DashPanel({
      title: '设置', sub: '告警阈值、通知、外观、身份', pad: 0,
      content: (): void => {
        this.familyWideSettingRows();
      }
    })
    // 消息通知、退出登录 / 切换账号都不放在老人端:统一由家人在家人端的设置里管理
    Row({ space: fx(8) }) {
      Ic({ name: 'switch', sz: sr(19, 18), color: C.PRIMARY_DK, sw: 2.4 })
      Text('切换为老人模式')
        .fontSize(sr(16, 15))
        .fontWeight(FontWeight.Bold)
        .fontColor(C.PRIMARY_DK)
      Blank()
      Ic({ name: 'right', sz: sr(18, 17), color: C.CHEV, sw: 2.2 })
    }
    .width('100%')
    .height(fx(52))
    .padding({ left: fx(18), right: fx(14) })
    .alignItems(VerticalAlign.Center)
    .borderRadius(fx(18))
    .backgroundColor(C.TINT)
    .onClick(() => {
      router.clear();
      router.replaceUrl({ url: 'pages/Index' });
    })
    Text('切换账号 / 重新登录')
      .fontSize(sr(14, 13))
      .fontWeight(FontWeight.Bold)
      .fontColor(C.MUTED)
      .padding({ left: fx(6), top: fx(4), bottom: fx(4) })
      .onClick(() => {
        Persist.logout();
        router.clear();
        router.replaceUrl({ url: 'pages/Login' });
      })
  }

  // 两栏各一张面板(DashCols equal 会让矮的那一张面板底边对齐)
  @Builder
  familyWideLeft() {
    DashPanel({
      title: '守护老人', more: '添加', onMore: (): void => {
        this.showBindSheet = true;
      },
      pad: 0,
      content: (): void => {
        this.familyWideElderRows();
      }
    })
  }

  @Builder
  familyWideElderRows() {
    PadList() {
      if (this.boundElders.length === 0) {
        Note({ text: '还没有绑定老人,点右上角的"添加老人"' })
      }
      this.familyElderList()
    }
  }

  @Builder
  familyWideRight() {
    DashPanel({
      title: '联系人', sub: '老人端的紧急联系人', pad: 0,
      content: (): void => {
        this.familyWideContactRows();
      }
    })
  }

  @Builder
  familyWideContactRows() {
    PadList() {
      this.familyContactList()
    }
  }

  @Builder
  familyWideSettingRows() {
    PadList() {
      this.familySettingList()
    }
  }

  // 手机竖屏:整页一张单栏(老人端 / 家人端各一套)
  @Builder
  phoneBody() {
    Stack() {
      Glow()
      Scroll() {
        if (this.role === 'elder') {
          this.elderSettings()
        } else {
          this.familySettings()
        }
      }
      .width('100%')
      .height('100%')
      .scrollBar(BarState.Off)
      .align(Alignment.Top)
    }
    .width('100%')
    .height('100%')
  }

  build() {
    Stack() {
      // 宽屏:老人端 / 家人端各走自己的看板版式
      if (this.wide()) {
        if (this.role === 'elder') {
          this.elderWide()
        } else {
          this.familyWide()
        }
      } else {
        this.phoneBody()
      }

      // 添加/编辑联系人弹层(仅家人端使用)
      if (this.addDialog) {
        Mask({
          onClose: () => {
            this.addDialog = false;
            this.editIdx = -1;
          }
        }) {
          SheetBox() {
            Column({ space: fx(14) }) {
              Row() {
                Text(this.editIdx >= 0 ? '编辑联系人' : '添加联系人')
                  .fontSize(fs(18)).fontWeight(FontWeight.Bold).fontColor(C.TEXT)
                Blank()
                if (this.editIdx >= 0) {
                  TextLink({
                    text: '删除', icon: 'trash', muted: true, onTap: () => {
                      Store.removeContact(this.editKey);
                      this.addDialog = false;
                      this.editIdx = -1;
                      this.newName = '';
                      this.newPhone = '';
                      Notice.toast(this.getUIContext(), '联系人已删除');
                    }
                  })
                }
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
              TextInput({ placeholder: '姓名', text: this.newName })
                .fontSize(fs(14)).height(fx(46)).width('100%')
                .backgroundColor(C.GRAY)
                .borderRadius(999)
                .padding({ left: 16, right: 16 })
                .onChange((v: string) => {
                  this.newName = v;
                })
              Row({ space: fx(8) }) {
                TextInput({ placeholder: '电话', text: this.newPhone })
                  .type(InputType.PhoneNumber)
                  .fontSize(fs(14)).height(fx(46)).layoutWeight(1)
                  .backgroundColor(C.GRAY)
                  .borderRadius(999)
                  .padding({ left: 16, right: 16 })
                  .onChange((v: string) => {
                    this.newPhone = v;
                  })
                Text('家人')
                  .fontSize(fs(12)).fontColor(C.MUTED)
                  .backgroundColor(C.TINT).borderRadius(999)
                  .padding({ left: 12, right: 12, top: 8, bottom: 8 })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
              Row({ space: fx(10) }) {
                Button('取消')
                  .layoutWeight(1).height(fx(46))
                  .fontSize(fs(14)).backgroundColor(C.GRAY).fontColor(C.TEXT).borderRadius(999)
                  .onClick(() => {
                    this.addDialog = false;
                    this.editIdx = -1;
                    this.newName = '';
                    this.newPhone = '';
                  })
                Button('保存')
                  .layoutWeight(1).height(fx(46))
                  .fontSize(fs(14)).backgroundColor(C.PRIMARY).borderRadius(999)
                  .onClick(() => {
                    if (this.newName.length === 0 || this.newPhone.length === 0) {
                      Notice.toast(this.getUIContext(), '请填写姓名与电话');
                      return;
                    }
                    if (!Phone.canDial(this.newPhone)) {
                      // 号码要用来真实拨号,必须是完整号码(不能带 * 或其它符号)
                      Notice.toast(this.getUIContext(), '请输入完整的电话号码（只含数字）');
                      return;
                    }
                    let saved: boolean = true;
                    if (this.editIdx >= 0) {
                      saved = Store.replaceContact(this.editKey, this.newName, this.newPhone);
                    } else {
                      Store.appendContact(this.newName, this.newPhone);
                    }
                    this.addDialog = false;
                    this.editIdx = -1;
                    this.newName = '';
                    this.newPhone = '';
                    Notice.toast(this.getUIContext(), saved ? '已保存' : '这位联系人刚被更新，请重新点「编辑」');
                  })
              }
              .width('100%')
            }
            .width('100%')
          }
        }
      }

      // 切换家人身份弹层(仅家人端使用)
      if (this.identityDialog) {
        Mask({
          onClose: () => {
            this.identityDialog = false;
          }
        }) {
          Column() {
            FamilyIdentityPicker({
              preRelation: this.familyRelation,
              preName: this.familyName,
              confirmText: '保存身份',
              onConfirm: (relation: string, name: string) => {
                Store.setFamilyIdentity(relation, name);
                const phone: string = Store.loginPhone();
                if (phone.length > 0) {
                  DrugServer.reportRole(phone, 'family', relation, name);
                }
                this.identityDialog = false;
                const label: string = relation.length > 0 ? `${relation} ${name}` : name;
                Notice.toast(this.getUIContext(), `当前身份已切换为 ${label}`);
                // 切换家人身份后等弹层收起即刻检查发给新身份的未读周报,直接弹出提醒
                setTimeout(() => {
                  Store.refreshLocalReportsForCurrentFamily();
                  Store.pullSharedReports();
                }, 120);
              }
            })
          }
          .padding({ top: 12, bottom: 6 })
          .backgroundColor(C.CARD)
          .borderRadius(fx(26))
          .width('90%')
          .constraintSize({ maxWidth: fx(480) })
          .onClick(() => {})
        }
      }

      // 现场联调地址配置弹层(连点5次关于颐安唤起,换 WiFi 免重编):
      // 后台地址(电脑)和 MQTT 中转地址分开配;MQTT 默认 127.0.0.1 = 手机自己当中转站
      if (this.ipDialog) {
        Mask({
          onClose: () => {
            this.ipDialog = false;
          }
        }) {
          SheetBox() {
            Column({ space: fx(12) }) {
              Row() {
                Text('现场联调地址配置')
                  .fontSize(fs(16)).fontWeight(FontWeight.Bold).fontColor(C.TEXT)
                Blank()
                Tag({ text: '免重编生效', kind: 'ok', sz: fs(10) })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
              Text('后台(8000)和 MQTT 中转(1883)分开填,保存后立即重连')
                .fontSize(fs(11)).fontColor(C.MUTED).width('100%')
              Text('电脑后台 IP')
                .fontSize(fs(11)).fontWeight(FontWeight.Medium).fontColor(C.PRIMARY_DK).width('100%')
              TextInput({ placeholder: '例如 10.205.110.4', text: this.ipInput })
                .height(44)
                .backgroundColor(C.GRAY)
                .borderRadius(12)
                .padding({ left: 12, right: 12 })
                .fontSize(fs(14))
                .onChange((v: string) => {
                  this.ipInput = v;
                })
              Text('MQTT 中转地址')
                .fontSize(fs(11)).fontWeight(FontWeight.Medium).fontColor(C.PRIMARY_DK).width('100%')
              TextInput({ placeholder: '127.0.0.1', text: this.mqttInput })
                .height(44)
                .backgroundColor(C.GRAY)
                .borderRadius(12)
                .padding({ left: 12, right: 12 })
                .fontSize(fs(14))
                .onChange((v: string) => {
                  this.mqttInput = v;
                })
              Text('MQTT 填 127.0.0.1 = 手机自己当中转站,开发板连本机热点即可;填电脑或另一台手机的 IP = 连它上面的中转')
                .fontSize(fs(11)).fontColor(C.MUTED).width('100%')
              this.brokerStatusLine()
              Row({ space: fx(10) }) {
                Button('取消')
                  .layoutWeight(1)
                  .height(42)
                  .fontColor(C.PRIMARY_DK)
                  .backgroundColor(C.TINT)
                  .borderRadius(999)
                  .onClick(() => {
                    this.ipDialog = false;
                  })
                Button('保存并重连')
                  .layoutWeight(1)
                  .height(42)
                  .fontColor(C.WHITE)
                  .backgroundColor(C.PRIMARY)
                  .borderRadius(999)
                  .onClick(() => {
                    const host: string = this.ipInput.trim();
                    if (host.length < 7) {
                      Notice.toast(this.getUIContext(), '请输入有效的局域网 IP 地址');
                      return;
                    }
                    const mqtt: string = this.mqttInput.trim();
                    ServerConfig.setHost(host);
                    ServerConfig.setMqttHost(mqtt.length > 0 ? mqtt : ServerConfig.LOCAL_BROKER);
                    SyncService.reconnect();
                    Store.syncToServer();
                    this.ipDialog = false;
                    Notice.toast(this.getUIContext(), ServerConfig.isMqttLocal()
                      ? `后台已切换至 ${host},MQTT 由本机托管` : `已切换并重连至 ${mqtt}`, 2200);
                  })
              }
              .width('100%')
            }
            .width('100%')
          }
        }
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C.BG)
    .bindSheet($$this.showBindSheet, this.bindSheetBuilder(), sheetAt(this.areaW, {
      height: Fit.scaled(500),
      dragBar: true,
      showClose: false,
      backgroundColor: C.CARD,
      onDisappear: () => {
        // 绑定成功后收起,直接回总览页看新老人的实时情况
        if (this.goOverviewAfterBind) {
          this.goOverviewAfterBind = false;
          this.familyTab = 0;
        }
      }
    }))
  }

  // 「添加老人」半模态(内容见 BindElderSheet)
  @Builder
  bindSheetBuilder() {
    BindElderSheet({
      onClose: () => {
        this.showBindSheet = false;
      },
      onBound: (name: string) => {
        this.showBindSheet = false;
        this.goOverviewAfterBind = true;
        Notice.toast(this.getUIContext(), `已绑定并切换为 ${name} 的独立档案`, 2000);
      }
    })
  }
}
