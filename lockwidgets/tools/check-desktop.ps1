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
        Remove-Item $shot, ($shot -replace '\.png$', '-pet.png') -ErrorAction SilentlyContinue
        $err = Join-Path $tmp "$theme.err"
        $p = Start-Process powershell.exe -Wait -PassThru -NoNewWindow -RedirectStandardError $err -ArgumentList @('-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-File', "`"$(Join-Path $root 'app\desktop.ps1')`"", '-SelfTest', '-Theme', $theme, '-StatePath', "`"$state`"", '-Shot', "`"$shot`"")
        $e = ''; if (Test-Path $err) { $e = [IO.File]::ReadAllText($err).Trim() }
        $ok = $p.ExitCode -eq 0 -and -not $e -and (Test-Path $shot) -and (Get-Item $shot).Length -gt 100KB -and (Test-Path ($shot -replace '\.png$', '-pet.png'))
        if ($ok) { Write-Host "ok   desktop $theme" } else { Write-Host "FAIL desktop $theme (exit $($p.ExitCode)) $e"; $failed++ }
    }
} finally { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }
$log = Join-Path $root 'logs\update.log'
if (Test-Path $log) { $bad = @(Get-Content $log -Tail 20 | Where-Object { $_ -match 'desktop drawing failed' }); if ($bad.Count) { Write-Host "FAIL log: $($bad[-1])"; $failed++ } }
if ($failed) { Write-Host "$failed check(s) failed"; exit 1 }
Write-Host 'All desktop checks passed.'
