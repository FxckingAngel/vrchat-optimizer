@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\Optimize-VRChat.ps1" -Launch %*
if errorlevel 1 (pause & exit /b 1)
timeout /t 8
