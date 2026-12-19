#!/usr/bin/env bash
# 连着的设备上的小工具,用来看图标和桌面卡片在真系统里的效果。
# 默认连真机(华为 Mate 60 Pro, 1260×2720, 密度 3.25);连 DevEco 的模拟器用 TARGET=127.0.0.1:5555 bash phone.sh ...
# 用法:
#   bash phone.sh shot [名字]              截屏,存到 %P%\shots\<名字>-NN.jpeg,并打印路径
#   bash phone.sh install                  把 entry-default-signed.hap 覆盖安装(数据保留)
#   bash phone.sh build                    先完整打包(见 build-hap.sh),再安装
#   bash phone.sh key Home|Back            按一个键
#   bash phone.sh tap X Y                  点一下(像素坐标)
#   bash phone.sh long X Y                 长按(桌面上长按应用图标 → 菜单里选“卡片”可以预览全部卡片样式)
#   bash phone.sh swipe X1 Y1 X2 Y2 [毫秒] 滑动
#   bash phone.sh start | stop             启动 / 停止颐安守护
# 设备上的路径不能让 Git Bash 转成 Windows 路径,所以关掉路径转换;本地文件一律写 Windows 路径
export MSYS_NO_PATHCONV=1
HDC="/d/DevEcoStudioproject/devecostudio-windows-26.0.0.851/DevEco Studio/sdk/default/openharmony/toolchains/hdc.exe"
T=${TARGET:-FMR0224106001273}
HAP='D:\www\com\yian\entry\build\default\outputs\default\entry-default-signed.hap'
SHOTS='D:\www\com\yian\%P%\shots'
h() { "$HDC" -t $T "$@"; }
case "$1" in
  shot)
    name=${2:-phone}
    n=$(ls "/d/www/com/yian/%P%/shots/$name"-*.jpeg 2>/dev/null | wc -l)
    n=$((n + 1))
    f=$(printf '%s\\%s-%02d.jpeg' "$SHOTS" "$name" "$n")
    h shell snapshot_display -f /data/local/tmp/ya_shot.jpeg >/dev/null 2>&1
    h file recv /data/local/tmp/ya_shot.jpeg "$f" >/dev/null 2>&1
    h shell rm /data/local/tmp/ya_shot.jpeg >/dev/null 2>&1
    echo "/d/www/com/yian/%P%/shots/$name-$(printf %02d $n).jpeg"
    ;;
  install) h install -r "$HAP" 2>&1 | tail -2 ;;
  # 打包脚本要走正常的路径转换(把 /d/... 转成 D:\...),所以这一步把上面关掉的转换临时放开
  build)   env -u MSYS_NO_PATHCONV bash "/d/www/com/yian/%P%/build-hap.sh" > "/d/www/com/yian/%P%/build-last.log" 2>&1 \
             && h install -r "$HAP" 2>&1 | tail -2 \
             || { echo "打包失败,看 %P%\\build-last.log"; exit 1; } ;;
  key)     h shell uitest uiInput keyEvent "$2" 2>&1 | tail -1 ;;
  # 点之前先看一眼:底栏正中那一块(x 500–760,y 2270–2550)在老人端标签页上是红色"紧急呼叫"钮,没有二次确认,
  # 一点就记紧急告警、通知家人端并拉起拨号。截一张图,那一点四周真是红钮的红才拦(全屏页面同一位置常是"保存")。
  # 真要测红钮:YES_SOS=1。坐标一律用真机像素(1260×2720),看截图时量到的数要乘 1260/927 ≈ 1.36
  tap)
    if [ "${YES_SOS:-0}" != "1" ] && [ "$2" -ge 500 ] && [ "$2" -le 760 ] && [ "$3" -ge 2270 ] && [ "$3" -le 2550 ]; then
      h shell snapshot_display -f /data/local/tmp/ya_guard.jpeg >/dev/null 2>&1
      h file recv /data/local/tmp/ya_guard.jpeg 'D:\www\com\yian\%P%\ya_guard.jpeg' >/dev/null 2>&1
      h shell rm /data/local/tmp/ya_guard.jpeg >/dev/null 2>&1
      g=$(powershell -NoProfile -ExecutionPolicy Bypass -File 'D:\www\com\yian\%P%\soscheck.ps1' -X "$2" -Y "$3" \
          -Path 'D:\www\com\yian\%P%\ya_guard.jpeg' 2>/dev/null | tr -d '\r')
      if [ "$g" != "OK" ]; then
        echo "($2,$3) 落在红色紧急呼叫钮里(或没法确认),没有点击;真要测它:YES_SOS=1"
        exit 3
      fi
    fi
    h shell uitest uiInput click "$2" "$3" 2>&1 | tail -1 ;;
  long)    h shell uitest uiInput longClick "$2" "$3" 2>&1 | tail -1 ;;
  swipe)   h shell uitest uiInput swipe "$2" "$3" "$4" "$5" "${6:-300}" 2>&1 | tail -1 ;;
  start)   h shell aa start -a EntryAbility -b com.yian.saiti 2>&1 | tail -1 ;;
  stop)    h shell aa force-stop com.yian.saiti 2>&1 | tail -1 ;;
  *) echo "用法见文件头"; exit 1 ;;
esac
