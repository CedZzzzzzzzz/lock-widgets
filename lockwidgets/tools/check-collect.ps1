# M2 check: collect.ps1 writes valid state.json for good, blank, bad and missing settings,
# parses the Codex fixture log, and logs one line per failed source.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$collect = Join-Path $root 'app\collect.ps1'
$fixture = Join-Path $PSScriptRoot 'fixtures\codex'
$work = Join-Path $env:TEMP ('lockwidgets-m2-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force $work | Out-Null
$failed = 0

function Invoke-Collect([string]$name, [string]$settingsText, [string]$codexDir) {
    $dir = Join-Path $work $name
    New-Item -ItemType Directory -Force $dir | Out-Null
    $sp = Join-Path $dir 'settings.txt'
    if ($null -ne $settingsText) { [IO.File]::WriteAllText($sp, $settingsText) }
    $log = Join-Path $dir 'update.log'
    $out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $collect -Root $root -SettingsPath $sp -OutDir $dir -CodexDir $codexDir -ClaudeUsagePath (Join-Path $dir 'claude_usage.json') -LogPath $log 2>&1
    $code = $LASTEXITCODE
    $json = $null
    if (Test-Path "$dir\state.json") { $json = [IO.File]::ReadAllText("$dir\state.json") | ConvertFrom-Json }
    $logLines = @()
    if (Test-Path $log) { $logLines = @([IO.File]::ReadAllLines($log)) }
    return @{ code = $code; out = ($out | Out-String); state = $json; log = $logLines }
}

function Test-That([string]$name, [bool]$ok, [string]$detail) {
    if ($ok) { Write-Host "ok   $name" } else { Write-Host "FAIL $name  $detail"; $script:failed++ }
}

function Get-Llm($state, $id) { return @($state.llm) | Where-Object { $_.id -eq $id } | Select-Object -First 1 }

# 1. Codex auto from the fixture: newest line with rate_limits wins; the weekly window has passed, so it is dropped
$r = Invoke-Collect 'codex-auto' "codex_session = auto`ncodex_weekly = auto`nweather_lat =`n" $fixture
$cx = Get-Llm $r.state 'codex'
Test-That 'codex: exits 0, state.json written' ($r.code -eq 0 -and $r.state) $r.out
Test-That 'codex: 5h = 24 from the newest rate_limits line' ($cx -and $cx.a.pct -eq 24) ($cx | ConvertTo-Json -Compress)
Test-That 'codex: stale weekly window is hidden' ($cx -and $null -eq $cx.b) ($cx | ConvertTo-Json -Compress)

# 2. Typed values override auto
$r = Invoke-Collect 'codex-typed' "codex_session = 30`ncodex_weekly = 92%`nweather_lat =`n" $fixture
$cx = Get-Llm $r.state 'codex'
Test-That 'codex: typed 30 / 92% used' ($cx.a.pct -eq 30 -and $cx.b.pct -eq 92) ($cx | ConvertTo-Json -Compress)

# 3. No Codex logs and auto -> no codex row, no crash
$r = Invoke-Collect 'codex-missing' "claude_session =`nclaude_weekly =`nweather_lat =`n" (Join-Path $work 'nope')
Test-That 'no codex logs: codex hidden' ($r.code -eq 0 -and -not (Get-Llm $r.state 'codex')) $r.out
Test-That 'blank claude values: claude hidden' (-not (Get-Llm $r.state 'claude')) ''

# 4. Garbage settings never crash
$junk = @"
this line has no equals sign
= value without a name
theme = purple
screen = huge
scale = -4
clock_box = 1,2,three
draw_clock = maybe
claude_session = lots
claude_weekly = 250
grok_day = -5
extra_notifications = many
weather_lat = 999
weather_lon = abc
world_clocks = Mars|Olympus Mons Time|OLY, Broken, Tokyo|Tokyo Standard Time|HND
home_clock = |
github_token = # only a comment
"@
$r = Invoke-Collect 'garbage' $junk $fixture
$st = $r.state
Test-That 'garbage: exits 0, state.json written' ($r.code -eq 0 -and $st) $r.out
Test-That 'garbage: theme falls back to pills' ($st.theme -eq 'pills') $st.theme
Test-That 'garbage: clock_box falls back to default' ((@($st.clock_box) -join ',') -eq '38,9,62,29') (@($st.clock_box) -join ',')
Test-That 'garbage: claude 250 clamps to 100, "lots" hidden' ((Get-Llm $st 'claude').b.pct -eq 100 -and $null -eq (Get-Llm $st 'claude').a) ((Get-Llm $st 'claude') | ConvertTo-Json -Compress)
Test-That 'garbage: grok -5 clamps to 0' ((Get-Llm $st 'grok').a.pct -eq 0) ''
Test-That 'garbage: github hidden with blank token' ($null -eq $st.github) ''
Test-That 'garbage: only valid world clock kept' ((@($st.world).Count -eq 1) -and (@($st.world)[0].city -eq 'TOKYO')) (@($st.world) | ConvertTo-Json -Compress)
Test-That 'garbage: weather with bad lon is skipped' ($null -eq $st.weather) ''
Test-That 'garbage: one log line each for clock_box and the two bad clocks' (
    @($r.log | Where-Object { $_ -match 'clock_box' }).Count -eq 1 -and
    @($r.log | Where-Object { $_ -match "Olympus Mons" }).Count -eq 1 -and
    @($r.log | Where-Object { $_ -match "'\s*Broken'" }).Count -eq 1) ($r.log -join ' | ')

# 5. A failing network source logs one line and becomes null
$r = Invoke-Collect 'weather-fail' "weather_lat = 999`nweather_lon = 999`n" $fixture
Test-That 'bad coordinates: weather null' ($r.code -eq 0 -and $null -eq $r.state.weather) $r.out
Test-That 'bad coordinates: exactly one weather log line' (@($r.log | Where-Object { $_ -match ' collect weather: ' }).Count -eq 1) ($r.log -join ' | ')

# 6. Missing settings file uses defaults
$r = Invoke-Collect 'no-settings' $null $fixture
Test-That 'missing settings.txt: exits 0, defaults used' ($r.code -eq 0 -and $r.state.theme -eq 'pills' -and $r.state.wallpaper -like 'file:///*') $r.out

# 7. Tasks: completed_since_last counts new [x] lines against the previous run
$r = Invoke-Collect 'tasks' "weather_lat =`n" $fixture
$dir = Join-Path $work 'tasks'
$prev = [IO.File]::ReadAllText("$dir\state.json") -replace '"done":\s*1', '"done":  0'
[IO.File]::WriteAllText("$dir\state.json", $prev)
$r = Invoke-Collect 'tasks' "weather_lat =`n" $fixture
Test-That 'tasks: one more done than last run gives completed_since_last = 1' ($r.state.tasks.completed_since_last -eq 1) ($r.state.tasks | ConvertTo-Json -Compress)

# 8. show = claude keeps only the Claude meters
$r = Invoke-Collect 'show-claude' "show = claude`nclaude_session = 62`nclaude_weekly = 41`ncodex_session = 20`ncodex_weekly = 20`n" $fixture
$st = $r.state
$others = @('media', 'weather', 'notifications', 'tasks', 'github', 'world' | Where-Object { $null -ne $st.$_ })
Test-That 'show = claude: only the claude row' ((@($st.llm).Count -eq 1) -and (@($st.llm)[0].id -eq 'claude')) ($st.llm | ConvertTo-Json -Compress)
Test-That 'show = claude: every other widget null' ($others.Count -eq 0 -and $null -eq $st.system.cpu -and $null -eq $st.system.mem -and $null -eq $st.system.battery) ($others -join ',')

# 9. <name>_place: valid spots used, a bad one logged and left at its default
$r = Invoke-Collect 'place' "claude_place = middle-right`ngithub_place = Top-Left`ntasks_place = somewhere`nweather_lat =`n" $fixture
$pl = $r.state.place
Test-That 'place: claude middle-right, github top-left (case ignored)' ($pl.claude -eq 'middle-right' -and $pl.github -eq 'top-left') ($pl | ConvertTo-Json -Compress)
Test-That 'place: bad tasks_place keeps bottom-left and logs one line' ($pl.tasks -eq 'bottom-left' -and @($r.log | Where-Object { $_ -match 'tasks_place' }).Count -eq 1) ($r.log -join ' | ')

Remove-Item -Recurse -Force $work
if ($failed) { Write-Host "$failed check(s) failed"; exit 1 }
Write-Host 'All M2 checks passed.'
