# Settings window check: builds the window off screen on a copy of settings.txt / tasks.txt, saves a
# picture of it to output/settings-ui.png, runs a scripted save, and checks what was written.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'app\settings.ps1')
$failed = 0
function Check([string]$name, [bool]$ok) { if ($ok) { Write-Host "ok   $name" } else { Write-Host "FAIL $name"; $script:failed++ } }

# Save-Settings keeps notes and unknown lines
$tmp = Join-Path $env:TEMP ('lw-ui-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force $tmp | Out-Null
try {
    $f = Join-Path $tmp 's.txt'
    [IO.File]::WriteAllText($f, "# top note`nshow = all        # which widgets`nodd line without equals`ntheme = pills`n", (New-Object Text.UTF8Encoding $false))
    Save-Settings $f ([ordered]@{ show = 'claude, github'; grok_day = '12' })
    $t = [IO.File]::ReadAllText($f)
    Check 'Save-Settings keeps notes and other lines' ($t -match '# top note' -and $t -match 'show = claude, github\s+# which widgets' -and $t -match 'odd line without equals' -and $t -match 'theme = pills')
    Check 'Save-Settings adds new names at the end' ($t.TrimEnd().EndsWith('grok_day = 12'))

    Copy-Item (Join-Path $root 'settings.txt'), (Join-Path $root 'tasks.txt') $tmp
    $shot = Join-Path $root 'output\settings-ui.png'
    New-Item -ItemType Directory -Force (Split-Path $shot) | Out-Null
    $p = Start-Process powershell.exe -Wait -PassThru -NoNewWindow -ArgumentList @('-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-File', "`"$(Join-Path $root 'app\settings-ui.ps1')`"", '-Root', "`"$tmp`"", '-SelfTest', '-Shot', "`"$shot`"")
    Check 'window builds and saves without errors' ($p.ExitCode -eq 0)
    Check 'window picture saved' ((Test-Path $shot) -and (Get-Item $shot).Length -gt 20KB)

    $S = Read-Settings (Join-Path $tmp 'settings.txt')
    Check 'theme saved' ($S.theme -eq 'terminal')
    Check 'music style saved' ($S.music_style -eq 'card')
    Check 'unticked widget left out of show' ($S.show -notmatch 'codex' -and $S.show -match 'claude' -and $S.show -match 'pet')
    Check 'place saved' ($S.github_place -eq 'middle-right')
    Check 'home theme saved apart' ($S.home_theme -eq 'pills' -and $S.theme -eq 'terminal')
    Check 'home place saved apart' ($S.github_home_place -eq 'top-right' -and $S.github_place -eq 'middle-right')
    Check 'home list saved apart' (-not (Test-Shown @{ show = $S.home_show } 'tasks') -and (Test-Shown $S 'tasks'))
    $HS = Get-HomeSettings $S
    Check 'home settings used by the desktop' ($HS.theme -eq 'pills' -and $HS.github_place -eq 'top-right' -and $HS.claude_place -eq 'below-clock')
    Check 'whole screen layout fills the home places' ($S.notifications_home_place -eq 'bottom-right' -and $S.world_home_place -eq 'top-right' -and $S.claude_place -eq 'below-clock')
    Check 'grok % saved' ($S.grok_day -eq '33')
    Check 'repo link cleaned to owner/name' ($S.github_repo -eq 'octo/hello')
    Check 'notes kept in settings.txt' ([IO.File]::ReadAllText((Join-Path $tmp 'settings.txt')) -match 'pills or terminal')
    $wc = @(([string]$S.world_clocks) -split ',\s*')
    Check 'world clock added from the list' ($wc[-1] -eq 'Seoul|Korea Standard Time|ICN')
    Check 'world clock removed' ($wc -notcontains 'London|GMT Standard Time|LHR' -and $wc.Count -eq 5)
    Check 'home city saved as name|code' ($S.home_clock -eq 'Tokyo|HND')
    Check 'tasks saved' ([IO.File]::ReadAllText((Join-Path $tmp 'tasks.txt')) -eq "[x] One`r`nTwo`r`n")
}
finally { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }

if ($failed) { Write-Host "$failed check(s) failed"; exit 1 }
Write-Host 'All settings window checks passed.'
