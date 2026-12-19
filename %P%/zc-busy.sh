#!/usr/bin/env bash
# 别的会话是不是正在用这台手机:看 %P%\shots 里最近 75 秒有没有不是我这个会话(zc 前缀)截的图。
# 用法: bash zc-busy.sh   → 输出 "busy"/"free",同时打印是谁的截图;脚本里用:bash zc-busy.sh >/dev/null && 空闲
cd "/d/www/com/yian/%P%" || exit 2
recent=$(find shots -maxdepth 1 -type f -mmin -1.25 -not -name 'zc*' -printf "%TH:%TM:%.2TS %f\n" 2>/dev/null | sort -r | head -5)
top=$(bash ui.sh top 2>/dev/null | tr -d '\r')
case "$top" in
  saiti*|SCB*) mine=1 ;;
  *) mine=0 ;;
esac
if [ -n "$recent" ] || [ "$mine" = 0 ]; then
  echo "busy (前台: ${top}; 别的会话最近的截图: ${recent:-无})"
  exit 1
fi
echo "free"
