# Desktop widgets check: draws both themes off screen from the sample data (output/desktop-<theme>.png,
# plus -pet.png), and fails on errors or tiny pictures. PowerShell 5.1 compatible.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$failed = 0
$tmp = Join-Path $env:TEMP ('lw-desk-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force $tmp | Out-Null
try {
    $js = [IO.File]::ReadAllText((Join-Path $root 'app\template\state.sample.js'))
    $json = $js.Substring($js.IndexOf('{')).TrimEnd().TrimEnd(';')
    $state = Join-Path $tmp 'state.json'
    [IO.File]::WriteAllText($state, $json, (New-Object Text.UTF8Encoding $false))
    foreach ($theme in 'pills', 'terminal') {
        $shot = Join-Path $root "output\desktop-$theme.png"
        Remove-Item $shot, ($shot -replace '\.png$', '-pet.png'), ($shot -replace '\.png$', '-lock.png') -ErrorAction SilentlyContinue
        $err = Join-Path $tmp "$theme.err"
        $p = Start-Process powershell.exe -Wait -PassThru -NoNewWindow -RedirectStandardError $err -ArgumentList @('-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-File', "`"$(Join-Path $root 'app\desktop.ps1')`"", '-SelfTest', '-Theme', $theme, '-StatePath', "`"$state`"", '-Shot', "`"$shot`"")
        $e = ''; if (Test-Path $err) { $e = [IO.File]::ReadAllText($err).Trim() }
        $ok = $p.ExitCode -eq 0 -and -not $e -and (Test-Path $shot) -and (Get-Item $shot).Length -gt 100KB -and (Test-Path ($shot -replace '\.png$', '-pet.png'))
        if ($ok) { Write-Host "ok   desktop $theme" } else { Write-Host "FAIL desktop $theme (exit $($p.ExitCode)) $e"; $failed++ }
        # the live lock screen picture (lock settings, no clock, no Edge), from the same run
        $lock = $shot -replace '\.png$', '-lock.png'
        if ((Test-Path $lock) -and (Get-Item $lock).Length -gt 20KB) { Write-Host "ok   live lock picture $theme" } else { Write-Host "FAIL live lock picture $theme"; $failed++ }
    }

    # ticking off a tasks.txt task: the desktop's own code, on a copy of the file
    $src = [IO.File]::ReadAllText((Join-Path $root 'app\desktop.ps1'))
    $a = $src.IndexOf('# ---------- ticking off tasks'); $b = $src.IndexOf('function Update-TaskJobs')
    $Root = $tmp; $Utf8 = New-Object Text.UTF8Encoding $false; $tasksPath = Join-Path $tmp 'tasks.txt'
    function Build-All { }; function Write-DeskLog([string]$m) { Write-Host "  log: $m" }
    . ([ScriptBlock]::Create($src.Substring($a, $b - $a)))
    [IO.File]::WriteAllText($tasksPath, "[x] Old`r`nReview PR #142`r`n`r`nBook dentist`r`n", $Utf8)
    Complete-Task ([pscustomobject]@{ title = 'Book dentist'; line = 3 })
    Complete-Task ([pscustomobject]@{ title = 'Edited since'; line = 1 })   # line no longer holds it: left alone
    $t = [IO.File]::ReadAllText($tasksPath)
    $ok = $t -eq "[x] Old`r`nReview PR #142`r`n`r`n[x] Book dentist`r`n" -and (Test-TaskDone ([pscustomobject]@{ title = 'Book dentist'; line = 3 })) -and -not (Test-TaskTickable ([pscustomobject]@{ title = 'x' }))
    if ($ok) { Write-Host 'ok   task ticked off in tasks.txt' } else { Write-Host "FAIL task tick-off: $t"; $failed++ }
} finally { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }
$log = Join-Path $root 'logs\update.log'
if (Test-Path $log) { $bad = @(Get-Content $log -Tail 20 | Where-Object { $_ -match 'desktop drawing failed' }); if ($bad.Count) { Write-Host "FAIL log: $($bad[-1])"; $failed++ } }
if ($failed) { Write-Host "$failed check(s) failed"; exit 1 }
Write-Host 'All desktop checks passed.'
