# Calendar check: reads tools\fixtures\calendar.ics (repeats, an excluded day, a moved and a cancelled meeting,
# an all-day event, UTC and Asia/Tokyo times) and checks which event comes next at several moments.
# Times are set in Tokyo time, so the result is the same whatever this PC's time zone. PowerShell 5.1 compatible.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'app\calendar.ps1')
$failed = 0
function Check([string]$name, [bool]$ok, [string]$got = '') { if ($ok) { Write-Host "ok   $name" } else { Write-Host "FAIL $name (got: $got)"; $script:failed++ } }
$ics = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'fixtures\calendar.ics'))
$tokyo = [TimeZoneInfo]::FindSystemTimeZoneById('Tokyo Standard Time')
function Tokyo([string]$t) { [TimeZoneInfo]::ConvertTime([DateTime]::ParseExact($t, 'yyyy-MM-dd HH:mm', $null), $tokyo, [TimeZoneInfo]::Local) }
function Next([string]$at, [double]$hours = 24) { Get-NextIcsEvent $ics (Tokyo $at) $hours }

$e = Next '2026-12-09 08:00'
Check 'all-day, cancelled and excluded events are skipped' ($null -eq $e) "$($e.title)"
$e = Next '2026-12-09 08:00' 48
Check 'UTC event found, escaped comma read' ($e.title -eq 'Design review, round 2' -and $e.start -eq (Tokyo '2026-12-10 12:00')) "$($e.title) $($e.start)"
$e = Next '2026-12-10 13:00' 48
Check 'moved occurrence replaces the original' ($e.title -eq 'Standup (moved)' -and $e.start -eq (Tokyo '2026-12-11 14:00')) "$($e.title) $($e.start)"
$e = Next '2026-12-14 09:00'
Check 'weekly repeat on Monday' ($e.title -eq 'Standup' -and $e.start -eq (Tokyo '2026-12-14 10:00')) "$($e.title) $($e.start)"
$e = Next '2026-12-14 10:05'
Check 'meeting in progress' ($e.title -eq 'Standup' -and (Format-IcsEvent $e (Tokyo '2026-12-14 10:05')) -like 'Now *') "$($e.title)"
$e = Next '2027-01-12 14:00'
Check 'monthly second Tuesday, DURATION' ($e.title -eq 'Planning' -and $e.end -eq (Tokyo '2027-01-12 16:00')) "$($e.title) $($e.start) $($e.end)"
$e = Next '2026-12-03 09:00' 48
Check 'COUNT ends a repeat' ($e.title -ne 'Onboarding') "$($e.title) $($e.start)"
$n = Tokyo '2026-12-13 20:00'; $e = Get-NextIcsEvent $ics $n 24
Check 'tomorrow label' ((Format-IcsEvent $e $n) -like 'Tomorrow *Standup') "$(Format-IcsEvent $e $n)"
Check 'alarm text not used as the title' (-not (Next '2026-12-14 09:00').title.Contains('Alarm'))

# End to end: collect.ps1 reads an encrypted calendar address (here a local file) and writes only the next events
. (Join-Path $root 'app\settings.ps1')
$tmp = Join-Path $env:TEMP ('lw-cal-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force $tmp | Out-Null
try {
    [IO.File]::WriteAllText((Join-Path $tmp 'settings.txt'), "show = all`r`n", (New-Object Text.UTF8Encoding $false))
    Protect-LwSecret (Join-Path $tmp 'calendar.dat') ([Uri](Join-Path $PSScriptRoot 'fixtures\calendar.ics')).AbsoluteUri
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'app\collect.ps1') -Root $tmp -SettingsPath (Join-Path $tmp 'settings.txt') -OutDir (Join-Path $tmp 'out') -LogPath (Join-Path $tmp 'log.txt') -TasksPath (Join-Path $tmp 'none.txt') | Out-Null
    $log = ''; if (Test-Path (Join-Path $tmp 'log.txt')) { $log = [IO.File]::ReadAllText((Join-Path $tmp 'log.txt')) }
    Check 'collect reads the encrypted calendar without errors' ((Test-Path (Join-Path $tmp 'out\calendar_next.json')) -and $log -notmatch 'calendar') $log
    $st = [IO.File]::ReadAllText((Join-Path $tmp 'out\state.json'))
    Check 'calendar address never written to state.json' ($st -notmatch 'calendar\.ics' -and $st -notmatch 'file:///.*fixtures') ''
}
finally { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }

if ($failed) { Write-Host "$failed check(s) failed"; exit 1 }
Write-Host 'All calendar checks passed.'
