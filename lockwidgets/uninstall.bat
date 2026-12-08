@echo off
rem Double-click to stop Lock Widgets updating the lock screen.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0app\uninstall.ps1"
pause
