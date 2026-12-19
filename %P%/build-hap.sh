#!/usr/bin/env bash
# 用 DevEco Studio 自带的 node + hvigor 在命令行编译鸿蒙工程(主要用来做 ArkTS 编译检查)。
# 改完 .ets 之后跑一下:没有 ERROR 就说明语法和类型检查过了。
# 这个版本的 DevEco 是一体化安装,SDK 在它自己的 sdk 目录里(2026-12-16 已把 DevEco 整个挪到纯英文路径 D:\DevEcoStudioproject)。
# DEVECO_SDK_HOME 指向 D:\HarmonyOS-SDK-26 这个目录联接(指向下面的 sdk 目录);以后再挪 DevEco 的位置,要把联接一起重指。
DEVECO="/d/DevEcoStudioproject/devecostudio-windows-26.0.0.851/DevEco Studio"
export DEVECO_SDK_HOME='D:\HarmonyOS-SDK-26'
# 打包(PackageHap)要用 DevEco 自带的 java:PATH 上的 Oracle java 会让打包进程直接崩溃(3221226505)
export JAVA_HOME='D:\DevEcoStudioproject\devecostudio-windows-26.0.0.851\DevEco Studio\jbr'
export PATH="$DEVECO/jbr/bin:$PATH"
cd /d/www/com/yian || exit 2
"$DEVECO/tools/node/node.exe" "$DEVECO/tools/hvigor/bin/hvigorw.js" --mode module -p module=entry@default -p product=default assembleHap --no-daemon "$@"
