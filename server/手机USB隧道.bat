@echo off
chcp 65001 >nul
title 颐养四季 - USB 隧道(后台 8000 / 消息 1883)
REM ============================================================
REM  设备和电脑不在同一个 Wi-Fi 时(比如设备连的是 192.168.1.x、后台在 10.134.10.70),
REM  App 连不到电脑上的后台:登录变成"离线登录",语音播报、数据同步、两台设备之间的互通都会断。
REM  插好 USB 线后双击本文件:给每一台连着的鸿蒙设备(手机 / 平板 / 电脑)把
REM  127.0.0.1:8000 / 1883 转到电脑上,并在后台一直保持着。
REM  拔插数据线、重启 hdc 之后隧道会掉,守护脚本会自动补上;关掉"USB隧道守护"窗口才停止。
REM ============================================================
cd /d "%~dp0"
set "HDC=E:\Huawei\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe"

"%HDC%" list targets 2>nul | findstr /v /c:"[Empty]" | findstr /r /c:"." >nul
if errorlevel 1 (
  echo [错误] 没检测到任何设备,请检查 USB 连接和调试模式。
  pause
  exit /b 1
)

REM 找一个能用的 Python:优先 WorkBuddy 自带的,其次系统的 py / python
REM (直接写 python 可能落到微软商店的占位程序上,提示"Python was not found")
set "PY="
for /d %%D in ("%USERPROFILE%\.workbuddy\binaries\python\versions\*") do (
  if not defined PY if exist "%%~D\python.exe" set "PY=%%~D\python.exe"
)
if not defined PY (
  where py >nul 2>nul && set "PY=py -3"
)
if not defined PY (
  where python >nul 2>nul && set "PY=python"
)
if not defined PY (
  echo [错误] 没找到可用的 Python,无法启动隧道守护。
  pause
  exit /b 1
)

start "颐养四季-USB隧道守护" /min cmd /c "%PY% -I -X utf8 -u usb_tunnel.py"
timeout /t 3 /nobreak >nul

echo.
echo 当前转发:
"%HDC%" fport ls
echo.
echo 已给所有连着的鸿蒙设备重建隧道,后台守护会一直保持。App 会先走 127.0.0.1:8000(USB),不通再回落局域网 IP。
pause
