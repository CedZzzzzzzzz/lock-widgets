# The settings window's live preview: draws the lock screen from a draft settings file into its own
# folder and prints the PNG path. Never sets the lock screen, never touches output/ or the real pet.
# PowerShell 5.1 compatible.
param(
    [Parameter(Mandatory = $true)][string]$SettingsPath,
    [Parameter(Mandatory = $true)][string]$OutDir,
    [string]$Root = '',
    [switch]$Fresh,  # gather data again instead of reusing the last preview's
    [string]$TasksPath = ''
)
$ErrorActionPreference = 'Stop'
if (-not $Root) { $Root = Split-Path -Parent $PSScriptRoot }   # PS 5.1 leaves $PSScriptRoot empty in this param block
New-Item -ItemType Directory -Force $OutDir | Out-Null
$log = Join-Path $OutDir 'preview.log'
$cache = Join-Path $OutDir 'data_cache.json'
if ($Fresh) { Remove-Item $cache -ErrorAction SilentlyContinue }
& (Join-Path $PSScriptRoot 'collect.ps1') -Root $Root -SettingsPath $SettingsPath -OutDir $OutDir -LogPath $log -Cache $cache -TasksPath $TasksPath
# fixed seed and no saved pet state: the pet holds still while you try settings
Remove-Item (Join-Path $OutDir 'pet_state.json') -ErrorAction SilentlyContinue
try { & (Join-Path $PSScriptRoot 'pet.ps1') -Root $Root -SettingsPath $SettingsPath -OutDir $OutDir -Seed 7 } catch { }
& (Join-Path $PSScriptRoot 'render.ps1') -Root $Root -OutDir $OutDir -ProfileDir (Join-Path $env:TEMP 'LockWidgets-edge-preview') | Select-Object -Last 1
