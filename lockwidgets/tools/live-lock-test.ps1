# Experiment: does Windows redraw the lock screen while you are on it, if the picture changes every
# 5 seconds? For 3 minutes it sets a picture with a big counter, then puts your plain wallpaper back.
# Run it, press Windows + L within 10 seconds, and watch whether the number changes. PowerShell 5.1.
param([int]$Seconds = 180, [int]$Every = 5)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Add-Type -AssemblyName System.Drawing
$dir = Join-Path $env:TEMP 'LockWidgets-livetest'
New-Item -ItemType Directory -Force $dir | Out-Null
$setlock = Join-Path $root 'app\setlock.ps1'
. (Join-Path $root 'app\settings.ps1')
$S = Read-Settings (Join-Path $root 'settings.txt')
$wall = Join-Path $root ([string]$S.wallpaper)

Write-Host "Press Windows + L now. For $Seconds seconds the lock screen gets a new number every $Every seconds."
$sw = [Diagnostics.Stopwatch]::StartNew()
$n = 0
while ($sw.Elapsed.TotalSeconds -lt $Seconds) {
    $n++
    $bmp = New-Object Drawing.Bitmap 1920, 1080
    $g = [Drawing.Graphics]::FromImage($bmp)
    $g.Clear([Drawing.Color]::FromArgb(12, 12, 14))
    $g.TextRenderingHint = 'AntiAlias'
    $big = New-Object Drawing.Font 'Consolas', 220, ([Drawing.FontStyle]::Bold)
    $small = New-Object Drawing.Font 'Consolas', 40
    $g.DrawString(('{0:D3}' -f $n), $big, [Drawing.Brushes]::White, 120, 560)
    $g.DrawString("live test: changes every $Every s  " + (Get-Date).ToString('HH:mm:ss'), $small, [Drawing.Brushes]::Orange, 130, 900)
    $g.Dispose()
    $png = Join-Path $dir ("live_{0:D4}.png" -f $n)   # new name every time, like the real renders
    $bmp.Save($png, [Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
    try { & $setlock -Png $png -Method winrt } catch { Write-Host "set failed: $($_.Exception.Message)" }
    Get-ChildItem $dir -Filter 'live_*.png' | Sort-Object Name -Descending | Select-Object -Skip 3 | Remove-Item -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds ([Math]::Max(200, $Every * 1000 - 300))
}
if (Test-Path -LiteralPath $wall) { & $setlock -Png $wall -Method winrt }
Remove-Item $dir -Recurse -Force -ErrorAction SilentlyContinue
Write-Host "Done after $n pictures. Your plain wallpaper is back on the lock screen."
