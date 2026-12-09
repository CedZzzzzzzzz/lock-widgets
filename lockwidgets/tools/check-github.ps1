# GitHub connect checks: streak math, pasted token saved encrypted (DPAPI), bad token refused,
# collect reads github.dat, token never in state.json, disconnect. Network checks need `gh` signed in.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'app\settings.ps1')
$failed = 0
function Check([string]$name, [bool]$ok) { if ($ok) { Write-Host "ok   $name" } else { Write-Host "FAIL $name"; $script:failed++ } }
function Day($d, $c) { [pscustomobject]@{ date = $d; contributionCount = $c } }

# 1. streak math
$days = @((Day '2026-12-01' 0), (Day '2026-12-02' 3), (Day '2026-12-03' 1), (Day '2026-12-04' 5), (Day '2026-12-05' 2), (Day '2026-12-06' 4), (Day '2026-12-07' 1), (Day '2026-12-08' 0))
$s = Get-StreakFromDays $days '2026-12-08'
Check 'streak: today at 0 does not break it' ($s.days -eq 6)
Check 'streak: week has 7 values, 0 for empty days' ($s.week.Count -eq 7 -and $s.week[6] -eq 0 -and $s.week[2] -eq 1)
$s = Get-StreakFromDays ($days[0..6] + (Day '2026-12-08' 2)) '2026-12-08'
Check 'streak: today counts when it has contributions' ($s.days -eq 7)
Check 'streak: broken yesterday gives none' ($null -eq (Get-StreakFromDays @((Day '2026-12-06' 3), (Day '2026-12-07' 0), (Day '2026-12-08' 0)) '2026-12-08'))
Check 'streak: future days ignored' ((Get-StreakFromDays @((Day '2026-12-08' 1), (Day '2026-12-09' 0)) '2026-12-08').days -eq 1)

# 2. connect / collect / disconnect on a temp root
$tmp = Join-Path $env:TEMP ('lw-ghcheck-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force $tmp | Out-Null
$ps = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File')
$dat = Join-Path $tmp 'github.dat'
try {
    & powershell.exe @ps (Join-Path $root 'app\connect-github.ps1') -Root $tmp -NoGh -Token 'not-a-real-token' | Out-Null
    Check 'bad token refused and nothing saved' (-not (Test-Path $dat))

    $token = $null
    if (Get-Command gh -ErrorAction SilentlyContinue) { try { $token = (& gh auth token 2>$null | Out-String).Trim() } catch { } }   # gh installed but not signed in (CI)
    if (-not $token) { Write-Host 'skip network checks: gh is not signed in' }
    else {
        & powershell.exe @ps (Join-Path $root 'app\connect-github.ps1') -Root $tmp -NoGh -Token $token | Out-Null
        $saved = [IO.File]::ReadAllText($dat)
        Check 'pasted token saved encrypted, not in plain text' ((Test-Path $dat) -and $saved -notmatch [regex]::Escape($token) -and $saved.Length -gt 100)

        $settings = Join-Path $tmp 'settings.txt'
        [IO.File]::WriteAllText($settings, "show = github, streak`r`n", (New-Object Text.UTF8Encoding $false))
        $out = Join-Path $tmp 'out'
        & powershell.exe @ps (Join-Path $root 'app\collect.ps1') -SettingsPath $settings -OutDir $out -GitHubPath $dat -ClaudeUsagePath (Join-Path $tmp 'none.json') -LogPath (Join-Path $tmp 'u.log') | Out-Null
        $json = [IO.File]::ReadAllText((Join-Path $out 'state.json'))
        $st = $json | ConvertFrom-Json
        Check 'collect reads github.dat' ($null -ne $st.github)
        Check 'token not in state.json' ($json -notmatch [regex]::Escape($token))
        $log = ''; if (Test-Path (Join-Path $tmp 'u.log')) { $log = [IO.File]::ReadAllText((Join-Path $tmp 'u.log')) }
        Check 'token not in the log' ($log -notmatch [regex]::Escape($token))
        Write-Host "     github: $($st.github | ConvertTo-Json -Compress)  streak: $($st.streak | ConvertTo-Json -Compress)"
    }
    & powershell.exe @ps (Join-Path $root 'app\connect-github.ps1') -Root $tmp -Disconnect | Out-Null
    Check 'disconnect removes github.dat' (-not (Test-Path $dat))
}
finally { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }

if ($failed) { Write-Host "$failed check(s) failed"; exit 1 }
Write-Host 'All GitHub checks passed.'
