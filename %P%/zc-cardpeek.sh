#!/usr/bin/env bash
# 趁桌面空闲看"今日养生茶"卡片的预览(分步做,每一步都可以单独跑;前台一不是桌面就停手):
#   bash zc-cardpeek.sh stable     隔 8 秒截两张桌面图,比大小(差 < 600 字节算静止)→ 打印 STILL / MOVING / NOTDESK
#   bash zc-cardpeek.sh install    手机闲着(别的会话没在用)且前台是桌面才装 zc 临时工程里的包,装完截一张
#   bash zc-cardpeek.sh longpress  长按桌面上的颐安守护图标,截一张(看菜单)
#   bash zc-cardpeek.sh tap X Y    前台是桌面才点一下,2.5 秒后截一张
#   bash zc-cardpeek.sh swipe X1 Y1 X2 Y2 V   前台是桌面才划一下,1.5 秒后截一张
#   bash zc-cardpeek.sh close      前台是桌面才按返回,1.5 秒后截一张
# 截图都在 %P%\shots\zc-ck-<步骤>-NN.jpeg。只截图不点屏幕的命令不受"前台是桌面"限制
export MSYS_NO_PATHCONV=1
P=/d/www/com/yian/%P%
W='D:\www\com\yian\%P%'
HDC="/d/DevEcoStudioproject/devecostudio-windows-26.0.0.851/DevEco Studio/sdk/default/openharmony/toolchains/hdc.exe"
SN=FMR0224106001273
HAP='D:\www\com\yian_zc_scratch\entry\build\default\outputs\default\entry-default-signed.hap'
h() { "$HDC" -t $SN "$@"; }
top() {
  h shell "hidumper -s WindowManagerService -a -a" 2>/dev/null | awk '
    $4 ~ /^[0-9]+$/ && NF >= 12 { row[$4] = $1 }
    /^Focus window:/ { n = row[$3]; sub(/\r$/, "", n); print n }' | tr -d '\r'
}
on_desk() { top | grep -q '^SCBDesktop'; }
shot() {  # shot <步骤名> → 之后 $SHOT 是这张图
  local n
  n=$(ls "$P/shots/zc-ck-$1"-*.jpeg 2>/dev/null | wc -l); n=$((n + 1))
  SHOT=$(printf '%s\\shots\\zc-ck-%s-%02d.jpeg' "$W" "$1" "$n")
  h shell snapshot_display -f /data/local/tmp/zc_shot.jpeg >/dev/null 2>&1
  h file recv /data/local/tmp/zc_shot.jpeg "$SHOT" >/dev/null 2>&1
  h shell rm /data/local/tmp/zc_shot.jpeg >/dev/null 2>&1
  [ -f "$(printf '%s/shots/zc-ck-%s-%02d.jpeg' "$P" "$1" "$n")" ] || echo "(截图没存下来)"
}
size() { stat -c %s "$1" 2>/dev/null || echo 0; }
need_desk() { on_desk || { echo "前台是 $(top),不是桌面,停手"; exit 4; }; }

case "$1" in
  stable)
    need_desk
    shot a; sleep 8; on_desk || { echo "NOTDESK"; exit 4; }
    shot b
    sa=$(size "$P/shots/zc-ck-a-$(printf '%02d' "$(ls "$P/shots/zc-ck-a-"*.jpeg 2>/dev/null | wc -l)").jpeg")
    sb=$(size "$P/shots/zc-ck-b-$(printf '%02d' "$(ls "$P/shots/zc-ck-b-"*.jpeg 2>/dev/null | wc -l)").jpeg")
    d=$((sa - sb)); [ $d -lt 0 ] && d=$((-d))
    if [ $d -lt 600 ]; then echo "STILL ($sa / $sb)"; else echo "MOVING ($sa / $sb)"; fi
    ;;
  install)
    st=$(bash "$P/zc-busy.sh" 2>/dev/null | tr -d '\r')
    case "$st" in free*) ;; *) echo "手机有人用,不装: $st"; exit 4 ;; esac
    need_desk
    echo "$(date +%H:%M:%S) 安装 $(ls -l --time-style=+%H:%M:%S "$HAP" | awk '{print $6, $7}')"
    h install -r "$HAP" 2>&1 | tr -d '\r' | tail -1
    sleep 4
    echo "前台: $(top)"
    shot inst
    ;;
  longpress)
    need_desk
    h shell uitest uiInput longClick 181 1023 >/dev/null 2>&1; sleep 1.5
    echo "前台: $(top)"
    shot lp
    ;;
  tap)
    need_desk
    h shell uitest uiInput click "$2" "$3" >/dev/null 2>&1; sleep 2.5
    echo "前台: $(top)"
    shot tap
    ;;
  swipe)
    need_desk
    h shell uitest uiInput swipe "$2" "$3" "$4" "$5" "${6:-600}" >/dev/null 2>&1; sleep 1.5
    echo "前台: $(top)"
    shot sw
    ;;
  close)
    need_desk
    h shell uitest uiInput keyEvent Back >/dev/null 2>&1; sleep 1.5
    echo "前台: $(top)"
    shot close
    ;;
  *) echo "用法见文件头"; exit 1 ;;
esac
[ -n "${SHOT:-}" ] && echo "$SHOT"
exit 0
