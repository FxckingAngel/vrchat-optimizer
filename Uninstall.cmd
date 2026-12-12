@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\Install-VRChatOptimizer.ps1" -Uninstall %*
echo.
pause
