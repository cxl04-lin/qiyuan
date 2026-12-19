#!/usr/bin/env bash
# 对比「改版前的备份」和「现在的代码」:逐文件检查有没有在换皮时丢掉功能。
# 比的是这些签名(忽略整行注释):
#   · 对外部模块的方法调用      Store.xxx( / Notice.toast( / Phone.canDial( / AlertDialog.show( ...
#   · 页面跳转                  router.pushUrl / router.back / 'pages/XXX'
#   · 订阅与监听                @StorageLink('x') / @Watch('x') / @Provide('x') ...
#   · 表单与媒体控件            TextInput( / Toggle( / Select( / DatePicker( / TimePicker( / Image( ...
# 另外数一下 .onClick( 的个数(少了说明有点击交互被拿掉了)。
# 用法: bash check-logic.sh            # 只列出有缺失或 onClick 变少的文件
#       bash check-logic.sh all        # 列出全部文件
BAK=/d/www/com/yian/backup/ets-before-dark-presence-20261216/ets
CUR=/d/www/com/yian/entry/src/main/ets
if [ ! -d "$BAK" ]; then
  echo "找不到备份目录 $BAK"
  echo "(要比对别的版本:先复制一份 entry/src/main/ets,再改上面的 BAK)"
  exit 1
fi
cd "$CUR" || exit 2
TMP=$(mktemp -d)
sig() {
  grep -vE '^[[:space:]]*//' "$1" | grep -oE "([A-Z][A-Za-z0-9_]*)\.([A-Za-z_][A-Za-z0-9_]*)[[:space:]]*\(|router\.(pushUrl|replaceUrl|back)|'[a-zA-Z]+/[A-Za-z]+'|@[A-Za-z]+\('[^']+'\)|\b(TextInput|TextArea|Toggle|Select|DatePicker|TimePicker|Progress|Slider|Checkbox|Radio|XComponent|Image|Swiper|Refresh|Search|Rating|QRCode|Canvas|Web)\(" \
    | sed -E 's/[[:space:]]+$//' | sort -u
}
clicks() { grep -vE '^[[:space:]]*//' "$1" | grep -oE "\.onClick\(|onTap:" | wc -l; }
for f in $(find . -name '*.ets' | sort); do
  b="$BAK/$f"; c="$CUR/$f"
  if [ ! -f "$b" ]; then echo "## 新文件 $f"; continue; fi
  sig "$b" > "$TMP/a.txt"; sig "$c" > "$TMP/b.txt"
  miss=$(comm -23 "$TMP/a.txt" "$TMP/b.txt")
  ca=$(clicks "$b"); cc=$(clicks "$c")
  if [ -n "$miss" ] || [ "$cc" -lt "$ca" ] || [ "$1" = "all" ]; then
    echo "## $f"
    [ -n "$miss" ] && echo "$miss" | sed 's/^/   缺失  /'
    # 页面内部自己的方法(改名重建后会对不上,只提示人工看一眼)
    self=$(comm -23 <(grep -vE '^[[:space:]]*//' "$b" | grep -oE "this\.[A-Za-z_][A-Za-z0-9_]*\(" | sort -u) \
                    <(grep -vE '^[[:space:]]*//' "$c" | grep -oE "this\.[A-Za-z_][A-Za-z0-9_]*\(" | sort -u))
    [ -n "$self" ] && echo "$self" | sed 's/^/   少调用  /' | tr '\n' ' ' && echo
    echo "   点击  $ca -> $cc"
  fi
done
rm -rf "$TMP"
