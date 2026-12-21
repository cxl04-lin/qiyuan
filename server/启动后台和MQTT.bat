@echo off
chcp 65001 >nul
title 颐安守护 - 后台数据中心与 MQTT 启动器
cd /d "%~dp0"
echo ============================================
echo   颐安守护 - 正在启动后台数据中心 (8000) 与 MQTT (1883)
echo ============================================
start "颐安守护-后台数据中心(8000)" cmd /k "python -u server.py"
start "颐安守护-MQTT中转(1883)" cmd /k "python -u mini_broker.py"
timeout /t 2 /nobreak >nul
start "" "http://127.0.0.1:8000/"
echo 已启动完成并自动打开浏览器：http://127.0.0.1:8000/
echo 本机局域网 IP 如下（供手机/平板/RK2206 连接使用）：
ipconfig | findstr /i "IPv4"
pause
