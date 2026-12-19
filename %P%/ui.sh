#!/usr/bin/env bash
# 在真机上带着"前台保护"操作颐安守护(补 phone.sh 的不足):只有确认前台就是颐安守护时才点击 / 按键 / 截图。
# 起因:2026-12-16 用 phone.sh 按坐标点标签页时,用户正在用"信息"应用,点击落进了短信列表。phone.sh 只适合
# 确认手机闲着的时候用;用户可能同时在用手机时用这个脚本。
# 用法(Git Bash):
#   bash ui.sh top                  打印现在前台是哪个应用
#   bash ui.sh go                   把颐安守护调到前台(已经是就不动),等它真的到前台
#   bash ui.sh tap X Y              前台是颐安守护才点,否则不点,返回 2
#   bash ui.sh back                 前台是颐安守护才按返回键
#   bash ui.sh shot [名字]          前台是颐安守护才截屏,存到 %P%\shots\<名字>-NN.jpeg,并打印路径
#   bash ui.sh seq "go|shot home|tap 397 2454|shot med|wait 1|back"
#                                  一串动作用 | 隔开(wait N = 等几秒);中途前台变了就停下来
#   bash ui.sh text X Y 文字         前台是颐安守护才在 (X,Y) 的输入框里输入一段文字(只能英文数字)
#   bash ui.sh swipe X1 Y1 X2 Y2 [速度]
#                                  前台是颐安守护才从 (X1,Y1) 划到 (X2,Y2)。速度是"像素/秒"(600–40000,越大越快),不是毫秒数;
#                                  划同样远的距离,速度越大手越快。例:swipe 630 300 630 150 3000
# 几条硬规矩(都是踩出来的):
#   · 坐标一律用真机像素(1260×2720)。看截图时图会被缩到 927 宽,图上量到的数要乘 1260/927 ≈ 1.36
#   · 底栏正中是红色"紧急呼叫"钮(没有二次确认):落在那一块的点击会先截图确认,是红钮就不点(见下)
#   · 多个会话共用这台手机:tap / back / text / seq 先拿一把锁(/tmp/yian-phone.lock),别的会话正在做一串动作时
#     先等一等(最多 UI_WAIT 秒,默认 45);等不到就什么都不做,返回 4
export MSYS_NO_PATHCONV=1
HDC="/d/DevEcoStudioproject/devecostudio-windows-26.0.0.851/DevEco Studio/sdk/default/openharmony/toolchains/hdc.exe"
T=${TARGET:-FMR0224106001273}
BUNDLE=com.yian.saiti
SHOTS='D:\www\com\yian\%P%\shots'
h() { "$HDC" -t $T "$@"; }

# 前台窗口的名字:窗口管理器_dump_ 里"Focus window: N"指向的那一行。颐安守护的主窗口叫 saiti0(包名最后一段 + 编号),
# 桌面是 SCBDesktop8。(`aa dump -l` 里没有可靠的"谁在前台",别用它)
top() {
  h shell "hidumper -s WindowManagerService -a -a" 2>/dev/null | awk '
    $4 ~ /^[0-9]+$/ && NF >= 12 { row[$4] = $1 }
    /^Focus window:/ { n = row[$3]; sub(/\r$/, "", n); print n }'
}

mine() { top | awk '/^saiti[0-9]+\r?$/ { ok = 1 } END { exit ok ? 0 : 1 }'; }

# 用户正在用别的应用(前台不是桌面 / 系统面板,也不是颐安守护):这时先等,不要把人家的页面顶掉
other_app() { top | awk 'NF && !/^saiti[0-9]+\r?$/ && !/^SCB/ { ok = 1 } END { exit ok ? 0 : 1 }'; }

go() {
  local i
  for i in 1 2 3 4 5 6; do
    if mine; then echo "前台已经是颐安守护"; return 0; fi
    if ! other_app; then break; fi
    sleep 2
  done
  if mine; then echo "前台已经是颐安守护"; return 0; fi
  if other_app; then echo "用户正在用别的应用($(top)),这次没调到前台"; return 1; fi
  h shell aa start -a EntryAbility -b $BUNDLE >/dev/null 2>&1
  for i in 1 2 3 4 5 6 7 8 9 10; do
    sleep 0.5
    if mine; then sleep 1; echo "已调到前台"; return 0; fi
  done
  echo "没调到前台(现在是:$(top))"; return 1
}

# 底栏正中那一块(真机像素 x 500–760,y 2270–2550)在老人端的 4 个标签页上是红色"紧急呼叫"钮:它没有二次确认,
# 一点就记一条紧急告警、通知家人端并拉起拨号。按坐标点标签页时很容易落进去(2026-12-17 把"健康"标签的点估成了
# 缩略图坐标,结果点在了红钮上)。全屏页面的同一位置常是"保存"这类按钮,所以不能按坐标一刀切:先截一张图,
# 那一点四周真是红钮的红(见 soscheck.ps1)才不点;截图 / 判断失败也不点。真要测红钮:YES_SOS=1 bash ui.sh tap …
# 注意:坐标一律用真机像素(1260×2720)。看截图时工具会把图缩小到 927 宽,图上量到的数要乘 1260/927 ≈ 1.36
sos_zone() { [ "$1" -ge 500 ] && [ "$1" -le 760 ] && [ "$2" -ge 2270 ] && [ "$2" -le 2550 ]; }

on_sos() {   # 返回 0 = 这一点是红钮(或者没法确认)
  local g
  h shell snapshot_display -f /data/local/tmp/ya_guard.jpeg >/dev/null 2>&1
  h file recv /data/local/tmp/ya_guard.jpeg 'D:\www\com\yian\%P%\ya_guard.jpeg' >/dev/null 2>&1
  h shell rm /data/local/tmp/ya_guard.jpeg >/dev/null 2>&1
  g=$(powershell -NoProfile -ExecutionPolicy Bypass -File 'D:\www\com\yian\%P%\soscheck.ps1' -X "$1" -Y "$2" \
      -Path 'D:\www\com\yian\%P%\ya_guard.jpeg' 2>/dev/null | tr -d '\r')
  [ "$g" = "OK" ] && return 1
  return 0
}

# 多个会话共用这台手机:tap / back / text / seq 会先拿着这把锁,别的会话的 ui.sh 先等一等(最多 UI_WAIT 秒,默认 45),
# 免得两边在同一屏上互相乱点(2026-12-17 两个会话同时在"添加药品"页上点,页面被对方切走了,点击落进了对方的流程)。
# 锁就是一个目录(mkdir 是原子的);超过 1 分钟没释放当作持有人异常退出了,自动接管。等不到锁就什么都不做,返回 4
LOCK='/tmp/yian-phone.lock'
lock_take() {   # 返回 0 = 拿到锁(本脚本退出时自动释放)
  local waited=0
  while ! mkdir "$LOCK" 2>/dev/null; do
    if [ -n "$(find "$LOCK" -maxdepth 0 -mmin +1 2>/dev/null)" ]; then rm -rf "$LOCK"; continue; fi
    if [ "$waited" -ge "${UI_WAIT:-45}" ]; then
      echo "另一个会话正在用手机(等了 ${waited} 秒),这次没有动"; return 4
    fi
    [ "$waited" -eq 0 ] && echo "另一个会话正在用手机,等一等…"
    sleep 1; waited=$((waited + 1))
  done
  echo "$$ $(date +%T)" > "$LOCK/owner"
  trap 'rm -rf "$LOCK"' EXIT
  trap 'exit 130' INT TERM
  return 0
}

tap() {
  if ! mine; then echo "前台是 $(top),不是颐安守护,没有点击"; return 2; fi
  if [ "${YES_SOS:-0}" != "1" ] && sos_zone "$1" "$2" && on_sos "$1" "$2"; then
    echo "($1,$2) 落在红色紧急呼叫钮里(或没法确认),没有点击;真要测它:YES_SOS=1"
    return 3
  fi
  h shell uitest uiInput click "$1" "$2" >/dev/null 2>&1
}

# 在 (X,Y) 的输入框里输入一段文字(英文 / 数字;中文输不进去)。输入法会弹出来,盖住页面下半截
text() {
  if ! mine; then echo "前台是 $(top),不是颐安守护,没有输入"; return 2; fi
  h shell uitest uiInput inputText "$1" "$2" "$3" >/dev/null 2>&1
}

back() {
  if ! mine; then echo "前台是 $(top),不是颐安守护,没有按键"; return 2; fi
  h shell uitest uiInput keyEvent Back >/dev/null 2>&1
}

# 从 (X1,Y1) 划到 (X2,Y2),速度默认 600 像素/秒。起点落在红钮里同样先确认(划动一般点不着按钮,保险起见)
swipe() {
  if ! mine; then echo "前台是 $(top),不是颐安守护,没有划"; return 2; fi
  if [ "${YES_SOS:-0}" != "1" ] && sos_zone "$1" "$2" && on_sos "$1" "$2"; then
    echo "($1,$2) 落在红色紧急呼叫钮里(或没法确认),没有划;真要测它:YES_SOS=1"
    return 3
  fi
  h shell uitest uiInput swipe "$1" "$2" "$3" "$4" "${5:-600}" >/dev/null 2>&1
}

shot() {
  local name n f
  if ! mine; then echo "前台是 $(top),不是颐安守护,没有截屏"; return 2; fi
  name=${1:-phone}
  n=$(ls "/d/www/com/yian/%P%/shots/$name"-*.jpeg 2>/dev/null | wc -l)
  n=$((n + 1))
  f=$(printf '%s\\%s-%02d.jpeg' "$SHOTS" "$name" "$n")
  h shell snapshot_display -f /data/local/tmp/ya_shot.jpeg >/dev/null 2>&1
  h file recv /data/local/tmp/ya_shot.jpeg "$f" >/dev/null 2>&1
  h shell rm /data/local/tmp/ya_shot.jpeg >/dev/null 2>&1
  echo "/d/www/com/yian/%P%/shots/$name-$(printf %02d $n).jpeg"
}

seq() {
  local step cmd rc
  # 整串动作期间拿着锁:别的会话的 ui.sh 会等这一串做完再动
  lock_take || return $?
  IFS='|' read -r -a steps <<< "$2"
  for step in "${steps[@]}"; do
    read -r -a argv <<< "$step"
    cmd=${argv[0]}
    case "$cmd" in
      # 每个动作前都先确保颐安守护在前台(用户正在用别的应用时 go 会等一等);调不到就停
      go)   go || return 1 ;;
      tap)  go >/dev/null || return 1; tap "${argv[1]}" "${argv[2]}" || return 2 ;;
      back) go >/dev/null || return 1; back || return 2 ;;
      text) go >/dev/null || return 1; text "${argv[1]}" "${argv[2]}" "${argv[3]}" || return 2 ;;
      swipe) go >/dev/null || return 1; swipe "${argv[1]}" "${argv[2]}" "${argv[3]}" "${argv[4]}" "${argv[5]}" || return 2 ;;
      # 发一条测试用的"新消息"(从电脑上冒充家人手机,见 xiaoyi/xy-msg.cjs):用来让顶部的消息条弹出来。
      # 这里给 node 的路径要写成 D:/…:本脚本关了路径转换,/d/… 这种写法 node 打不开(2026-12-17 就这样静默失败过一次)
      msg)  go >/dev/null || return 1; h fport tcp:18830 tcp:1883 >/dev/null 2>&1
            node "D:/www/com/yian/%P%/xiaoyi/xy-msg.cjs" 127.0.0.1 18830 "${argv[1]:-测试消息}" 2>&1 | tail -1 ;;
      shot) go >/dev/null || return 1; shot "${argv[1]}" || return 2 ;;
      wait) sleep "${argv[1]:-1}" ;;
      top)  echo "前台:$(top)" ;;
      '') ;;
      *) echo "不认识的动作:$cmd"; return 3 ;;
    esac
  done
}

case "$1" in
  top)  top ;;
  go)   go ;;
  shot) shot "$2" ;;
  tap)  lock_take || exit $?; tap "$2" "$3" ;;
  back) lock_take || exit $?; back ;;
  text) lock_take || exit $?; text "$2" "$3" "$4" ;;
  swipe) lock_take || exit $?; swipe "$2" "$3" "$4" "$5" "$6" ;;
  seq)  seq "$@" ;;
  *) echo "用法见文件头"; exit 1 ;;
esac
