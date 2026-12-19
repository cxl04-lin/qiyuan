#!/usr/bin/env bash
# 一条龙:同步真工程 → (只在副本里绕开别的会话没写完的那半行) → 编译 → 手机闲着就装上并截"我的"页 → 量底栏胶囊的位置。
# 用法: bash zc-bar-check.sh <截图标签>
# 输出里 capsule_bottom 是胶囊底边在 1260×2720 截图里的行号;离屏幕底边的距离 = 2720 - 它(÷3.25 = vp)
set -u
P=/d/www/com/yian/%P%
TAG=${1:-zcbar}
cd "$P" || exit 1
bash zc-build.sh sync 2>&1 | tail -1
F=/d/www/com/yian_zc_scratch/entry/src/main/ets/common/Dash.ets
if grep -q "\.clip(new RectShape" "$F"; then
  sed -i "s/\.clip(new RectShape({ width: '100%', height: '100%' })\.radiusWidth(fx(22))\.radiusHeight(fx(22)))/.clip(true)/" "$F"
  echo "(副本里绕开了 Dash.ets 别的会话那半行)"
fi
bash zc-build.sh nosync 2>&1 | tail -8
ls -l --time-style=+%H:%M:%S /d/www/com/yian_zc_scratch/entry/build/default/outputs/default/entry-default-signed.hap
bash zc-verify.sh "$TAG" 2>&1 | tail -3
S=$(ls -t "$P/shots/$TAG-me-"*.jpeg 2>/dev/null | head -1)
[ -n "$S" ] || exit 0
WS=$(cygpath -w "$S")
echo "shot: $S"
powershell -NoProfile -ExecutionPolicy Bypass -File "$P/zc-measure-bar.ps1" "$WS" 100 2380 2>&1 | awk 'NR<=2 || /white|grey/' | head -8
