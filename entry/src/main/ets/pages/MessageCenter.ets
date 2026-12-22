// 消息中心(老人端 / 家人端共用,亮色版):没有单独的设计稿,按同一套风格做成白卡片列表 ——
// 每条消息是头像(按类型的图标)+ 标题(类型 · 发件人)+ 正文摘要 + 时间,没读过的用一个点标出来;
// 点一条展开全文和详情(来电可以回拨),同时标为已读。页头下面一行是同步状态和未读数,底部是发消息的输入栏。
// 过滤规则(周报只显示自己发出或发给自己的)、回拨、发消息的逻辑和原来一样。
import { router } from '@kit.ArkUI';
import { C, fx, gBrand, shBtn, shCard, sr } from '../common/Theme';
import { Store } from '../common/Store';
import { CmdMessage } from '../common/Model';
import { SyncService } from '../common/SyncService';
import { Ic } from '../common/Ui';
import { Fit, FitFrame } from '../common/Fit';
import { Avatar, CircleBtn, Glow, St, WhiteCard } from '../common/Kit';
import { goMainTab, SubPage } from '../common/Dash';
import { NAV_ITEMS as ELDER_NAV } from './ElderMain';
import { NAV_ITEMS as FAMILY_NAV } from './FamilyMain';

// 顶部导航:左边一个白色圆钮(返回),标题居中(不是标签页那种大标题),右上角留空
@Component
struct McNavBar {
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
        .fontSize(sr(23, 21))
        .fontWeight(FontWeight.Bold)
        .fontColor(C.TEXT)
        .maxLines(1)
    }
    .width('100%')
  }
}

// 品牌色渐变的圆钮:输入栏右侧的“发送”
@Component
struct McRoundBtn {
  @Prop icon: string = '';
  onTap: () => void = (): void => {
  };

  build() {
    Row() {
      Ic({ name: this.icon, sz: fx(20), color: C.WHITE, sw: 2.4 })
    }
    .width(sr(44, 40))
    .height(sr(44, 40))
    .justifyContent(FlexAlign.Center)
    .borderRadius(999)
    .linearGradient(gBrand())
    .shadow(shBtn())
    .flexShrink(0)
    .onClick(() => {
      this.onTap();
    })
  }
}

@Entry
@Component
struct MessageCenter {
  @StorageLink('messages') messages: CmdMessage[] = [];
  @StorageLink('role') role: string = 'elder';
  @State inputText: string = '';
  @State selectedId: string = '';
  // 页面可用宽度(vp):宽屏(平板 / 电脑)时不画页头那团光晕,见 pageBody
  @StorageLink('fitAreaW') areaW: number = 0;

  aboutToAppear(): void {
    Store.init();
    Store.refreshLocalReportsForCurrentFamily();
    Store.pullSharedReports();
  }

  private wide(): boolean {
    return this.areaW >= Fit.BREAK_MD;
  }

  private kindLabel(kind: string): string {
    if (kind === 'call') { return '来电'; }
    if (kind === 'reminder') { return '提醒'; }
    if (kind === 'medTaken') { return '打卡'; }
    if (kind === 'sos') { return '紧急'; }
    if (kind === 'ai') { return 'AI问答'; }
    if (kind === 'report') { return '周报分享'; }
    return '消息';
  }

  private kindIcon(kind: string): string {
    if (kind === 'call') { return 'phone'; }
    if (kind === 'reminder') { return 'pill'; }
    if (kind === 'medTaken') { return 'check'; }
    if (kind === 'sos') { return 'alert'; }
    if (kind === 'ai') { return 'spark'; }
    if (kind === 'report') { return 'file'; }
    return 'chat';
  }

  private isMine(m: CmdMessage): boolean {
    if (m.kind === 'report') {
      const myName: string = Store.familyName().trim();
      if (myName.length > 0) {
        return m.fromName.indexOf(myName) >= 0;
      }
    }
    return m.fromRole === this.role;
  }

  // 过滤出与当前角色/身份相关的消息(周报仅显示自己发出或发给自己的)。
  // 家人端一次只看一位老人:别的老人的吃药打卡、提醒、周报不混进来,只列当前这位老人的(见 Store.messageShownNow)
  private visibleMessages(): CmdMessage[] {
    const mine: CmdMessage[] = this.messages.filter((m: CmdMessage): boolean => Store.messageShownNow(m));
    if (this.role !== 'family') {
      return mine.filter((m: CmdMessage): boolean => m.kind !== 'report');
    }
    const myName: string = Store.familyName().trim();
    if (myName.length === 0) {
      return mine;
    }
    return mine.filter((m: CmdMessage): boolean => {
      if (m.kind !== 'report') {
        return true;
      }
      const sentByMe: boolean = m.fromName.indexOf(myName) >= 0;
      const toMe: boolean = m.text.indexOf(`分享给`) >= 0 && m.text.indexOf(myName) >= 0;
      return sentByMe || toMe;
    });
  }

  // 列表里这一行的标题:消息类型 + 是谁发来的(没有名字就只有类型)
  private rowTitle(m: CmdMessage): string {
    return m.fromName.length > 0 ? `${this.kindLabel(m.kind)} · ${m.fromName}` : this.kindLabel(m.kind);
  }

  // 消息状态说成人话;对不上的原样显示
  private statusLabel(status: string): string {
    if (status === 'incoming') { return '未接'; }
    if (status === 'answered') { return '已接'; }
    if (status === 'sent') { return '已发出'; }
    return status;
  }

  private send(): void {
    const text: string = this.inputText.trim();
    if (text.length === 0) { return; }
    this.inputText = '';
    Store.sendMessage('chat', text);
  }

  // 一条消息:头像 + 标题 + 正文摘要 + 时间;点一下展开全文和详情(来电可以回拨),同时标为已读。
  // 展开状态、未读点都读的是页面上的状态,点过之后这一行会自己重新画
  @Builder
  msgRow(m: CmdMessage, last: boolean) {
    Column({ space: sr(8, 6) }) {
      Row({ space: sr(12, 10) }) {
        // 头像:按消息类型的图标;没读过的紧急呼救是红色
        Avatar({ icon: this.kindIcon(m.kind), kind: m.kind === 'sos' && !m.read ? 'sos' : '' })
        Column({ space: sr(3, 2) }) {
          Row({ space: sr(6, 5) }) {
            // 未读:一个点(紧急呼救是红点,其它是品牌色)
            if (!m.read && !this.isMine(m)) {
              Column()
                .width(sr(8, 7))
                .height(sr(8, 7))
                .borderRadius(999)
                .backgroundColor(m.kind === 'sos' ? C.SOS : C.PRIMARY)
                .flexShrink(0)
            }
            Text(this.rowTitle(m))
              .fontSize(sr(17, 16))
              .fontWeight(FontWeight.Medium)
              .fontColor(m.kind === 'sos' && !m.read ? C.SOS_TX : C.TEXT)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            // 自己发出去的:标题后面跟一个灰色小字
            if (this.isMine(m)) {
              Text('我发出')
                .fontSize(sr(12, 11))
                .fontWeight(FontWeight.Bold)
                .fontColor(C.MUTED)
                .flexShrink(0)
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
          // 收起时只露两行摘要,展开后看全文
          Text(m.text)
            .fontSize(sr(14, 13))
            .fontColor(C.MUTED)
            .lineHeight(sr(20, 18))
            .maxLines(this.selectedId === m.id ? 20 : 2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        Column({ space: sr(3, 2) }) {
          Text(m.time)
            .fontSize(sr(12, 11))
            .fontColor(C.MUTED)
            .maxLines(1)
          Ic({ name: this.selectedId === m.id ? 'down' : 'right', sz: sr(16, 15), color: C.CHEV, sw: 2.2 })
        }
        .alignItems(HorizontalAlign.End)
        .flexShrink(0)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)

      // 展开的详情
      if (this.selectedId === m.id) {
        Column({ space: sr(6, 5) }) {
          Text(`来自：${m.fromName} · ${m.time}`)
            .fontSize(sr(13, 12))
            .fontColor(C.MUTED)
          Text(`${this.kindLabel(m.kind)} · ${this.statusLabel(m.status)}`)
            .fontSize(sr(13, 12))
            .fontColor(C.MUTED)
          if (m.kind === 'call') {
            // 来电记录可直接回拨对方的真实号码
            Row({ space: sr(8, 6) }) {
              CircleBtn({
                icon: 'phone', d: 38, onTap: () => {
                  Store.dialBack(this.getUIContext(), m);
                }
              })
              Text('回拨')
                .fontSize(sr(15, 14))
                .fontWeight(FontWeight.Bold)
                .fontColor(C.PRIMARY_DK)
            }
            .alignItems(VerticalAlign.Center)
            .onClick(() => {
              Store.dialBack(this.getUIContext(), m);
            })
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ left: sr(12, 10), right: sr(12, 10), top: sr(10, 8), bottom: sr(4, 3) })
        .backgroundColor(C.GRAY)
        .borderRadius(fx(14))
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ top: sr(12, 10), bottom: sr(10, 8) })
    .border({ width: { bottom: last ? 0 : 0.8 }, color: { bottom: C.LINE } })
    .onClick(() => {
      this.selectedId = this.selectedId === m.id ? '' : m.id;
      Store.markMessageRead(m.id);
    })
  }

  // 页面主体:外面套一层适配外框,平板上按手机版式等比放大(见下面的 build)
  @Builder
  pageBody() {
    // 光晕只有 220 高、按贴着页面顶部画的,所以 Stack 写明顶部对齐(默认是居中,会把光晕放到屏幕中部)
    Stack({ alignContent: Alignment.Top }) {
      // 平板 / 电脑上这一页是居中限宽的一栏,光晕贴在这一栏的左上角只剩半团,不好看,不画
      if (!this.wide()) {
        Glow()
      }
      Column() {
      McNavBar({
        title: '消息中心', onTap: () => {
          router.back();
        }
      })
        .width('100%')
        .padding({ left: sr(16, 14), right: sr(16, 14), top: sr(10, 8), bottom: sr(6, 5) })

        // 一行小字:两台手机是不是连着 + 还有没有没读的
        Row({ space: sr(8, 6) }) {
          St({
            text: SyncService.isConnected() ? '家人端与老人端实时同步已就绪' : '当前为本机守护同步模式',
            kind: SyncService.isConnected() ? 'ok' : 'muted'
          })
          Blank()
          if (Store.unreadCount() > 0) {
            St({ text: `未读 ${Store.unreadCount()} 条`, kind: 'warn' })
          }
        }
        .width('100%')
        .padding({ left: sr(22, 19), right: sr(22, 19), top: sr(2, 2), bottom: sr(6, 5) })
        .alignItems(VerticalAlign.Center)

        // 消息列表:一张白卡片,一行一条
        if (this.visibleMessages().length === 0) {
          // 外面垫一层普通容器来放边距:带内容块的自定义组件后面不能再链属性
          Column() {
            WhiteCard() {
              Column({ space: sr(6, 5) }) {
                Text('还没有消息')
                  .fontSize(sr(18, 16))
                  .fontWeight(FontWeight.Bold)
                  .fontColor(C.TEXT)
                Text('来电、吃药提醒、紧急呼救和家人发来的消息都会在这里')
                  .fontSize(sr(14, 13))
                  .fontColor(C.MUTED)
                  .lineHeight(sr(20, 18))
                  .textAlign(TextAlign.Center)
              }
              .width('100%')
              .padding({ top: sr(28, 22), bottom: sr(28, 22) })
              .alignItems(HorizontalAlign.Center)
            }
          }
          .width('100%')
          .padding({ left: sr(16, 14), right: sr(16, 14), top: sr(4, 2) })
        } else {
          // 外面垫一层容器来放边距:卡片自己是通栏宽度,再挂左右外边距会顶出屏幕
          Column() {
            List() {
              ForEach(this.visibleMessages(), (m: CmdMessage, idx: number) => {
                ListItem() {
                  this.msgRow(m, idx === this.visibleMessages().length - 1)
                }
              }, (m: CmdMessage): string => m.id)
            }
            .width('100%')
            .height('100%')
            .padding({ left: sr(16, 14), right: sr(16, 14) })
            .backgroundColor(C.CARD)
            .borderRadius(fx(24))
            .shadow(shCard())
            .clip(true)
            .scrollBar(BarState.Off)
          }
          .width('100%')
          .layoutWeight(1)
          .padding({ left: sr(16, 14), right: sr(16, 14), top: sr(4, 2), bottom: sr(8, 6) })
        }

        // 发消息:输入框胶囊 + 右侧一个发送的圆钮(键盘上的发送键也能发)
        Column() {
          Row({ space: sr(8, 7) }) {
            TextInput({ placeholder: '输入消息…', text: this.inputText })
              .fontSize(sr(17, 16))
              .fontColor(C.TEXT)
              .placeholderColor(C.CHEV)
              .backgroundColor(Color.Transparent)
              .padding({ left: 0, right: 0 })
              .height(sr(44, 40))
              .layoutWeight(1)
              .onChange((v: string) => {
                this.inputText = v;
              })
              .onSubmit(() => this.send())
            McRoundBtn({
              icon: 'send', onTap: () => this.send()
            })
          }
          .width('100%')
          .padding({ left: fx(20), right: sr(6, 5), top: sr(6, 5), bottom: sr(6, 5) })
          .backgroundColor(C.RAISED)
          .borderRadius(999)
          .shadow(shCard())
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
        .padding({ left: sr(16, 14), right: sr(16, 14), top: sr(10, 8), bottom: sr(18, 16) })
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
      FitFrame() {
        // 宽屏(平板 / 电脑):左边是主界面那条侧边导航,这一页的内容居中限宽;手机上就是原来的整页
        SubPage({
          items: this.role === 'family' ? FAMILY_NAV : ELDER_NAV,
          role: this.role,
          name: this.role === 'family' ? Store.familyName() : Store.elderName(),
          onPick: (idx: number): void => {
            goMainTab(this.role, idx);
          },
          content: (): void => { this.pageBody(); }
        })
      }
    }
    .width('100%')
    .height('100%')
  }
}
