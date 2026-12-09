# Step 2 of update.ps1: gathers every data source into output/state.json.
# Each source is wrapped: a failure logs one line to logs/update.log and leaves that block null.
# PowerShell 5.1 compatible.
param(
    [string]$Root = (Split-Path -Parent $PSScriptRoot),
    [string]$SettingsPath = '',
    [string]$OutDir = '',
    [string]$CodexDir = "$HOME\.codex\sessions",
    [string]$ClaudeUsagePath = '',   # default: <Root>\output\claude_usage.json (claude-statusline.ps1 writes it)
    [string]$GitHubPath = '',        # default: <Root>\github.dat (connect-github.ps1 writes it)
    [string]$TodoistPath = '',       # default: <Root>\todoist.dat (the settings window writes it, encrypted)
    [string]$CalendarPath = '',      # default: <Root>\calendar.dat (the calendar's secret iCal address, encrypted)
    [string]$Cache = '',
    [string]$TasksPath = '',         # default: <Root>\tasks.txt             # settings preview: reuse the data blocks in this file if it exists, else gather and save them there
    [string]$LogPath = '',
    [switch]$ForHome                 # desktop widgets: use the home screen's theme and widget list
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'settings.ps1')

if (-not $SettingsPath) { $SettingsPath = Join-Path $Root 'settings.txt' }
if (-not $OutDir) { $OutDir = Join-Path $Root 'output' }
if (-not $LogPath) { $LogPath = Join-Path $Root 'logs\update.log' }
if (-not $ClaudeUsagePath) { $ClaudeUsagePath = Join-Path $Root 'output\claude_usage.json' }
if (-not $TasksPath) { $TasksPath = Join-Path $Root 'tasks.txt' }
if (-not $GitHubPath) { $GitHubPath = Join-Path $Root 'github.dat' }
if (-not $TodoistPath) { $TodoistPath = Join-Path $Root 'todoist.dat' }
if (-not $CalendarPath) { $CalendarPath = Join-Path $Root 'calendar.dat' }
$Inv = [Globalization.CultureInfo]::InvariantCulture
$Utf8 = New-Object Text.UTF8Encoding $false
if (-not (Test-Path $OutDir)) { New-Item -ItemType Directory -Force $OutDir | Out-Null }   # sources write their caches here

function Write-LwLog([string]$msg) {
    try {
        $dir = Split-Path -Parent $LogPath
        if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
        # keep the log small: once over 512 KB, keep the last 1000 lines
        if ((Test-Path $LogPath) -and (Get-Item $LogPath).Length -gt 512KB) {
            $keep = [IO.File]::ReadAllLines($LogPath) | Select-Object -Last 1000
            [IO.File]::WriteAllLines($LogPath, [string[]]$keep, $Utf8)
        }
        [IO.File]::AppendAllText($LogPath, (Get-Date).ToString('yyyy-MM-dd HH:mm:ss', $Inv) + " collect $msg`r`n", $Utf8)
    } catch { }
}

# Runs one source; on error logs "<name>: <message>" and returns $null.
function Get-Source([string]$name, [scriptblock]$block) {
    try { return & $block }
    catch { Write-LwLog ("{0}: {1}" -f $name, $_.Exception.Message); return $null }
}

function ConvertTo-FileUri([string]$path) { return ([Uri](Resolve-Path -LiteralPath $path).ProviderPath).AbsoluteUri }

$S = Read-Settings $SettingsPath
if ($ForHome) { $S = Get-HomeSettings $S }
$now = Get-Date

$previous = $null
$prevPath = Join-Path $OutDir 'state.json'
if (Test-Path $prevPath) { $previous = Get-Source 'previous state' { [IO.File]::ReadAllText($prevPath) | ConvertFrom-Json } }

# ---------- screen and layout ----------

$screen = Get-Source 'screen' {
    $w = 0; $h = 0
    $m = [regex]::Match([string]$S.screen, '^\s*(\d{3,5})\s*[xX]\s*(\d{3,5})\s*$')
    if ($m.Success) { $w = [int]$m.Groups[1].Value; $h = [int]$m.Groups[2].Value }
    else {
        $vc = Get-CimInstance Win32_VideoController | Where-Object { $_.CurrentHorizontalResolution -gt 0 } | Select-Object -First 1
        if ($vc) { $w = [int]$vc.CurrentHorizontalResolution; $h = [int]$vc.CurrentVerticalResolution }
    }
    $scale = Get-SettingNumber $S.scale 0
    if ($scale -le 0) {
        $dpi = (Get-ItemProperty 'HKCU:\Control Panel\Desktop\WindowMetrics' -Name AppliedDPI -ErrorAction SilentlyContinue).AppliedDPI
        $scale = 1.0
        if ($dpi) { $scale = $dpi / 96.0 }
    }
    if ($w -le 0) { throw "could not read the screen size, using 1920x1080" }
    [ordered]@{ w = $w; h = $h; scale = [Math]::Round($scale, 3) }
}
if (-not $screen) { $screen = [ordered]@{ w = 1920; h = 1080; scale = 1.0 } }
# widget_size = auto, 100, 115 or 130 (%): the lock screen is laid out on a smaller page, then scaled up to the screen.
# auto follows Windows' display scaling (like Windows' own lock screen clock), 100% to 150%.
$zoom = (Get-SettingNumber $S.widget_size 0) / 100.0
if ($zoom -le 0) { $zoom = [Math]::Round([double]$screen.scale, 2) }
if ($zoom -lt 1) { $zoom = 1.0 } elseif ($zoom -gt 1.5) { $zoom = 1.5 }
$screen.zoom = $zoom

$clockBox = @(38, 9, 62, 29)
$cb = @(([string]$S.clock_box) -split ',' | ForEach-Object { Get-SettingNumber $_ -1 })
if ($cb.Count -eq 4 -and -not ($cb | Where-Object { $_ -lt 0 -or $_ -gt 100 }) -and $cb[0] -lt $cb[2] -and $cb[1] -lt $cb[3]) { $clockBox = $cb }
elseif ([string]$S.clock_box -ne '') { Write-LwLog "settings: clock_box '$($S.clock_box)' is not 4 numbers left,top,right,bottom; using 38,9,62,29" }

$wallpaper = Get-Source 'wallpaper' {
    $p = [string]$S.wallpaper
    if ($p -eq '') { return $null }
    if (-not [IO.Path]::IsPathRooted($p)) { $p = Join-Path $Root $p }
    if (-not (Test-Path -LiteralPath $p)) { throw "file not found: $p" }
    ConvertTo-FileUri $p
}

# Settings preview: layout changes reuse the data gathered a moment ago (gathering takes seconds)
$cached = $null
if ($Cache -and (Test-Path $Cache)) { $cached = Get-Source 'cache' { [IO.File]::ReadAllText($Cache) | ConvertFrom-Json } }
if ($cached) {
    $llm = $null; $world = $null   # JSON turns a 1-item list into an object; the page needs lists
    if ($cached.llm) { $llm = @($cached.llm) }
    $tasks = $cached.tasks; $github = $cached.github; $streak = $cached.streak; $notifApps = @($cached.notif_apps | Where-Object { $_ })
    $weather = $cached.weather; $system = $cached.system; $media = $cached.media; $meeting = $cached.meeting
    if ($cached.world) { $world = @($cached.world) }
} else {   # sources below are not indented under this else, to keep the diff small

# ---------- LLM usage ----------

# Latest Codex CLI rollout log -> rate limit %. A window whose reset time has passed is dropped (stale).
function Get-CodexLimits([string]$dir) {
    $r = @{ session = $null; weekly = $null }
    if (-not (Test-Path -LiteralPath $dir)) { return $r }
    $file = Get-ChildItem -LiteralPath $dir -Recurse -Filter 'rollout-*.jsonl' -File | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (-not $file) { return $r }
    # Codex keeps its live log open for writing, so read with sharing on
    $fs = [IO.File]::Open($file.FullName, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]'ReadWrite, Delete')
    try { $lines = (New-Object IO.StreamReader($fs)).ReadToEnd() -split "`n" } finally { $fs.Dispose() }
    $nowUnix = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    for ($i = $lines.Count - 1; $i -ge 0; $i--) {
        if ($lines[$i] -notmatch '"rate_limits"\s*:\s*\{') { continue }
        foreach ($pair in @(@('primary', 'session'), @('secondary', 'weekly'))) {
            $m = [regex]::Match($lines[$i], '"' + $pair[0] + '"\s*:\s*\{(?<b>[^{}]*)\}')
            if (-not $m.Success) { continue }
            $pct = [regex]::Match($m.Groups['b'].Value, '"used_percent"\s*:\s*(?<v>[\d.]+)')
            $reset = [regex]::Match($m.Groups['b'].Value, '"resets_at"\s*:\s*(?<v>\d+)')
            if (-not $pct.Success) { continue }
            if ($reset.Success -and [int64]$reset.Groups['v'].Value -lt $nowUnix) { continue }
            $r[$pair[1]] = Get-SettingPct $pct.Groups['v'].Value
        }
        # newer Codex also logs other limits (e.g. "premium") with primary/secondary null: keep looking back
        if ($null -ne $r.session -or $null -ne $r.weekly) { return $r }
    }
    return $r
}

# output/claude_usage.json, written by claude-statusline.ps1 after each Claude Code reply. A window whose reset
# time has passed is dropped (stale).
function Get-ClaudeLimits([string]$path) {
    $r = @{ session = $null; weekly = $null }
    if (-not (Test-Path -LiteralPath $path)) { return $r }
    $u = [IO.File]::ReadAllText($path) | ConvertFrom-Json
    $nowUnix = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    foreach ($pair in @(@('five_hour', 'session'), @('seven_day', 'weekly'))) {
        $w = $u.($pair[0])
        if (-not $w -or $null -eq $w.used_percentage) { continue }
        if ($null -ne $w.resets_at -and [int64]$w.resets_at -lt $nowUnix) { continue }
        $r[$pair[1]] = Get-SettingPct $w.used_percentage
    }
    return $r
}

function New-LlmRow($id, $name, $aLabel, $aPct, $bLabel, $bPct) {
    if ($null -eq $aPct -and $null -eq $bPct) { return $null }
    $a = $null; $b = $null
    if ($null -ne $aPct) { $a = [ordered]@{ label = $aLabel; pct = $aPct } }
    if ($null -ne $bPct) { $b = [ordered]@{ label = $bLabel; pct = $bPct } }
    return [ordered]@{ id = $id; name = $name; a = $a; b = $b }
}

$llm = @(Get-Source 'llm' {
    $codex = @{ session = $null; weekly = $null }
    if ($S.codex_session -eq 'auto' -or $S.codex_weekly -eq 'auto') {
        $c = Get-Source 'codex logs' { Get-CodexLimits $CodexDir }
        if ($c) { $codex = $c }
    }
    $cs = $codex.session; if ($S.codex_session -ne 'auto') { $cs = Get-SettingPct $S.codex_session }
    $cw = $codex.weekly; if ($S.codex_weekly -ne 'auto') { $cw = Get-SettingPct $S.codex_weekly }
    $claude = @{ session = $null; weekly = $null }
    if ($S.claude_session -eq 'auto' -or $S.claude_weekly -eq 'auto') {
        $k = Get-Source 'claude usage' { Get-ClaudeLimits $ClaudeUsagePath }
        if ($k) { $claude = $k }
    }
    $ks = $claude.session; if ($S.claude_session -ne 'auto') { $ks = Get-SettingPct $S.claude_session }
    $kw = $claude.weekly; if ($S.claude_weekly -ne 'auto') { $kw = Get-SettingPct $S.claude_weekly }
    $rows = @(
        (New-LlmRow 'claude' 'Claude' '5h' $ks 'wk' $kw),
        (New-LlmRow 'codex' 'Codex' '5h' $cs 'wk' $cw),
        (New-LlmRow 'grok' 'Grok' 'day' (Get-SettingPct $S.grok_day) 'mo' (Get-SettingPct $S.grok_month))
    )
    $rows
} | Where-Object { $_ })
if ($llm.Count -eq 0) { $llm = $null }

# ---------- tasks ----------

$tasks = Get-Source 'tasks' {
    $p = $TasksPath
    if (-not (Test-Path $p)) { return $null }
    $open = @(); $done = 0; $list = @(); $n = -1
    foreach ($line in [IO.File]::ReadAllLines($p)) {
        $n++
        $t = $line.Trim()
        if ($t -eq '') { continue }
        if ($t -match '^\[[xX]\]') { $done++ }
        else {
            $open += ($t -replace '^\[\s?\]\s*', '')
            # line = where it is in tasks.txt, so the desktop widgets can tick it off
            if ($list.Count -lt 3) { $list += [ordered]@{ title = $open[-1]; line = $n } }
        }
    }
    $prevDone = $done
    if ($previous -and $previous.tasks -and $null -ne $previous.tasks.done) { $prevDone = [int]$previous.tasks.done }
    $next = $null
    if ($open.Count) { $next = $open[0] }
    [ordered]@{ open = $open.Count; next = $next; done = $done; completed_since_last = [Math]::Max(0, $done - $prevDone); items = $list; source = 'tasks' }
}

# Todoist, when connected, replaces tasks.txt: overdue and today's tasks (open counts these), then the
# next 7 days so the widget still has something to say when today is clear. Most urgent first.
# A failure hides the widget rather than falling back to an out-of-date tasks.txt.
if (Test-Path $TodoistPath) {
    $tasks = Get-Source 'todoist' {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $h = @{ Authorization = "Bearer $(Unprotect-LwSecret $TodoistPath)" }
        $items = @(); $cursor = $null; $pages = 0
        do {
            $u = 'https://api.todoist.com/api/v1/tasks/filter?limit=200&query=' + [uri]::EscapeDataString('overdue | today | next 7 days')
            if ($cursor) { $u += '&cursor=' + [uri]::EscapeDataString($cursor) }
            $r = Invoke-RestMethod $u -Headers $h -TimeoutSec 15
            $items += @($r.results); $cursor = $r.next_cursor; $pages++
        } while ($cursor -and $pages -lt 5)
        $today = $now.ToString('yyyy-MM-dd', $Inv)
        $all = @($items | Where-Object { $_ -and -not $_.checked } | Sort-Object @{ e = { [string]$_.due.date -gt $today } }, @{ e = { - [int]$_.priority } }, @{ e = { [string]$_.due.date } }, @{ e = { [int]$_.day_order } })
        $open = @($all | Where-Object { [string]$_.due.date -le $today })
        $done = 0
        try {
            $since = $now.Date.ToUniversalTime().ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", $Inv); $until = $now.Date.AddDays(1).ToUniversalTime().ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", $Inv)
            $c = Invoke-RestMethod "https://api.todoist.com/api/v1/tasks/completed/by_completion_date?limit=200&since=$since&until=$until" -Headers $h -TimeoutSec 15
            $done = @($c.items | Where-Object { $_ }).Count
        } catch { Write-LwLog "todoist: completed tasks failed: $($_.Exception.Message)" }
        $prevDone = $done
        if ($previous -and $previous.tasks -and $null -ne $previous.tasks.done) { $prevDone = [int]$previous.tasks.done }
        # top three for the Terminal list: p = 1 (urgent) to 4, as Todoist's apps show it; due = OVERDUE, TODAY, TMRW or a weekday
        $list = @()
        foreach ($x in @($all | Select-Object -First 3)) {
            $d = ([string]$x.due.date); if ($d.Length -gt 10) { $d = $d.Substring(0, 10) }
            $due = 'TODAY'
            if ($d -and $d -lt $today) { $due = 'OVERDUE' }
            elseif ($d -gt $today) { $dd = [DateTime]::ParseExact($d, 'yyyy-MM-dd', $Inv); $due = $(if ($dd -eq $now.Date.AddDays(1)) { 'TMRW' } else { $dd.ToString('ddd', $Inv).ToUpper() }) }
            $list += [ordered]@{ id = [string]$x.id; title = [string]$x.content; p = 5 - [Math]::Max(1, [Math]::Min(4, [int]$x.priority)); due = $due }
        }
        $next = $null
        if ($list.Count) { $next = $list[0].title; if ($list[0].due -eq 'TMRW') { $next += ' (tomorrow)' } elseif ($list[0].due -ne 'TODAY' -and $list[0].due -ne 'OVERDUE') { $next += " ($($list[0].due.Substring(0,1))$($list[0].due.Substring(1).ToLower()))" } }
        if (-not $all.Count) { return $null }   # nothing this week: hide the widget
        [ordered]@{ open = $open.Count; next = $next; done = $done; completed_since_last = [Math]::Max(0, $done - $prevDone); items = $list; source = 'todoist' }
    }
}

# ---------- calendar ----------

# The calendar's secret iCal address (Google: Settings > your calendar > Integrate calendar). The feed is read
# at most every 15 minutes; only the next event is kept (output\calendar_next.json), not the calendar itself.
$meeting = $null
if (Test-Path $CalendarPath) {
    $meeting = Get-Source 'calendar' {
        . (Join-Path $PSScriptRoot 'calendar.ps1')
        $cachePath = Join-Path $OutDir 'calendar_next.json'
        $evs = @(); $fresh = $false
        if (Test-Path $cachePath) {
            $c = [IO.File]::ReadAllText($cachePath) | ConvertFrom-Json
            if (($now - [DateTime]::Parse($c.fetched, $Inv)).TotalMinutes -lt 15) {
                $fresh = $true
                # the cached list holds the next few events: drop the ones that ended
                $evs = @(foreach ($x in @($c.events)) { if (-not $x) { continue }; $e = @{ title = [string]$x.title; start = [DateTime]::Parse($x.start, $Inv); end = [DateTime]::Parse($x.end, $Inv) }; if ($e.end -gt $now -or ($e.end -eq $e.start -and $e.start -ge $now)) { $e } })
            }
        }
        if (-not $fresh) {
            [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
            $wc = New-Object Net.WebClient; $wc.Encoding = [Text.Encoding]::UTF8
            $text = $wc.DownloadString((Unprotect-LwSecret $CalendarPath)); $wc.Dispose()
            if ($text -notmatch 'BEGIN:VCALENDAR') { throw 'the calendar address did not return a calendar' }
            # keep the next five (7 days ahead), so the list moves on between downloads
            $list = @(); $t = $now
            for ($i = 0; $i -lt 5; $i++) {
                $e = Get-NextIcsEvent $text $t 168   # the next 7 days
                if (-not $e) { break }
                $list += [ordered]@{ title = $e.title; start = $e.start.ToString('s', $Inv); end = $e.end.ToString('s', $Inv) }
                $evs += $e
                $t = $e.start.AddSeconds(1); if ($e.end -gt $t) { $t = $e.end }
            }
            [IO.File]::WriteAllText($cachePath, ([ordered]@{ fetched = $now.ToString('s', $Inv); events = $list } | ConvertTo-Json -Depth 4), $Utf8)
        }
        if (-not $evs.Count) { return $null }
        [ordered]@{ label = (Format-IcsEvent $evs[0] $now); events = @($evs | Select-Object -First 3 | ForEach-Object { Format-IcsRow $_ $now }) }
    }
}

# ---------- GitHub ----------

# Token: github_token in settings.txt, else github.dat from connect-github ("gh" = ask the GitHub CLI, else DPAPI-encrypted)
$ghToken = ([string]$S.github_token).Trim()
if (-not $ghToken -and (Test-Path $GitHubPath)) {
    $ghToken = Get-Source 'github token' {
        $d = ([IO.File]::ReadAllText($GitHubPath)).Trim()
        if ($d -eq 'gh') { $t = (& gh auth token 2>$null | Out-String).Trim(); if ($LASTEXITCODE -ne 0 -or -not $t) { throw 'gh auth token failed; run connect-github.bat again' }; return $t }
        $sec = ConvertTo-SecureString $d
        [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec))
    }
}
if ($ghToken) { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 }

# Everything is found from the account: one GraphQL call for contributions, PRs, issues, review requests
# and CI on the repo pushed to most recently (or github_repo if set), plus the notifications list.
$github = $null; $streak = $null
if ($ghToken) {
    $gh = Get-Source 'github' {
        $repoQ = 'repositories(first: 1, orderBy: {field: PUSHED_AT, direction: DESC}, ownerAffiliations: [OWNER, COLLABORATOR, ORGANIZATION_MEMBER]) { nodes { ...R } }'
        $m = [regex]::Match([string]$S.github_repo, '^([\w.-]+)/([\w.-]+)$')
        $pinned = ''
        if ($m.Success) { $pinned = "pinned: repository(owner: `"$($m.Groups[1].Value)`", name: `"$($m.Groups[2].Value)`") { ...R }" }
        $q = @"
query {
  viewer {
    login
    contributionsCollection { contributionCalendar { weeks { contributionDays { date contributionCount } } } }
    pullRequests(states: OPEN) { totalCount }
    $repoQ
  }
  $pinned
  reviews: search(query: "is:open is:pr review-requested:@me archived:false", type: ISSUE) { issueCount }
  issues: search(query: "is:open is:issue assignee:@me archived:false", type: ISSUE) { issueCount }
  assigned: search(query: "is:open is:pr assignee:@me archived:false", type: ISSUE) { issueCount }
}
fragment R on Repository { nameWithOwner defaultBranchRef { target { ... on Commit { statusCheckRollup { state } } } } }
"@
        $h = @{ Authorization = "Bearer $ghToken"; 'User-Agent' = 'LockWidgets' }
        $r = Invoke-RestMethod 'https://api.github.com/graphql' -Method Post -Headers $h -Body (@{ query = $q } | ConvertTo-Json -Compress) -ContentType 'application/json' -TimeoutSec 20
        if ($r.errors -and -not $r.data) { throw (@($r.errors)[0]).message }
        $v = $r.data.viewer
        $days = @($v.contributionsCollection.contributionCalendar.weeks | ForEach-Object { $_.contributionDays } | Sort-Object date)
        $today = $now.ToString('yyyy-MM-dd', $Inv)
        $todayCount = 0
        $d = $days | Where-Object { $_.date -eq $today } | Select-Object -First 1
        if ($d) { $todayCount = [int]$d.contributionCount }

        $repo = $r.data.pinned; if (-not $repo) { $repo = @($v.repositories.nodes)[0] }
        $ci = $null; $ciRepo = $null
        if ($repo) {
            $ciRepo = [string]$repo.nameWithOwner
            switch ([string]$repo.defaultBranchRef.target.statusCheckRollup.state) {
                'SUCCESS' { $ci = 'passing' } 'FAILURE' { $ci = 'failing' } 'ERROR' { $ci = 'failing' } 'PENDING' { $ci = 'running' } 'EXPECTED' { $ci = 'running' }
            }
        }
        # shortcut: reads at most 50 unread notifications, paginate if that is ever too low
        # PS 5.1 hands back a JSON list as one object; ForEach-Object unrolls it
        $n = @(Invoke-RestMethod 'https://api.github.com/notifications?per_page=50' -Headers $h -TimeoutSec 15 | ForEach-Object { $_ })
        $mentions = @($n | Where-Object { $_.reason -in 'mention', 'team_mention' }).Count
        @{
            github = [ordered]@{
                user = [string]$v.login; reviews = [int]$r.data.reviews.issueCount; notifications = $n.Count; mentions = $mentions
                my_prs = [int]$v.pullRequests.totalCount; assigned = [int]$r.data.assigned.issueCount; issues = [int]$r.data.issues.issueCount
                today = $todayCount; ci = $ci; ci_repo = $ciRepo
            }
            streak = (Get-StreakFromDays $days $today)
        }
    }
    if ($gh) { $github = $gh.github; $streak = $gh.streak }
}

# Every app's notifications still in the Windows notification center (Discord, Slack, Chrome...), plus
# GitHub's unread count. Grouped per app, newest first; notif_apps picks which count (after the cache, below).
# Web notifications only carry the browser's name: Gmail or Facebook installed as an app from Chrome show as their own.
$notifApps = Get-Source 'notifications' {
    $byApp = [ordered]@{}
    Add-Type -AssemblyName System.Runtime.WindowsRuntime
    [void][Windows.UI.Notifications.Management.UserNotificationListener, Windows.UI.Notifications, ContentType = WindowsRuntime]
    $l = [Windows.UI.Notifications.Management.UserNotificationListener]::Current
    if ([string]$l.GetAccessStatus() -ne 'Allowed') { Write-LwLog 'notifications: Windows does not allow reading notifications (Settings, Privacy, Notifications)' }
    else {
        $asTask = @([WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
        $t = $asTask.MakeGenericMethod([Collections.Generic.IReadOnlyList[Windows.UI.Notifications.UserNotification]]).Invoke($null, @($l.GetNotificationsAsync([Windows.UI.Notifications.NotificationKinds]::Toast)))
        if (-not $t.Wait(10000)) { throw 'the notification center did not answer' }
        foreach ($n in @($t.Result | Sort-Object { $_.CreationTime.UtcDateTime } -Descending)) {
            $app = ''; try { $app = [string]$n.AppInfo.DisplayInfo.DisplayName } catch { }
            if (-not $app) { continue }
            $texts = @()
            try { $b = $n.Notification.Visual.GetBinding([Windows.UI.Notifications.KnownNotificationBindings]::ToastGeneric); if ($b) { $texts = @($b.GetTextElements() | ForEach-Object { ([string]$_.Text).Trim() } | Where-Object { $_ }) } } catch { }
            if (-not $byApp.Contains($app)) { $byApp[$app] = [ordered]@{ name = $app; count = 0; items = @() } }
            $a = $byApp[$app]; $a.count++
            if ($a.items.Count -lt 3 -and $texts.Count) {
                $title = $texts[0]; if ($title.Length -gt 80) { $title = $title.Substring(0, 80) }
                $body = ''; if ($texts.Count -gt 1) { $body = $texts[1]; if ($body.Length -gt 120) { $body = $body.Substring(0, 120) } }
                $a.items += [ordered]@{ title = $title; text = $body; at = $n.CreationTime.LocalDateTime.ToString('HH:mm', $Inv) }
            }
        }
    }
    if ($github -and $github.notifications -gt 0) { $byApp['GitHub'] = [ordered]@{ name = 'GitHub'; count = [int]$github.notifications; items = @() } }
    # names seen, for the settings window's app list
    $seenPath = Join-Path $OutDir 'notif_apps.json'
    $seen = @(); if (Test-Path $seenPath) { try { $j = ConvertFrom-Json ([IO.File]::ReadAllText($seenPath)); $seen = @($j) } catch { } }
    $seen = @(@($byApp.Keys) + $seen | Where-Object { $_ } | Select-Object -Unique | Select-Object -First 40)
    [IO.File]::WriteAllText($seenPath, (ConvertTo-Json @($seen)), $Utf8)
    @($byApp.Values)
}

# ---------- weather ----------

function Get-WeatherLabel([int]$code) {
    if ($code -eq 0) { return 'Clear' }
    if ($code -le 2) { return 'Partly cloudy' }
    if ($code -eq 3) { return 'Overcast' }
    if ($code -in 45, 48) { return 'Fog' }
    if ($code -ge 51 -and $code -le 57) { return 'Drizzle' }
    if ($code -in 61, 66, 80) { return 'Light rain' }
    if ($code -in 63, 81) { return 'Rain' }
    if ($code -in 65, 67, 82) { return 'Heavy rain' }
    if ($code -ge 71 -and $code -le 77 -or $code -in 85, 86) { return 'Snow' }
    if ($code -ge 95) { return 'Thunderstorm' }
    return $null
}

$weather = $null
$lat = Get-SettingNumber $S.weather_lat $null; $lon = Get-SettingNumber $S.weather_lon $null
if ($null -ne $lat -and $null -ne $lon) {
    $weather = Get-Source 'weather' {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $url = 'https://api.open-meteo.com/v1/forecast?latitude={0}&longitude={1}&current=temperature_2m,weather_code' -f $lat.ToString($Inv), $lon.ToString($Inv)
        $r = Invoke-RestMethod $url -TimeoutSec 15
        [ordered]@{ temp_c = [Math]::Round([double]$r.current.temperature_2m); label = Get-WeatherLabel ([int]$r.current.weather_code) }
    }
}

# ---------- system ----------

$system = Get-Source 'system' {
    $cpu = Get-Source 'cpu' { [int](Get-CimInstance Win32_Processor | Measure-Object LoadPercentage -Average).Average }
    $mem = Get-Source 'memory' {
        $os = Get-CimInstance Win32_OperatingSystem
        [int][Math]::Round(100 * (1 - $os.FreePhysicalMemory / $os.TotalVisibleMemorySize))
    }
    $bat = Get-Source 'battery' {
        $b = Get-CimInstance Win32_Battery | Select-Object -First 1
        if ($b) { [int]$b.EstimatedChargeRemaining } else { $null }
    }
    [ordered]@{ cpu = $cpu; mem = $mem; battery = $bat }
}

# ---------- now playing (WinRT; optional) ----------

. (Join-Path $PSScriptRoot 'media.ps1')
$media = Get-Source 'media' {
    $m = Get-NowPlaying (Join-Path $OutDir 'album_art')
    if (-not $m) { return $null }
    # ?t= so Edge does not reuse a cached cover from an earlier track
    $art = $null; if ($m.art_file) { $art = (ConvertTo-FileUri $m.art_file) + '?t=' + $now.Ticks }
    [ordered]@{ title = $m.title; artist = $m.artist; album = $m.album; state = $m.state; source = $m.source; brand = $m.brand; position_s = $m.position_s; duration_s = $m.duration_s; art = $art }
}

# ---------- world clock ----------

function Format-HourDiff([double]$h) {
    $sign = '+'; if ($h -lt 0) { $sign = '-' }
    return $sign + [Math]::Abs($h).ToString('0.##', $Inv) + 'H'
}

$world = @(Get-Source 'world clocks' {
    $rows = @()
    $localOffset = [TimeZoneInfo]::Local.GetUtcOffset($now).TotalHours
    $homeClock = ([string]$S.home_clock) -split '\|'
    if ($homeClock[0].Trim() -ne '') {
        $code = ''; if ($homeClock.Count -gt 1) { $code = $homeClock[1].Trim() }
        $rows += [ordered]@{ city = $homeClock[0].Trim().ToUpperInvariant(); code = $code; time = $now.ToString('HH:mm', $Inv); diff = 'HOME'; home = $true }
    }
    foreach ($entry in (([string]$S.world_clocks) -split ',')) {
        $f = $entry -split '\|'
        if ($f[0].Trim() -eq '') { continue }
        if ($f.Count -lt 2) { Write-LwLog "world clocks: '$entry' needs City|Windows zone id|CODE"; continue }
        try { $tz = [TimeZoneInfo]::FindSystemTimeZoneById($f[1].Trim()) }
        catch { Write-LwLog "world clocks: unknown time zone '$($f[1].Trim())'"; continue }
        $t = [TimeZoneInfo]::ConvertTime($now, $tz)
        $code = ''; if ($f.Count -gt 2) { $code = $f[2].Trim() }
        $rows += [ordered]@{ city = $f[0].Trim().ToUpperInvariant(); code = $code; time = $t.ToString('HH:mm', $Inv); diff = Format-HourDiff ($tz.GetUtcOffset($now).TotalHours - $localOffset) }
    }
    $rows
} | Where-Object { $_ })
if ($world.Count -eq 0) { $world = $null }

if ($Cache) {
    $blocks = [ordered]@{ llm = $llm; tasks = $tasks; github = $github; streak = $streak; notif_apps = $notifApps; weather = $weather; system = $system; media = $media; world = $world; meeting = $meeting }
    Get-Source 'cache' { [IO.File]::WriteAllText($Cache, ($blocks | ConvertTo-Json -Depth 8), $Utf8) } | Out-Null
}
}   # end of: sources (skipped when the preview cache was reused)

# ---------- notifications: only the apps ticked in notif_apps (all = every app), most first ----------

$notifications = Get-Source 'notifications' {
    $want = @(([string]$S.notif_apps) -split ',' | ForEach-Object { $_.Trim().ToLowerInvariant() } | Where-Object { $_ })
    $apps = @($notifApps | Where-Object { $_ -and ($want -contains 'all' -or $want -contains ([string]$_.name).ToLowerInvariant()) } | Sort-Object { - [int]$_.count })
    $extra = [int](Get-SettingNumber $S.extra_notifications 0)
    $total = $extra; foreach ($a in $apps) { $total += [int]$a.count }
    if ($total -le 0) { return $null }
    $src = $null; if ($apps.Count) { $src = (@($apps | Select-Object -First 3 | ForEach-Object { $_.name }) -join ', ') }
    [ordered]@{ unread = $total; sources = $src; apps = $apps }
}

# One-line summary of those notifications from the local Ollama (ollama_model; blank = off). Desktop list only:
# the lock screen never shows it. Reused while the notifications are the same, so Ollama runs only on a change.
if ($notifications -and ([string]$S.ollama_model).Trim()) {
    $lines = @(foreach ($a in $notifications.apps) {
        $its = @($a.items | Where-Object { $_ })
        if ($its.Count) { foreach ($x in $its) { "$($a.name): $($x.title) - $($x.text)" } } else { "$($a.name): $($a.count) unread" }
    })
    $sha = [Security.Cryptography.SHA1]::Create()   # a fingerprint, so state.json does not keep the messages twice
    $key = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes(($lines -join "`n") + '|' + ([string]$S.ollama_model).Trim()))) -replace '-', ''
    $old = $null; if ($previous -and $previous.notifications) { $old = $previous.notifications }
    if ($old -and $old.summary_key -eq $key -and $old.summary) { $notifications.summary = [string]$old.summary }
    else {
        $notifications.summary = $null
        try {
            # shortcut: Ollama's default local address only; add an ollama_url setting if it ever runs elsewhere
            $body = @{ model = ([string]$S.ollama_model).Trim(); stream = $false; options = @{ temperature = 0.2; num_predict = 40 }
                prompt = "Summarize these unread notifications in one line under 12 words, no quotes:`n" + ($lines -join "`n") } | ConvertTo-Json
            $r = Invoke-RestMethod 'http://127.0.0.1:11434/api/generate' -Method Post -Body ([Text.Encoding]::UTF8.GetBytes($body)) -ContentType 'application/json; charset=utf-8' -TimeoutSec 10
            $t = (([string]$r.response).Trim() -split "`n")[0].Trim().Trim('"', "'")
            if ($t.Length -gt 120) { $t = $t.Substring(0, 120) }
            if ($t) { $notifications.summary = $t }
        } catch {
            # Ollama not running: no summary, and no log line every refresh
            if ($_.Exception -isnot [Net.WebException] -or $_.Exception.Status -ne 'ConnectFailure') { Write-LwLog "ollama: $($_.Exception.Message)" }
        }
    }
    if ($notifications.summary) { $notifications.summary_key = $key }
}

# ---------- show = ... (drop what the owner hid, so layout and pet zones match what is drawn) ----------

if ($llm) { $llm = @($llm | Where-Object { Test-Shown $S $_.id }); if ($llm.Count -eq 0) { $llm = $null } }
if (-not (Test-Shown $S 'music')) { $media = $null }
if (-not (Test-Shown $S 'weather')) { $weather = $null }
if (-not (Test-Shown $S 'notifications')) { $notifications = $null }
if (-not (Test-Shown $S 'tasks')) { $tasks = $null }
if (-not (Test-Shown $S 'github')) { $github = $null }
if (-not (Test-Shown $S 'streak')) { $streak = $null }
if (-not (Test-Shown $S 'world')) { $world = $null }
if (-not (Test-Shown $S 'meeting')) { $meeting = $null }
if ($system) {
    if (-not (Test-Shown $S 'system')) { $system.cpu = $null; $system.mem = $null }
    if (-not (Test-Shown $S 'battery')) { $system.battery = $null }
}

# ---------- <name>_place: where each Pills widget goes ----------

$spots = 'top-left', 'top-middle', 'top-right', 'below-clock', 'middle-left', 'middle-right', 'bottom-left', 'bottom-middle', 'bottom-right'
$place = [ordered]@{
    music = 'top-left'; weather = 'top-left'; notifications = 'top-right'; system = 'top-right'; battery = 'top-right'
    claude = 'below-clock'; codex = 'below-clock'; grok = 'below-clock'; tasks = 'bottom-left'; github = 'bottom-right'; streak = 'bottom-left'
    meeting = 'bottom-left'; world = 'top-middle'
}
foreach ($k in @($place.Keys)) {
    $v = ([string]$S["$($k)_place"]).Trim().ToLowerInvariant()
    if ($v -eq '') { continue }
    if ($spots -contains $v) { $place[$k] = $v }
    else { Write-LwLog "settings: $($k)_place '$v' is not one of $($spots -join ', ')" }
}

# ---------- write ----------

$theme = 'pills'
if ([string]$S.theme -eq 'terminal') { $theme = 'terminal' }

$state = [ordered]@{
    updated_at    = $now.ToString('yyyy-MM-ddTHH:mm:sszzz', $Inv)
    theme         = $theme
    screen        = $screen
    clock_box     = $clockBox
    draw_clock    = (Get-SettingBool $S.draw_clock $false)
    show_speech   = (Get-SettingBool $S.show_speech $true)
    music_style   = ([string]$S.music_style).Trim().ToLower()
    time          = $now.ToString('HH:mm', $Inv)
    date          = $now.ToString('dddd, MMMM d', $Inv)
    wallpaper     = $wallpaper
    llm           = $llm
    tasks         = $tasks
    notifications = $notifications
    github        = $github
    streak        = $streak
    weather       = $weather
    system        = $system
    media         = $media
    world         = $world
    meeting       = $meeting
    place         = $place
}

$json = $state | ConvertTo-Json -Depth 8
$tmp = Join-Path $OutDir 'state.json.tmp'
[IO.File]::WriteAllText($tmp, $json, $Utf8)
Move-Item -LiteralPath $tmp -Destination $prevPath -Force
