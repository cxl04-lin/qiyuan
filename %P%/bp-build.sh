#!/usr/bin/env bash
# 蓝牙血压计这条线自己的编译脚本:把真工程同步到独立的副本里再打包,不碰真工程的 build 目录(别的会话 / DevEco 可能正在那里编译)。
# 用法:
#   bash bp-build.sh            同步源码 + 编译,只报 ArkTS 这一步的结果
#   bash bp-build.sh install    同步 + 编译 + 覆盖安装到手机(和别的会话装的是同一个包名,别人在用手机时别装)
#   bash bp-build.sh hap        只打印副本里打好的包的路径
SRC=/d/www/com/yian
DST=/d/www/com/yian_bp_scratch   # 路径里不能带 %(hvigor 不认),所以放在真工程旁边
LOG="/d/www/com/yian/%P%/bp-build.log"
HAP='D:\www\com\yian_bp_scratch\entry\build\default\outputs\default\entry-default-signed.hap'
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

# 别的会话改到一半、编译不过的文件:只在副本里打个最小补丁让这一份编得过(真工程一个字不动,他们自己会修)
localpatch() {
  local f="$DST/entry/src/main/ets/common/Notice.ets"
  if grep -q "private onTouch(e: TouchEvent)" "$f"; then
    sed -i 's/private onTouch(e: TouchEvent)/private onCardTouch(e: TouchEvent)/; s/this.onTouch(/this.onCardTouch(/g' "$f"
    echo "  (副本里临时把 NoticeCard 的 onTouch 改名,绕开别的会话改到一半的编译错误)"
  fi
}

hdc_install() {
  MSYS_NO_PATHCONV=1 "$DEVECO/sdk/default/openharmony/toolchains/hdc.exe" -t "${TARGET:-FMR0224106001273}" install -r "$HAP" 2>&1 | tail -2
}

report() {
  sed -i 's/\x1b\[[0-9;]*m//g' "$LOG"
  if grep -q "ArkTS:ERROR" "$LOG"; then
    echo "ArkTS 编译失败:"
    grep -A6 "ArkTS:ERROR" "$LOG" | cut -c1-320 | head -${LINES_MAX:-120}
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

case "$1" in
  sync)      sync && echo "已同步到 $DST" ;;
  nosync)    build ;;
  install)   sync && build && hdc_install ;;
  hap)       echo "$HAP" ;;
  *)         sync && build ;;
esac
