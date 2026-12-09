# Step 4 of update.ps1: output/state.json -> output/state.js -> Edge headless screenshot -> output/lock_<time>.png
# Prints the PNG path. Keeps the newest 3 lock_*.png. PowerShell 5.1 compatible.
param(
    [string]$Root = (Split-Path -Parent $PSScriptRoot),
    [string]$OutDir = '',
    [string]$ProfileDir = (Join-Path $env:TEMP 'LockWidgets-edge')   # the settings preview uses its own, so it never waits on a refresh
)
$ErrorActionPreference = 'Stop'
if (-not $OutDir) { $OutDir = Join-Path $Root 'output' }
$Utf8 = New-Object Text.UTF8Encoding $false

$json = [IO.File]::ReadAllText((Join-Path $OutDir 'state.json'))
$state = $json | ConvertFrom-Json
$stateJs = Join-Path $OutDir 'state.js'
[IO.File]::WriteAllText($stateJs, "window.STATE = $json;", $Utf8)

$edge = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") |
    Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $edge) { throw 'Microsoft Edge was not found. Lock Widgets needs Edge to draw the lock screen.' }

# The page is laid out 1920 logical px wide (less with screen.zoom: widget_size); the device scale factor brings it
# to the real pixel width.
$w = 1920; $h = 1080
if ($state.screen -and $state.screen.w -gt 0 -and $state.screen.h -gt 0) { $w = [int]$state.screen.w; $h = [int]$state.screen.h }
$zoom = 1.0; if ($state.screen -and $state.screen.zoom -gt 0) { $zoom = [double]$state.screen.zoom }
$lw = [int][Math]::Round(1920 / $zoom)
$dsf = $w / [double]$lw
$lh = [int][Math]::Round($h / $dsf)
$dsfText = $dsf.ToString('0.######', [Globalization.CultureInfo]::InvariantCulture)

$page = ([Uri](Join-Path $Root 'app\template\render.html')).AbsoluteUri + '?state=' + ([Uri]$stateJs).AbsoluteUri
$png = Join-Path $OutDir ('lock_' + (Get-Date).ToString('yyyyMMdd-HHmmss-fff') + '.png')

$edgeArgs = @('--headless=new', '--disable-gpu', '--hide-scrollbars', '--mute-audio', '--no-first-run', '--no-default-browser-check',
    "--user-data-dir=`"$ProfileDir`"", "--window-size=$lw,$lh", "--force-device-scale-factor=$dsfText",
    '--virtual-time-budget=4000', "--screenshot=`"$png`"", "`"$page`"")
$p = Start-Process -FilePath $edge -ArgumentList $edgeArgs -PassThru -WindowStyle Hidden
if (-not $p.WaitForExit(30000)) {
    try { $p.Kill() } catch { }
    throw 'Edge did not finish drawing the lock screen within 30 seconds.'
}
if (-not (Test-Path $png) -or (Get-Item $png).Length -lt 50KB) { throw "Edge did not produce a usable image ($png)." }

# Windows may cache an image by name, so every render gets a new name; keep the newest 3.
Get-ChildItem -Path $OutDir -Filter 'lock_*.png' | Sort-Object LastWriteTime -Descending | Select-Object -Skip 3 |
    ForEach-Object { Remove-Item -LiteralPath $_.FullName -ErrorAction SilentlyContinue }

Write-Output $png
