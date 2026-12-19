#!/usr/bin/env bash
# 在模拟器上颐安守护的多端界面时用的小工具(2026-12-18):自动找 hdc 里 127.0.0.1:端口 那台模拟器,
# 只对它操作,不碰真机(FMR…)和用户那台真电脑(59C…)。
# 装的包用 emu-build.sh 打(隔离包,连不到电脑上的服务器和手机)。
# 用法(Git Bash):
#   bash emu.sh install            把隔离包装到模拟器
#   bash emu.sh go                 拉起颐安守护
#   bash emu.sh shot [名字]        截整块屏幕,存到 %P%\shots-emu\<名字>-NN.jpeg(默认叫 emu)
#   bash emu.sh tap X Y            点一下(模拟器屏幕像素,电脑模拟器是 3120×2080)
#   bash emu.sh swipe X1 Y1 X2 Y2 [速度=像素/秒]   从一点划到另一点(滚页面)
#   bash emu.sh drag X1 Y1 X2 Y2 [速度=像素/秒]    按住拖(EMU_FLOAT 包里拖窗口边线改大小)
#   bash emu.sh key back|home      按返回 / 回桌面
#   bash emu.sh top                现在前台是哪个窗口,以及本应用窗口的位置和大小(像素)
# 看截图时图会被缩小,图上量到的数要按 3120 / 图宽 换算回像素。
export MSYS_NO_PATHCONV=1
HDC="/d/DevEcoStudioproject/devecostudio-windows-26.0.0.851/DevEco Studio/sdk/default/openharmony/toolchains/hdc.exe"
BUNDLE=com.yian.saiti
OUT='D:\www\com\yian\%P%\shots-emu'   # 单独一个目录:shots 是真机截图,别的会话靠"shots 里最近有没有新图"判断手机是否有人在做一串动作
HAP='D:\www\com\yian_emu_scratch\entry\build\default\outputs\default\entry-default-signed.hap'

target() {
  local t
  t=$("$HDC" list targets 2>/dev/null | tr -d ' \r' | grep -m1 -E '^127\.0\.0\.1:[0-9]+$')
  if [ -z "$t" ]; then
    echo "没找到模拟器(hdc 里没有 127.0.0.1:端口 的设备)" >&2
    return 1
  fi
  echo "$t"
}

next_name() {
  local base=$1 i=1
  while [ -e "$OUT\\${base}-$(printf '%02d' $i).jpeg" ]; do i=$((i+1)); done
  printf '%s-%02d' "$base" "$i"
}

cmd=$1; shift
T=$(target) || exit 3
h() { "$HDC" -t "$T" shell "$@"; }
case "$cmd" in
  install) "$HDC" -t "$T" install -r "$HAP" 2>&1 | tail -1 ;;
  go)      h "aa start -a EntryAbility -b $BUNDLE" 2>&1 | tail -1 ;;
  shot)
    n=$(next_name "${1:-emu}")
    h "snapshot_display -f /data/local/tmp/yian_emu.jpeg" >/dev/null 2>&1
    "$HDC" -t "$T" file recv /data/local/tmp/yian_emu.jpeg "$OUT\\${n}.jpeg" >/dev/null 2>&1
    h "rm -f /data/local/tmp/yian_emu.jpeg" >/dev/null 2>&1
    echo "$OUT\\${n}.jpeg" ;;
  tap)    h "uitest uiInput click $1 $2" 2>&1 | tail -1 ;;
  swipe)  h "uitest uiInput swipe $1 $2 $3 $4 ${5:-600}" 2>&1 | tail -1 ;;
  # 按住拖到另一点(拖窗口边线改大小要用 drag,swipe 不带动窗口)
  drag)   h "uitest uiInput drag $1 $2 $3 $4 ${5:-600}" 2>&1 | tail -1 ;;
  key)    h "uitest uiInput keyEvent $1" 2>&1 | tail -1 ;;
  # 关掉应用(要从头走一遍时用;aa force-stop)
  stop)   h "aa force-stop $BUNDLE" >/dev/null 2>&1 ;;
  # 别的会话最近 N 秒(默认 150)既没往 shots-emu 里存新图、也没往模拟器里装包 → 退出码 0(可以放心操作)。
  # 用法:until bash emu.sh quiet 150; do sleep 20; done
  quiet)
    n=$(find "$OUT" -type f ! -name 'wd*' -newermt "-${2:-150} seconds" 2>/dev/null | wc -l)
    ut=$(h "bm dump -n $BUNDLE" 2>/dev/null | grep -m1 -oE '"updateTime": *[0-9]{13}' | grep -oE '[0-9]{13}')
    age=$(( $(date +%s) - ${ut:-0} / 1000 ))
    [ "$n" = "0" ] && [ "$age" -ge "${2:-150}" ] ;;
  top)
    h "hidumper -s WindowManagerService -a -a" 2>&1 | grep -E "^WindowName|^Focus window|saiti|SCBDesktop" | cut -c1-160 ;;
  *) echo "用法见文件头"; exit 1 ;;
esac
