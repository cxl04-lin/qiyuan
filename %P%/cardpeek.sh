#!/usr/bin/env bash
# 共用的手机上,趁桌面空闲把 8 个卡片样式各截一张图(长按图标 → 卡片 → 预览面板里左右滑),截完关掉面板。
# 每一步都先确认再动:前台窗口必须是桌面(SCBDesktop*)、屏幕必须停在颐安卡片那一页;面板没确认打开就重来;
# 中途前台变成颐安守护 App(别的会话 / 用户在用)就立刻停手。别人在用 App 的时候只截图、不碰屏幕。
# 用法: MODE=all|med bash cardpeek.sh [最多等多少秒,默认 180]      前台窗口名用 ui.sh top 的办法查(窗口管理器 dump)。
export MSYS_NO_PATHCONV=1
P='/d/www/com/yian/%P%'
W='D:\www\com\yian\%P%'
HDC="/d/DevEcoStudioproject/devecostudio-windows-26.0.0.851/DevEco Studio/sdk/default/openharmony/toolchains/hdc.exe"
MAX=${1:-180}
h() { "$HDC" -t FMR0224106001273 "$@"; }
top() {  # 前台窗口名:桌面是 SCBDesktop8,颐安守护主窗口是 saiti0
  h shell "hidumper -s WindowManagerService -a -a" 2>/dev/null | awk '
    $4 ~ /^[0-9]+$/ && NF >= 12 { row[$4] = $1 }
    /^Focus window:/ { n = row[$3]; sub(/\r$/, "", n); print n }' | tr -d '\r'
}
shot() {  # shot <名字> → 之后 $SHOT 是这张图的 Windows 路径
  local n
  n=$(ls "$P/shots/$1"-*.jpeg 2>/dev/null | wc -l); n=$((n + 1))
  SHOT=$(printf '%s\shots\%s-%02d.jpeg' "$W" "$1" "$n")
  h shell snapshot_display -f /data/local/tmp/ya_shot.jpeg >/dev/null 2>&1
  h file recv /data/local/tmp/ya_shot.jpeg "$SHOT" >/dev/null 2>&1
  h shell rm /data/local/tmp/ya_shot.jpeg >/dev/null 2>&1
}
what() { YA_IMG="$1" powershell -NoProfile -ExecutionPolicy Bypass -File "$W\screencheck.ps1" > /tmp/peek.out 2>/dev/null; cat /tmp/peek.out; }
tap()  { h shell uitest uiInput click "$1" "$2" >/dev/null 2>&1; }
swipe(){ h shell uitest uiInput swipe "$1" "$2" "$3" "$4" "$5" >/dev/null 2>&1; }
key()  { h shell uitest uiInput keyEvent "$1" >/dev/null 2>&1; }
on_desk() { top | grep -q '^SCBDesktop'; }
app_up()  { top | grep -q '^saiti'; }

# 等:前台是桌面,且连续两次截图都停在颐安卡片那一页
wait_cardpage() {
  local t=0 stable=0 r
  while [ $t -lt $MAX ]; do
    if on_desk; then
      shot mcp; r=$(what "$SHOT")
      if [ "$r" = "CARDPAGE" ]; then stable=$((stable + 1)); else stable=0; fi
    else
      r="前台是 $(top),不碰"; stable=0
    fi
    echo "  $(date +%H:%M:%S) $r"
    # med 模式只要桌面一停在卡片页就动手(需要的空闲时间短);其它模式要连续两次都确认
    if [ $stable -ge "${NEED:-2}" ]; then return 0; fi
    sleep 4; t=$((t + 8))
  done
  return 1
}

echo "== 等桌面空闲 =="
wait_cardpage || { echo "TIMEOUT: 手机一直没空出来"; exit 2; }

echo "== 打开卡片面板 =="
ok=0
for attempt in 1 2 3 4; do
  on_desk || { echo "前台变成 $(top),停手"; exit 4; }
  h shell uitest uiInput longClick 181 1006 >/dev/null 2>&1; sleep 1.3
  app_up && { echo "长按后前台是 $(top),停手"; exit 4; }
  tap 289 1222; sleep 2.5
  shot mcp; r=$(what "$SHOT"); echo "  $(date +%H:%M:%S) 第 $attempt 次长按+点卡片: $r (前台窗口: $(top))"
  if [ "$r" = "PANEL" ]; then ok=1; break; fi
  # 没打开:可能是长按没出菜单、或图标被拎起来了。按返回收掉,等回到卡片页再试
  on_desk && key Back; sleep 1
  wait_cardpage || { echo "等不到桌面空闲,停"; exit 2; }
done
[ $ok = 1 ] || { echo "FAIL: 面板打不开"; exit 3; }

echo "== 逐个截图(面板会记住上次位置,先一路右滑回到第 1 个)=="
# MODE=all: 8 个样式都截;MODE=med: 只截用药打卡的方卡、宽卡(第 1、2 个),占用的空闲时间短
for i in 1 2 3 4 5 6 7; do swipe 300 1850 1000 1850 300; done
sleep 1
if [ "${MODE:-all}" = med ]; then
  for i in 1 2; do
    app_up && { echo "截图中途前台变成 $(top),停手"; exit 4; }
    shot mcs; echo "  style $i -> $SHOT"
    swipe 1000 1850 300 1850 350; sleep 1.2
  done
else
  for i in 1 2 3 4 5 6 7 8; do
    app_up && { echo "截图中途前台变成 $(top),停手"; exit 4; }
    shot mcs; echo "  style $i -> $SHOT"
    swipe 1000 1850 300 1850 350; sleep 1.2
  done
fi
app_up || key Back; sleep 1.2
shot mcp; echo "== 收尾: 前台 $(top), 画面 $(what "$SHOT") -> $SHOT"
