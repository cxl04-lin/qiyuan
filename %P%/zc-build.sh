#!/usr/bin/env bash
# 在副本里编译:不碰真工程的 build 目录。
# 真工程里可能同时有 DevEco / 别的会话在编译和装包,两边同时写同一个 build 目录会撞上。
# 这里把源码同步到 %P%\_scratch 再调 hvigor,产物也在副本里(entry\build\default\outputs\default\entry-default-signed.hap)。
# 用法:
#   bash zc-build.sh            同步源码 + 编译,只报 ArkTS 这一步的结果
#   bash zc-build.sh nosync     不同步,直接编译副本(在副本里改代码试错时用)
#   bash zc-build.sh install    同步 + 编译 + 覆盖安装到手机
#   bash zc-build.sh hap        只打印副本里打好的包的路径
SRC=/d/www/com/yian
DST=/d/www/com/yian_zc_scratch   # 路径里不能带 %(hvigor 不认),所以放在真工程的旁边、不放 %P% 里
LOG="/d/www/com/yian/%P%/zc-build.log"
HAP='D:\www\com\yian_zc_scratch\entry\build\default\outputs\default\entry-default-signed.hap'
DEVECO="/d/DevEcoStudioproject/devecostudio-windows-26.0.0.851/DevEco Studio"
export DEVECO_SDK_HOME='D:\HarmonyOS-SDK-26'
# 打包要用 DevEco 自带的 java(PATH 上的 Oracle java 会让打包进程崩溃)
export JAVA_HOME='D:\DevEcoStudioproject\devecostudio-windows-26.0.0.851\DevEco Studio\jbr'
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
}

hdc_install() {
  "/d/DevEcoStudioproject/devecostudio-windows-26.0.0.851/DevEco Studio/sdk/default/openharmony/toolchains/hdc.exe" -t "${TARGET:-FMR0224106001273}" install -r "$HAP" 2>&1 | tail -2
}

report() {
  sed -i 's/\x1b\[[0-9;]*m//g' "$LOG"
  if grep -q "ArkTS:ERROR" "$LOG"; then
    echo "ArkTS 编译失败:"
    grep -A6 "ArkTS:ERROR" "$LOG" | cut -c1-300 | head -${LINES_MAX:-150}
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
