#!/usr/bin/env bash
# 装临时工程里刚编好的包(先 bash zc-build.sh sync && bash zc-build.sh nosync),冷启动直接停在老人端"我的",截一张图。
# 手机闲着才做:先看 zc-busy.sh,再拿 ui.sh 那把会话锁。日志录在 /tmp/zc-verify.log
# 用法:bash zc-verify.sh [截图标签]        截图在 %P%\shots\<标签>-NN.jpeg
set -u
TAG=${1:-zc7}
P=/d/www/com/yian/%P%
SN=FMR0224106001273
HDC="/d/DevEcoStudioproject/devecostudio-windows-26.0.0.851/DevEco Studio/sdk/default/openharmony/toolchains/hdc.exe"
HAP='D:\www\com\yian_zc_scratch\entry\build\default\outputs\default\entry-default-signed.hap'
LOCK=/tmp/yian-phone.lock
st=$(bash "$P/zc-busy.sh" 2>/dev/null | tr -d '\r')
case "$st" in
  free*) ;;
  *) echo "手机有人用,不装: $st"; exit 4 ;;
esac
w=0
until mkdir "$LOCK" 2>/dev/null; do w=$((w + 1)); [ $w -ge 4 ] && { echo "别的会话正拿着锁,不装"; exit 4; }; sleep 3; done
trap 'rmdir "$LOCK" 2>/dev/null' EXIT
export MSYS_NO_PATHCONV=1
echo "$(date +%H:%M:%S) 安装"
"$HDC" -t $SN install -r "$HAP" 2>&1 | tr -d '\r' | tail -2
rm -f /tmp/zc-verify.log
(timeout 200 "$HDC" -t $SN hilog > /tmp/zc-verify.log 2>/dev/null &)
sleep 1
"$HDC" -t $SN shell aa start -a EntryAbility -b com.yian.saiti --ps targetTab settings >/dev/null 2>&1
sleep 6
echo "$(date +%H:%M:%S) 前台: $(bash "$P/ui.sh" top 2>/dev/null | tr -d '\r')"
bash "$P/ui.sh" shot "$TAG-me" 2>&1 | tail -1
