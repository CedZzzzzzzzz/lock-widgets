# One refresh: settings -> collect -> pet -> render -> set lock screen. Run by the scheduled task
# (through run-hidden.vbs) and by update-now.bat (-Preview opens the new image).
# Each step's failure is logged to logs/update.log; it always exits 0, so a bad run keeps the last good
# lock screen. PowerShell 5.1 compatible.
# -Timer: started by the scheduled task (run-hidden.vbs); the battery and live lock screen skips apply only then.
# -DataOnly: collect and pet only (the desktop app's live lock screen draws).
param([switch]$Preview, [switch]$DataOnly, [switch]$Timer)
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
    # On battery, a refresh while the PC is in use wastes power (Edge is the heavy step): locking draws a fresh one.
    # The lock trigger can start just before the lock screen does, so give LogonUI 3 seconds to appear.
    if ($Timer) {
        Add-Type -AssemblyName System.Windows.Forms
        if ([Windows.Forms.SystemInformation]::PowerStatus.PowerLineStatus -eq 'Offline') {
            $locked = $false
            for ($i = 0; $i -lt 6 -and -not $locked; $i++) {
                if (Get-Process LogonUI -ErrorAction SilentlyContinue) { $locked = $true } else { Start-Sleep -Milliseconds 500 }
            }
            if (-not $locked) { exit 0 }
        }
    }

    . (Join-Path $app 'settings.ps1')
    $S = Read-Settings (Join-Path $root 'settings.txt')

    try { & (Join-Path $app 'collect.ps1') -Root $root }
    catch { Write-UpdateLog "collect failed: $($_.Exception.Message)"; exit 0 }

    # Live lock screen on and the desktop app running: it draws the lock picture; an Edge one in between would
    # show a slightly different design every 10 minutes. Data only, then.
    if ($Timer -and @('3', '5', '7') -contains ([string]$S.lock_live).Trim()) {
        $m = $null
        if ([Threading.Mutex]::TryOpenExisting('Local\LockWidgetsDesktop', [ref]$m)) { $m.Dispose(); $DataOnly = $true }
    }

    # The pet is optional: without it the widgets still render.
    try { & (Join-Path $app 'pet.ps1') -Root $root }
    catch { Write-UpdateLog "pet failed: $($_.Exception.Message)" }
    if ($DataOnly) { exit 0 }

    try { $png = & (Join-Path $app 'render.ps1') -Root $root | Select-Object -Last 1 }
    catch { Write-UpdateLog "render failed: $($_.Exception.Message)"; exit 0 }

    $method = 'winrt'; if ([string]$S.set_method -eq 'csp') { $method = 'csp' }
    try { & (Join-Path $app 'setlock.ps1') -Png $png -Method $method }
    catch {
        $hint = ''
        if ($method -eq 'winrt') { $hint = ' (if this keeps happening, set set_method = csp in settings.txt and run install.bat again)' }
        Write-UpdateLog "setting the lock screen failed: $($_.Exception.Message)$hint"
        if (-not $Preview) { exit 0 }
    }

    if ($Preview) {
        Write-Host "New lock screen image: $png"
        Start-Process $png
    }
}
catch { try { Write-UpdateLog "refresh failed: $($_.Exception.Message)" } catch { } }   # e.g. a broken settings.txt
finally { $mutex.ReleaseMutex(); $mutex.Dispose() }
exit 0
