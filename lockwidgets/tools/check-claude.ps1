# Claude usage check: the status line tap saves rate_limits, collect.ps1 reads them (dropping stale windows),
# and connect-claude.ps1 connects/disconnects without losing an existing status line.
# Runs on a temp copy of app/ and a temp CLAUDE_CONFIG_DIR: the real ~/.claude is never touched.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$work = Join-Path $env:TEMP ('lockwidgets-claude-' + [guid]::NewGuid().ToString('N'))
$fake = Join-Path $work 'LockWidgets'
New-Item -ItemType Directory -Force "$fake\app", "$work\claude" | Out-Null
Copy-Item "$root\app\*.ps1" "$fake\app\"
$failed = 0
function Test-That([string]$name, [bool]$ok, [string]$detail) {
    if ($ok) { Write-Host "ok   $name" } else { Write-Host "FAIL $name  $detail"; $script:failed++ }
}
$future = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() + 3600
$past = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() - 60
$tap = "$fake\app\claude-statusline.ps1"

# 1. Tap saves rate_limits from the status line JSON
$snap = '{"model":{"display_name":"Opus"},"rate_limits":{"five_hour":{"used_percentage":23.5,"resets_at":' + $future + '},"seven_day":{"used_percentage":41.2,"resets_at":' + $past + '}}}'
$snap | & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $tap | Out-Null
$u = Get-Content "$fake\output\claude_usage.json" -Raw | ConvertFrom-Json
Test-That 'tap: saves five_hour 23.5 and seven_day 41.2' ($u.five_hour.used_percentage -eq 23.5 -and $u.seven_day.used_percentage -eq 41.2) ($u | ConvertTo-Json -Compress)

# 2. A snapshot without rate_limits (API key users, first turn) keeps the last saved numbers
'{"model":{"display_name":"Opus"}}' | & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $tap | Out-Null
$u2 = Get-Content "$fake\output\claude_usage.json" -Raw | ConvertFrom-Json
Test-That 'tap: no rate_limits keeps the last numbers' ($u2.five_hour.used_percentage -eq 23.5) ''

# 3. collect.ps1 with claude auto: 5h shown (24 after rounding), weekly window already reset so hidden
[IO.File]::WriteAllText("$work\settings.txt", "show = claude`nweather_lat =`n")
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$root\app\collect.ps1" -Root $root -SettingsPath "$work\settings.txt" -OutDir $work -CodexDir "$work\none" -ClaudeUsagePath "$fake\output\claude_usage.json" -LogPath "$work\update.log" | Out-Null
$st = Get-Content "$work\state.json" -Raw | ConvertFrom-Json
$cl = @($st.llm)[0]
Test-That 'collect: claude 5h = 24 from the tap' ($cl.id -eq 'claude' -and $cl.a.pct -eq 24) ($cl | ConvertTo-Json -Compress)
Test-That 'collect: reset weekly window is hidden' ($null -eq $cl.b) ''

# 4. connect / disconnect keeps an existing status line
$env:CLAUDE_CONFIG_DIR = "$work\claude"
[IO.File]::WriteAllText("$work\claude\settings.json", '{"model":"opus","statusLine":{"type":"command","command":"echo old-status"}}')
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$fake\app\connect-claude.ps1" | Out-Null
$cs = Get-Content "$work\claude\settings.json" -Raw | ConvertFrom-Json
# by the work folder's unique name: $env:TEMP may be spelled short (RUNNER~1) here and long in the command
Test-That 'connect: statusLine points at the tap' ($cs.statusLine.command -like "*$(Split-Path -Leaf $work)\LockWidgets\app\claude-statusline.ps1*") $cs.statusLine.command
Test-That 'connect: other settings kept, backup written' ($cs.model -eq 'opus' -and (Test-Path "$work\claude\settings.json.lockwidgets-backup")) ''
$out = ($snap | & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $tap | Out-String).Trim()
Test-That 'tap: previous status line still shows' ($out -eq 'old-status') $out
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$fake\app\connect-claude.ps1" | Out-Null
$cs = Get-Content "$work\claude\settings.json" -Raw | ConvertFrom-Json
Test-That 'connect twice: still one tap, previous line not lost' ($cs.statusLine.command -like '*claude-statusline.ps1*' -and ([IO.File]::ReadAllText("$fake\claude_statusline_prev.txt")).Trim() -eq 'echo old-status') ''
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$fake\app\connect-claude.ps1" -Disconnect | Out-Null
$cs = Get-Content "$work\claude\settings.json" -Raw | ConvertFrom-Json
Test-That 'disconnect: previous status line restored' ($cs.statusLine.command -eq 'echo old-status') $cs.statusLine.command

# 5. No previous status line: disconnect removes it
[IO.File]::WriteAllText("$work\claude\settings.json", '{"model":"opus"}')
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$fake\app\connect-claude.ps1" | Out-Null
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$fake\app\connect-claude.ps1" -Disconnect | Out-Null
$cs = Get-Content "$work\claude\settings.json" -Raw | ConvertFrom-Json
Test-That 'disconnect with no previous line: statusLine removed' (-not $cs.PSObject.Properties['statusLine']) ($cs | ConvertTo-Json -Compress)
Remove-Item Env:\CLAUDE_CONFIG_DIR

Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue
if ($failed) { Write-Host "$failed check(s) failed"; exit 1 }
Write-Host 'All Claude usage checks passed.'
