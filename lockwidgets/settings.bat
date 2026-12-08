@echo off
rem Double-click to open the Lock Widgets settings window.
start "" powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0app\settings-ui.ps1"
