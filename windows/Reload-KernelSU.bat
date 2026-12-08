@echo off
setlocal
cd /d "%~dp0"
echo ============================================
echo  KernelSU 一键恢复 (Redmi K80 Pro / miro)
echo ============================================
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Reload-KernelSU.ps1" %*
set RC=%ERRORLEVEL%
echo.
if "%RC%"=="0" echo 完成。
if "%RC%"=="2" echo 未找到设备。
if "%RC%"=="3" echo khleak 进入 parked，需要硬重启手机。
if "%RC%"=="4" echo khleak 未命中，直接重跑即可。
if "%RC%"=="5" echo 模块未加载，重跑一次。
if "%RC%"=="6" echo su 不可用。
echo.
pause