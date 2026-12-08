# uninstall.bat runs this. Removes the scheduled task and, if used, the PersonalizationCSP keys.
# Keeps the folder (with settings.txt) and says where it is. PowerShell 5.1 compatible.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$key = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\PersonalizationCSP'

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
$hasCsp = (Test-Path $key) -and ((Get-ItemProperty $key -ErrorAction SilentlyContinue).LockScreenImagePath -like '*lock_*.png')
$task = Get-ScheduledTask -TaskName 'LockWidgets' -ErrorAction SilentlyContinue
$taskNeedsAdmin = $task -and $task.Principal.RunLevel -eq 'Highest'

if (($hasCsp -or $taskNeedsAdmin) -and -not $isAdmin) {
    Write-Host 'Removing the csp lock screen setting needs administrator rights. Windows will ask for permission.'
    $p = Start-Process powershell.exe -Verb RunAs -Wait -PassThru -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"")
    exit $p.ExitCode
}

if ($task) { Unregister-ScheduledTask -TaskName 'LockWidgets' -Confirm:$false; Write-Host "Removed the scheduled task 'LockWidgets'." }
else { Write-Host "The scheduled task 'LockWidgets' was not installed." }

try { & (Join-Path $PSScriptRoot 'connect-claude.ps1') -Disconnect } catch { Write-Host "Could not disconnect Claude Code: $($_.Exception.Message)" }

$startup = Join-Path ([Environment]::GetFolderPath('Startup')) 'Lock Widgets desktop.lnk'
$hadStartup = Test-Path $startup
if ($hadStartup) { Remove-Item $startup -Force }
$desk = @(Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" | Where-Object { $_.CommandLine -like '*desktop.ps1*' })
foreach ($p in $desk) { Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }
# the desktop app may have darkened the wallpaper for the Terminal theme: put the original back
try { . (Join-Path $PSScriptRoot 'wallpaper-dim.ps1'); Sync-WallpaperDim $false (Join-Path $root 'output\desktop') } catch { }
if ($desk.Count -or $hadStartup) { Write-Host 'Stopped the live desktop widgets.' }

$lnk = Join-Path ([Environment]::GetFolderPath('Desktop')) 'Lock Widgets.lnk'
if (Test-Path $lnk) { Remove-Item $lnk -Force; Write-Host 'Removed the Lock Widgets desktop icon.' }

# Put the plain photo (no widgets) back on the lock screen
if (-not $hasCsp) {
    try {
        . (Join-Path $PSScriptRoot 'settings.ps1')
        $S = Read-Settings (Join-Path $root 'settings.txt')
        $wall = Join-Path $root ([string]$S.wallpaper)
        if ([string]$S.wallpaper -and (Test-Path -LiteralPath $wall)) {
            & (Join-Path $PSScriptRoot 'setlock.ps1') -Png $wall -Method winrt
            Write-Host 'Your lock screen shows your plain photo again (no widgets). Pick another in Settings > Personalization > Lock screen.'
        }
    } catch { Write-Host "Could not reset the lock screen picture: $($_.Exception.Message). Pick one in Settings > Personalization > Lock screen." }
}

if ($hasCsp) {
    foreach ($n in 'LockScreenImagePath', 'LockScreenImageUrl', 'LockScreenImageStatus') { Remove-ItemProperty -Path $key -Name $n -ErrorAction SilentlyContinue }
    Write-Host 'Removed the lock screen image setting. Choose a new picture in Settings > Personalization > Lock screen.'
}

Write-Host ''
Write-Host "Lock Widgets will not update the lock screen any more. Its folder is still at $root; delete it if you like." -ForegroundColor Green
if ($isAdmin) { Read-Host 'Press Enter to close' | Out-Null }
