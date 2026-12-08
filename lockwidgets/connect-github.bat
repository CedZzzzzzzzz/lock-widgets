@echo off
rem Double-click to connect GitHub (review requests, notifications, CI and your contribution streak).
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0app\connect-github.ps1"
pause
