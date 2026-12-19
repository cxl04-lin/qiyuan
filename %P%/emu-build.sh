#!/usr/bin/env bash
# 给模拟器(电脑 / 折叠屏)看多端界面用的隔离包:和 bp-build.sh 一样把真工程同步到独立副本里再打包,
# 但副本里把后台服务器地址改成 127.0.0.1 —— 模拟器里的这一份连不到电脑上的服务器,也连不到手机
# (消息中转默认是 App 自带的"本机托管", fresh 安装不会去连别的设备),所以不会往共用的测试数据里写东西。
# 用法:
#   bash emu-build.sh         同步源码 + 编译(只编,不装;装到哪台用 emu.sh)
#   bash emu-build.sh hap     只打印包的路径
#   EMU_FLOAT=1 bash emu-build.sh   副本里再允许悬浮窗、启动时不最大化(看 600 ~ 839vp 的"平板档":拖窗口宽度)
#   EMU_LOGIN=1 bash emu-build.sh   副本里保留登录页(看它在电脑上的样子;这样进不了后面的页面)
# 这个包只往模拟器里装,别装到手机上(手机上要用能连服务器的那一版)。
SRC=/d/www/com/yian
DST=/d/www/com/yian_emu_scratch   # 路径里不能带 %(hvigor 不认),所以放在真工程旁边
LOG="/d/www/com/yian/%P%/emu-build.log"
HAP='D:\www\com\yian_emu_scratch\entry\build\default\outputs\default\entry-default-signed.hap'
DEVECO="/d/DevEcoStudioproject/devecostudio-windows-26.0.0.851/DevEco Studio"
export DEVECO_SDK_HOME='D:\HarmonyOS-SDK-26'
export JAVA_HOME='/d/DevEcoStudioproject/devecostudio-windows-26.0.0.851/DevEco Studio/jbr'
export PATH="$DEVECO/jbr/bin:$PATH"

sync() {
  mkdir -p "$DST/entry/hvigor" "$DST/hvigor"
  cp -r "$SRC/AppScope" "$DST/"
  rm -rf "$DST/entry/src"
  cp -r "$SRC/entry/src" "$DST/entry/"
  cp "$SRC/entry/build-profile.json5" "$SRC/entry/hvigorfile.ts" "$SRC/entry/obfuscation-rules.txt" \
     "$SRC/entry/oh-package.json5" "$DST/entry/"
  cp "$SRC/build-profile.json5" "$SRC/hvigorfile.ts" "$SRC/oh-package.json5" "$SRC/code-linter.json5" "$DST/"
  cp "$SRC/hvigor/hvigor-config.json5" "$DST/hvigor/"
  localpatch
}

# 只改副本:后台服务器地址指向模拟器自己(那里没有服务,请求立刻失败),不碰真工程
localpatch() {
  local f="$DST/entry/src/main/ets/common/ServerConfig.ets"
  sed -i "s/static readonly DEFAULT_HOST: string = '10.134.10.70';/static readonly DEFAULT_HOST: string = '127.0.0.1';/" "$f"
  if grep -q "DEFAULT_HOST: string = '127.0.0.1'" "$f"; then
    echo "  (副本里的服务器地址已改成 127.0.0.1:隔离包)"
  else
    echo "  !! 没找到 DEFAULT_HOST 那一行,隔离补丁没打上 —— 先别把这个包往模拟器外面装"
  fi
  # 只在副本里跳过登录页(登录要连服务器拿验证码,隔离包连不上),这样才看得到主界面。
  # 要看登录页自己在电脑 / 平板上长什么样时:EMU_LOGIN=1 —— 不打这个补丁,登录页留在那里(这样进不了后面的页面)
  local l="$DST/entry/src/main/ets/pages/Login.ets"
  if [ "${EMU_LOGIN:-0}" = "1" ]; then
    echo "  (EMU_LOGIN=1:副本里保留登录页,用来看它在电脑上的样子)"
  else
    sed -i 's/    if (Persist.isLoggedIn()) {/    if (Persist.isLoggedIn() || !this.autoSkipping) {   \/\/ 模拟器隔离包:跳过登录(进页面时 autoSkipping 一定是 false)/' "$l"
    if grep -q "模拟器隔离包:跳过登录" "$l"; then
      echo "  (副本里的登录页已改成直接进角色页)"
    else
      echo "  !! 没找到登录页的判断行,跳过登录的补丁没打上"
    fi
  fi
  # (以前这里把副本里的 XiaoyiEntry 换成空壳:它引的 @kit.AgentFrameworkKit 在电脑上没有,页面一加载就崩。
  #  2026-12-18 真工程已经把页面对这个入口的引用拿掉了,不再需要那一步;以后把入口加回页面时这里要跟着处理)
  # 要在电脑模拟器上看"平板档"(窗口 600 ~ 839vp)的版式时:EMU_FLOAT=1 bash emu-build.sh ——
  # 只在副本里允许悬浮窗、并且启动时不最大化,装上后把窗口拖窄就能看到窄一档的版式。
  # 真工程里电脑端固定最大化(别的会话定的),这里不动它
  if [ "${EMU_FLOAT:-0}" = "1" ]; then
    sed -i 's/"supportWindowMode": \["fullscreen", "split"\]/"supportWindowMode": ["fullscreen", "split", "floating"]/' "$DST/entry/src/main/module.json5"
    sed -i 's/^      Fit.maximizeOnPc(windowStage);/      \/\/ Fit.maximizeOnPc(windowStage);   \/\/ 模拟器平板档验证:先不最大化/' "$DST/entry/src/main/ets/entryability/EntryAbility.ets"
    echo "  (副本里允许悬浮窗、启动时不最大化:平板档验证用)"
  fi
  # 别的会话改到一半、编译不过的文件:和 bp-build.sh 一样只在副本里绕开
  local n="$DST/entry/src/main/ets/common/Notice.ets"
  if grep -q "private onTouch(e: TouchEvent)" "$n"; then
    sed -i 's/private onTouch(e: TouchEvent)/private onCardTouch(e: TouchEvent)/; s/this.onTouch(/this.onCardTouch(/g' "$n"
    echo "  (副本里临时把 NoticeCard 的 onTouch 改名)"
  fi
}

report() {
  sed -i 's/\x1b\[[0-9;]*m//g' "$LOG"
  if grep -qE "ArkTS:ERROR|ArkTS Compiler Error|COMPILE RESULT:FAIL" "$LOG"; then
    echo "ArkTS 编译失败:"
    grep -E -A5 "ArkTS:ERROR|ArkTS Compiler Error" "$LOG" | cut -c1-320 | head -${LINES_MAX:-120}
    return 1
  fi
  if grep -qE "(Finished|UP-TO-DATE) :entry:default@CompileArkTS" "$LOG"; then
    echo "ArkTS 编译通过 · 警告 $(grep -c 'ArkTS:WARN' "$LOG") 条"
  else
    echo "没走到 ArkTS 编译,前面就失败了:"
    grep -n -B2 -A8 "ERROR" "$LOG" | cut -c1-260 | head -40
    return 1
  fi
}

build() {
  ( cd "$DST" && "$DEVECO/tools/node/node.exe" "$DEVECO/tools/hvigor/bin/hvigorw.js" \
      --mode module -p module=entry@default -p product=default assembleHap --no-daemon ) > "$LOG" 2>&1
  report
}

# EMU_PRE_BUILD=某个脚本:同步完源码、编译之前先执行它 —— 只往副本里加东西做实验用(比如临时的实验页),真工程里不留
prebuild() {
  if [ -n "${EMU_PRE_BUILD:-}" ]; then
    echo "(编译前先执行 EMU_PRE_BUILD)"
    case "$EMU_PRE_BUILD" in
      *.py) py -3 "$EMU_PRE_BUILD" ;;
      *)    bash "$EMU_PRE_BUILD" ;;
    esac
    [ $? -eq 0 ] || return 1
  fi
}

case "$1" in
  hap)       echo "$HAP" ;;
  nosync)    build ;;
  *)         sync && prebuild && build ;;
esac
