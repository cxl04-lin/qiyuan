#!/usr/bin/env bash
# 看真机上颐安守护自己的日志(hilog):后台保活 / 语音 / 在线心跳 / 自动发现 / 外观,以及系统对长时任务的处理。
# 用法:
#   bash zc-log.sh              打印开机到现在、和上面这几件事有关的日志(去掉重复的调试行)
#   bash zc-log.sh clear        清空手机上的日志缓冲(测之前清一次,后面只看新的)
#   bash zc-log.sh live [秒]    连着看 N 秒(默认 15)
#   bash zc-log.sh any 关键字    按任意关键字过滤(hilog 自己的 -e)
export MSYS_NO_PATHCONV=1
HDC="/d/DevEcoStudioproject/devecostudio-windows-26.0.0.851/DevEco Studio/sdk/default/openharmony/toolchains/hdc.exe"
T=${TARGET:-FMR0224106001273}
h() { "$HDC" -t $T "$@"; }
PAT='YianKeepAlive|YianSpeech|YianPresence|YianDiscover|YianAppearance|EntryAbility|continuousTask|ContinuousTask|BackgroundTask|textToSpeech|TextToSpeech|YianNotice'
case "$1" in
  clear) h shell hilog -r 2>&1 | tail -1; echo "日志缓冲已清空" ;;
  live)  timeout $((${2:-15} + 2)) h hilog 2>/dev/null | grep -E "$PAT" | cut -c1-260 ;;
  any)   h shell hilog -x 2>/dev/null | grep -E "$2" | cut -c1-260 | tail -${3:-60} ;;
  *)     h shell hilog -x 2>/dev/null | grep -E "$PAT" | cut -c1-260 | tail -${1:-80} ;;
esac
