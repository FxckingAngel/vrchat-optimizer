@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\Apply-VRChatConfig.ps1" %*
echo.
pause
