@echo off
rem Experiment: does the lock screen update live? Run, then press Windows + L and watch the number for a minute.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\live-lock-test.ps1"
pause
