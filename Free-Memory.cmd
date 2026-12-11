@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\Optimize-VRChat.ps1" -FreeMemory
echo.
pause
