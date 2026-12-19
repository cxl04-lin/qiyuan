#!/usr/bin/env bash
# 编译并只看 ArkTS 编译这一步的结果:有没有编译错误,警告数和基线(75)比多了多少。
# 打包那一步(Java 工具)在这个环境里本来就会崩,不算失败。
# 编译错误的两种写法都要认:有的报 "ArkTS:ERROR",有的只写 "Failed :entry:default@CompileArkTS" + "Error Message: … At File: …"
# (2026-12-16 后者被误报成"没跑到 ArkTS 编译")。
cd /d/www/com/yian/%P% || exit 2
bash build-hap.sh > build-last.log 2>&1
sed 's/\x1b\[[0-9;]*m//g' build-last.log > build-last.txt
if grep -q "ArkTS:ERROR" build-last.txt; then
  echo "ARKTS 编译失败:"
  grep -n -A5 "ArkTS:ERROR" build-last.txt | cut -c1-260 | head -${1:-60}
  exit 1
fi
if grep -qE "Failed :entry:default@CompileArkTS" build-last.txt; then
  n=$(grep -c "Error Message:" build-last.txt)
  echo "ARKTS 编译失败(错误 $n 条;最近改过这些文件的会话负责):"
  grep -n "Error Message:" build-last.txt | cut -c1-300 | head -${1:-40}
  exit 1
fi
if grep -qE "(Finished|UP-TO-DATE) :entry:default@CompileArkTS" build-last.txt; then
  echo "ArkTS 编译通过  · 警告 $(grep -c 'ArkTS:WARN' build-last.txt) 条(基线 75)"
else
  echo "没跑到 ArkTS 编译,前面就失败了:"; grep -n -B2 -A8 "ERROR" build-last.txt | cut -c1-260 | head -40; exit 1
fi
