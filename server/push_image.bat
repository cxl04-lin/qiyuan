@echo off
chcp 65001 >nul
setlocal enabledelayedexpansion

REM ============================================
REM  通过 hdc 将药盒/体检单照片推送到真机应用沙箱
REM  用法: 把图片文件直接拖到本 bat 图标上,或命令行:
REM        push_image.bat D:\photos\1.jpg
REM  说明: 自动优先选择 USB 真机(避开 127.0.0.1:5555 模拟器),
REM        推入 Stage 模型真实路径 haps/entry/files/hdc_inbox/,
REM        并同步属主、权限与 SELinux 标签,确保 App 必可读取。
REM ============================================

set "HDC=E:\Huawei\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe"
set "BUNDLE=com.yian.saiti"

if "%~1"=="" (
  echo [用法] 把图片拖到本 bat 上, 或: push_image.bat 图片路径
  pause
  exit /b 1
)
set "LOCAL=%~1"
set "FNAME=%~nx1"
if not exist "%LOCAL%" (
  echo [错误] 找不到文件: %LOCAL%
  pause
  exit /b 1
)

REM 自动挑选设备:若有真机(非 127.0.0.1: 开头),优先选真机;否则选第一个设备
set "TARGET="
for /f "tokens=1" %%d in ('"%HDC%" list targets 2^>nul') do (
  set "CAND=%%d"
  if not "!CAND!"=="[Empty]" (
    if "!TARGET!"=="" set "TARGET=!CAND!"
    echo !CAND! | findstr /b /c:"127.0.0.1:" >nul
    if errorlevel 1 set "TARGET=!CAND!"
  )
)
if "!TARGET!"=="" (
  echo [错误] 未检测到任何 OpenHarmony 设备,请检查 USB 连接。
  pause
  exit /b 1
)

set "USERID=100"
if not "%~2"=="" set "USERID=%~2"
set "HAPS_FILES=/data/app/el2/%USERID%/base/%BUNDLE%/haps/entry/files"
set "INBOX=%HAPS_FILES%/hdc_inbox"
set "STAGE=%TEMP%\yian_hdc_stage"
if not exist "%STAGE%" mkdir "%STAGE%"
copy /y "%LOCAL%" "%STAGE%\import.jpg" >nul
> "%STAGE%\meta.txt" (echo %FNAME%)

echo.
echo [1/4] 目标设备: !TARGET!
echo       目标沙箱: %INBOX%
echo       原始文件名: %FNAME%

echo.
echo [2/4] 清理并准备沙箱收件目录...
"%HDC%" -t "!TARGET!" shell "rm -rf %INBOX% && mkdir -p %INBOX%"

echo.
echo [3/4] 推送照片与文件名信息到真机...
pushd "%STAGE%"
"%HDC%" -t "!TARGET!" file send import.jpg "%INBOX%/"
if errorlevel 1 (
  popd
  echo [错误] 推送失败,请确认真机已开启 USB 调试。
  pause
  exit /b 1
)
"%HDC%" -t "!TARGET!" file send meta.txt "%INBOX%/" >nul 2>nul
popd

echo.
echo [4/4] 修正属主/SELinux标签、维持 USB 8000 通道并核对...
"%HDC%" -t "!TARGET!" shell "OWNER=$(stat -c '%%u:%%g' %HAPS_FILES%); chown -R $OWNER %INBOX% 2>/dev/null || true; chcon -R u:object_r:debug_hap_data_file:s0 %INBOX% 2>/dev/null || true; chmod 777 %INBOX% && chmod 666 %INBOX%/* && ls -laZ %INBOX%"
"%HDC%" -t "!TARGET!" rport tcp:8000 tcp:8000 >nul 2>nul

echo.
echo ============================================
echo  推送完成! 现在在真机 App 中:
echo   - 添加药品页: 点「读取药盒照片并识别」
echo   - 健康数据页: 录入 -> 体检单识别 -> 点「读取体检单照片并识别」
echo ============================================
pause
