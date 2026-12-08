@echo off
rem Double-click to refresh the lock screen now and open the new picture.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0app\update.ps1" -Preview
pause
