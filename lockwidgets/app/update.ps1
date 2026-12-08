# One refresh: settings -> collect -> pet -> render -> set lock screen. Run by the scheduled task
# (through run-hidden.vbs) and by update-now.bat (-Preview opens the new image).
# Each step's failure is logged to logs/update.log. PowerShell 5.1 compatible.
param([switch]$Preview)
$ErrorActionPreference = 'Stop'
$app = $PSScriptRoot
$root = Split-Path -Parent $app
$log = Join-Path $root 'logs\update.log'
$Utf8 = New-Object Text.UTF8Encoding $false

function Write-UpdateLog([string]$msg) {
    $dir = Split-Path -Parent $log
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
    [IO.File]::AppendAllText($log, (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + " update $msg`r`n", $Utf8)
    if ($Preview) { Write-Host $msg }
}

# The timer, logon and lock triggers can fire together: only one refresh at a time.
$mutex = New-Object Threading.Mutex($false, 'Local\LockWidgetsUpdate')
if (-not $mutex.WaitOne(0)) { if ($Preview) { Write-Host 'Another refresh is running; try again in a minute.' }; exit 0 }
try {
    . (Join-Path $app 'settings.ps1')
    $S = Read-Settings (Join-Path $root 'settings.txt')

    try { & (Join-Path $app 'collect.ps1') -Root $root }
    catch { Write-UpdateLog "collect failed: $($_.Exception.Message)"; exit 1 }

    # The pet is optional: without it the widgets still render.
    try { & (Join-Path $app 'pet.ps1') -Root $root }
    catch { Write-UpdateLog "pet failed: $($_.Exception.Message)" }

    try { $png = & (Join-Path $app 'render.ps1') -Root $root | Select-Object -Last 1 }
    catch { Write-UpdateLog "render failed: $($_.Exception.Message)"; exit 1 }

    $method = 'winrt'; if ([string]$S.set_method -eq 'csp') { $method = 'csp' }
    try { & (Join-Path $app 'setlock.ps1') -Png $png -Method $method }
    catch {
        $hint = ''
        if ($method -eq 'winrt') { $hint = ' (if this keeps happening, set set_method = csp in settings.txt and run install.bat again)' }
        Write-UpdateLog "setting the lock screen failed: $($_.Exception.Message)$hint"
        if (-not $Preview) { exit 1 }
    }

    if ($Preview) {
        Write-Host "New lock screen image: $png"
        Start-Process $png
    }
}
finally { $mutex.ReleaseMutex(); $mutex.Dispose() }
