# Step 3 of update.ps1: pet behavior engine v1 (Codex may replace this file; keep the interface).
# In:  output/state.json, settings.txt, pets/<id>/<id>.json, output/pet_state.json (last run)
# Out: a "pet" block added to output/state.json, and a new output/pet_state.json
# PowerShell 5.1 compatible.
param(
    [string]$Root = (Split-Path -Parent $PSScriptRoot),
    [string]$SettingsPath = '',
    [string]$OutDir = '',
    [string]$Now = '',          # for tests: a time like 03:00 or a full date; default is the clock
    [int]$Seed = -1             # for tests: fixed randomness
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'settings.ps1')
if (-not $SettingsPath) { $SettingsPath = Join-Path $Root 'settings.txt' }
if (-not $OutDir) { $OutDir = Join-Path $Root 'output' }
$Inv = [Globalization.CultureInfo]::InvariantCulture
$Utf8 = New-Object Text.UTF8Encoding $false

$S = Read-Settings $SettingsPath
$statePath = Join-Path $OutDir 'state.json'
$state = [IO.File]::ReadAllText($statePath) | ConvertFrom-Json

if (-not (Test-Shown $S 'pet')) {
    # show = ... without pet: drop any pet block and leave pet_state.json as it was
    $state.PSObject.Properties.Remove('pet')
    [IO.File]::WriteAllText($statePath, ($state | ConvertTo-Json -Depth 10), $Utf8)
    return
}

$petId = ([string]$S.pet).Trim(); if ($petId -eq '') { $petId = 'nyx' }
$petDir = Join-Path $Root "pets\$petId"
$cfgText = [IO.File]::ReadAllText((Join-Path $petDir "$petId.json"))
$cfg = $cfgText | ConvertFrom-Json

$clock = Get-Date
if ($Now -ne '') { $clock = [datetime]::Parse($Now, $Inv) }
$rng = New-Object Random
if ($Seed -ge 0) { $rng = New-Object Random $Seed }

$prev = $null
$prevPath = Join-Path $OutDir 'pet_state.json'
if (Test-Path $prevPath) { try { $prev = [IO.File]::ReadAllText($prevPath) | ConvertFrom-Json } catch { $prev = $null } }

# ---------- geometry (logical px; the template renders 1920 wide) ----------

$W = 1920.0
$H = 1080.0
if ($state.screen -and $state.screen.w -gt 0) { $H = [Math]::Round($W * $state.screen.h / $state.screen.w) }
$scale = [int](Get-SettingNumber $S.pet_scale 3); if ($scale -lt 1 -or $scale -gt 6) { $scale = 3 }
$fw = $cfg.frame_size[0] * $scale; $fh = $cfg.frame_size[1] * $scale
$cb = @($state.clock_box | ForEach-Object { [double]$_ })
$cbL = $cb[0] * $W / 100; $cbT = $cb[1] * $H / 100; $cbR = $cb[2] * $W / 100; $cbB = $cb[3] * $H / 100
$theme = [string]$state.theme
$llmCount = @($state.llm | Where-Object { $_ }).Count

# Pills: which widgets are drawn and in which spot (<name>_place), so zones stay clear of them
$spotDefaults = @{ music = 'top-left'; weather = 'top-left'; notifications = 'top-right'; system = 'top-right'; battery = 'top-right'
    claude = 'below-clock'; codex = 'below-clock'; grok = 'below-clock'; tasks = 'bottom-left'; github = 'bottom-right' }
$shown = @($state.llm | Where-Object { $_ } | ForEach-Object { [string]$_.id })
if ($state.media) { $shown += 'music' }
if ($state.weather) { $shown += 'weather' }
if ($state.notifications) { $shown += 'notifications' }
if ($state.system -and ($null -ne $state.system.cpu -or $null -ne $state.system.mem)) { $shown += 'system' }
if ($state.system -and $null -ne $state.system.battery) { $shown += 'battery' }
if ($state.tasks) { $shown += 'tasks' }
if ($state.github) { $shown += 'github' }
$spotUsed = @{}
foreach ($k in $shown) {
    $spot = $spotDefaults[$k]
    if ($state.place -and $state.place.$k) { $spot = [string]$state.place.$k }
    if ($spot) { $spotUsed[$spot] = 1 + [int]$spotUsed[$spot] }
}
$belowCount = [int]$spotUsed['below-clock']
# Keep in sync with render.html: Pills LLM row top and pill height; Terminal right column left edge and top
$llmTop = [Math]::Max(0.37 * $H, $cbB + 16); $llmBottom = $llmTop + 38
$termColLeft = $W - 80 - 780; $termColBottom = $cbB + 20 + 460

# A zone is a list of anchor rectangles (logical px) where the feet may land.
function New-Rect($x1, $x2, $y1, $y2) { return @{ x1 = [double]$x1; x2 = [double]$x2; y1 = [double]$y1; y2 = [double]$y2 } }
$half = $fw / 2
$zones = @{}
$zones.bottom_edge = @(New-Rect (0.30 * $W) (0.70 * $W) (0.96 * $H) (0.96 * $H))
# 2 px gaps keep the pet's box clear of what it stands on after % rounding
if ($cbT - 1 -ge $fh) { $zones.clock_top = @(New-Rect ($cbL + $half) ($cbR - $half) ($cbT - 1) ($cbT - 1)) }   # 1 px: at 1080p the box top is only 97 px down
# under_date: hanging below clock_box. In Pills the LLM row sits there, so only without it.
$hangY = $cbB + $fh + 2
if ($theme -eq 'terminal') { $zones.under_date = @(New-Rect ($cbL + $half) ([Math]::Min($cbR, $termColLeft) - $half - 8) $hangY $hangY) }
elseif ($belowCount -eq 0) { $zones.under_date = @(New-Rect ($cbL + $half) ($cbR - $half) $hangY $hangY) }
# llm_row: on top of the outer LLM pills, outside clock_box's columns (needs all three pills to be wide enough)
if ($theme -ne 'terminal' -and $belowCount -ge 3) {
    $rowHalf = 500
    $sitY = $llmTop - 2; $hangRowY = $llmBottom + $fh + 2
    $zones.llm_row = @((New-Rect ($W / 2 - $rowHalf + $half) ($cbL - $half - 4) $sitY $sitY), (New-Rect ($cbR + $half + 4) ($W / 2 + $rowHalf - $half) $sitY $sitY))
    $zones.llm_row_hang = @((New-Rect ($W / 2 - $rowHalf + $half) ($cbL - $half - 4) $hangRowY $hangRowY), (New-Rect ($cbR + $half + 4) ($W / 2 + $rowHalf - $half) $hangRowY $hangRowY))
}
# Terminal llm_row: sitting on the first LLM row, right of clock_box (the row is right-aligned, ~380 px wide)
if ($theme -eq 'terminal' -and $llmCount -ge 1) {
    $sitY = $cbB + 20 - 2
    $zones.llm_row = @(New-Rect ([Math]::Max($cbR + 4, $W - 80 - 380) + $half) ($W - 80 - $half) $sitY $sitY)
}
if ($theme -eq 'terminal' -or -not $spotUsed['middle-left']) { $zones.left_edge = @(New-Rect $half $half (0.40 * $H) (0.65 * $H)) }
if (($theme -ne 'terminal' -and -not $spotUsed['middle-right']) -or ($theme -eq 'terminal' -and $termColBottom -lt 0.40 * $H - $fh)) { $zones.right_edge = @(New-Rect ($W - $half) ($W - $half) (0.40 * $H) (0.65 * $H)) }

# Which zones each state may use, best first. Rule-driven states stay on the bottom edge, where marks and speech fit.
$stateZones = @{
    sleep = @('bottom_edge', 'under_date'); react = @('bottom_edge'); happy = @('bottom_edge')
    idle = @('bottom_edge', 'clock_top', 'llm_row'); sit = @('bottom_edge', 'clock_top', 'llm_row')
    walk = @('bottom_edge', 'left_edge', 'right_edge'); hang = @('under_date', 'llm_row_hang'); special = @('bottom_edge', 'clock_top')
}

# ---------- rules (first match wins) ----------

function Test-Quiet([datetime]$t, [string]$from, [string]$to) {
    $a = [TimeSpan]::Zero; $b = [TimeSpan]::Zero
    if (-not [TimeSpan]::TryParse($from, [ref]$a)) { $a = [TimeSpan]'00:30' }
    if (-not [TimeSpan]::TryParse($to, [ref]$b)) { $b = [TimeSpan]'07:00' }
    $n = $t.TimeOfDay
    if ($a -le $b) { return ($n -ge $a -and $n -lt $b) }
    return ($n -ge $a -or $n -lt $b)   # wraps past midnight
}

$labels = @{ '5h' = '5h'; 'wk' = 'weekly'; 'day' = 'daily'; 'mo' = 'monthly' }
$top = $null
foreach ($p in @($state.llm | Where-Object { $_ })) {
    foreach ($m in @($p.a, $p.b)) {
        if ($m -and $null -ne $m.pct -and (-not $top -or $m.pct -gt $top.pct)) {
            $l = [string]$m.label; if ($labels.ContainsKey($l)) { $l = $labels[$l] }
            $top = @{ pct = [int]$m.pct; text = "$($p.name) $l is at $($m.pct)%" }
        }
    }
}

$pick = $null; $mark = $null; $speech = $null; $facing = $null; $isRandom = $false
$threshold = Get-SettingNumber $S.notif_threshold 5
if (Test-Quiet $clock $S.quiet_start $S.quiet_end) { $pick = 'sleep'; $mark = 'z z' }
elseif ($top -and $top.pct -ge 90) { $pick = 'react'; $mark = '!'; $speech = $top.text }
elseif ($top -and $top.pct -ge 75) { $pick = 'react'; $mark = '!' }
elseif ($state.tasks -and $state.tasks.completed_since_last -gt 0) { $pick = 'happy'; $mark = 'heart' }
elseif ($state.notifications -and $state.notifications.unread -ge $threshold) { $pick = 'sit'; $facing = 'right' }  # notifications pill is top right
else { $isRandom = $true }
if (-not (Get-SettingBool $S.show_speech $true)) { $speech = $null }

# ---------- placement ----------

$prevX = $null; $prevY = $null
if ($prev -and $null -ne $prev.x_pct) { $prevX = $prev.x_pct * $W / 100; $prevY = $prev.y_pct * $H / 100 }
$stay = 0; $prevZone = $null; $recent = @()
if ($prev) {
    $prevZone = [string]$prev.zone
    if ($null -ne $prev.stay) { $stay = [int]$prev.stay }
    if ($prev.recent) { $recent = @($prev.recent) }
}

# Candidate points from every zone the given states may use, with their distance from the last spot.
function Get-Candidates([string[]]$states) {
    $list = @()
    foreach ($st in $states) {
        foreach ($z in $stateZones[$st]) {
            if (-not $zones.ContainsKey($z)) { continue }
            foreach ($r in $zones[$z]) {
                if ($r.x2 -lt $r.x1) { continue }
                for ($i = 0; $i -lt 6; $i++) {
                    $x = $r.x1 + $rng.NextDouble() * ($r.x2 - $r.x1); $y = $r.y1 + $rng.NextDouble() * ($r.y2 - $r.y1)
                    $d = 0; if ($null -ne $prevX) { $d = [Math]::Sqrt([Math]::Pow($x - $prevX, 2) + [Math]::Pow($y - $prevY, 2)) }
                    $list += @{ zone = $z; st = $st; x = $x; y = $y; d = $d }
                }
            }
        }
    }
    return , $list
}

# Rule-driven states place that state. Random behavior picks the zone first, then a pose that fits it,
# weighted by personality, so every zone stays reachable.
$weights = @{ idle = 30; walk = 25; sit = 20; hang = 15; special = 10 }
if ($isRandom) { $cands = Get-Candidates @($weights.Keys) } else { $cands = Get-Candidates @($pick) }
if ($cands.Count -eq 0) {
    # every zone for this state is unavailable on this layout: the bottom edge always exists
    $r = $zones.bottom_edge[0]
    $st = $pick; if ($isRandom) { $st = 'idle' }
    $cands = @(@{ zone = 'bottom_edge'; st = $st; x = $r.x1 + $rng.NextDouble() * ($r.x2 - $r.x1); y = $r.y1; d = 0 })
}

# Moves stay within 600 px so it looks like it walked. The clock and LLM zones are further than that
# from the bottom edge, so after 2 runs (20+ minutes) in one zone it may wander to any other zone.
$near = @($cands | Where-Object { $_.d -le 600 })
if ($stay -ge 2) {
    $away = @($cands | Where-Object { $_.zone -ne $prevZone })
    if ($away.Count) { $near = $away }
}
if ($near.Count -eq 0) { $near = @($cands | Sort-Object { $_.d } | Select-Object -First 1) }

# Curious: prefer a zone it has not visited in its last 3 runs
$zoneNames = @($near | ForEach-Object { $_.zone } | Select-Object -Unique)
$fresh = @($zoneNames | Where-Object { $_ -notin $recent })
if ($fresh.Count) { $zoneNames = $fresh }
$zoneName = $zoneNames[$rng.Next($zoneNames.Count)]
$inZone = @($near | Where-Object { $_.zone -eq $zoneName })

if ($isRandom) {
    $poses = @($inZone | ForEach-Object { $_.st } | Select-Object -Unique)
    $total = 0; foreach ($k in $poses) { $total += $weights[$k] }
    $roll = $rng.Next($total); $sum = 0
    foreach ($k in $poses) { $sum += $weights[$k]; if ($roll -lt $sum) { $pick = $k; break } }
    $inZone = @($inZone | Where-Object { $_.st -eq $pick })
}
$spot = $inZone[$rng.Next($inZone.Count)]

$sprState = $pick
if ($zoneName -in 'left_edge', 'right_edge') { $sprState = 'climb' }
if ($zoneName -eq 'left_edge') { $facing = 'left' }
if ($zoneName -eq 'right_edge') { $facing = 'right' }
if (-not $facing) {
    if ($pick -eq 'walk' -and $null -ne $prevX -and [Math]::Abs($spot.x - $prevX) -gt 1) { if ($spot.x -lt $prevX) { $facing = 'left' } else { $facing = 'right' } }
    elseif ($rng.Next(2) -eq 0) { $facing = 'left' } else { $facing = 'right' }
}

$frame = 0
if ($cfg.lockscreen_pose -and $null -ne $cfg.lockscreen_pose.$sprState) { $frame = [int]$cfg.lockscreen_pose.$sprState }

# ---------- adaptive outline from the wallpaper under the pet ----------

$outline = '#FFFFFF'
try {
    if ($state.wallpaper) {
        Add-Type -AssemblyName System.Drawing
        $img = [Drawing.Bitmap]::FromFile(([Uri]$state.wallpaper).LocalPath)
        try {
            # object-fit: cover
            $k = [Math]::Max($W / $img.Width, $H / $img.Height)
            $ox = ($img.Width * $k - $W) / 2; $oy = ($img.Height * $k - $H) / 2
            $sum = 0.0; $n = 0
            for ($i = 0; $i -lt 8; $i++) { for ($j = 0; $j -lt 8; $j++) {
                $px = ($spot.x - $half + $fw * ($i + 0.5) / 8 + $ox) / $k; $py = ($spot.y - $fh + $fh * ($j + 0.5) / 8 + $oy) / $k
                $px = [Math]::Min($img.Width - 1, [Math]::Max(0, [int]$px)); $py = [Math]::Min($img.Height - 1, [Math]::Max(0, [int]$py))
                $c = $img.GetPixel($px, $py); $sum += (0.2126 * $c.R + 0.7152 * $c.G + 0.0722 * $c.B) / 255; $n++
            } }
            $lum = $sum / $n
            if ($theme -eq 'terminal') { $lum *= 0.32 }   # terminal dims the wallpaper
            if ($lum -ge 0.55) { $outline = '#17171C' }
        } finally { $img.Dispose() }
    }
} catch { }

# ---------- write ----------

$xPct = [Math]::Round(100 * $spot.x / $W, 2); $yPct = [Math]::Round(100 * $spot.y / $H, 2)
$cfgObj = $cfgText | ConvertFrom-Json
$sprite = ([Uri](Join-Path $petDir $cfg.states.$sprState.file)).AbsoluteUri
$pet = [ordered]@{
    id = $petId; state = $sprState; frame = $frame; x_pct = $xPct; y_pct = $yPct; facing = $facing
    scale = $scale; mark = $mark; speech = $speech; outline = $outline; zone = $zoneName
    sprite = $sprite; config = $cfgObj
}
$state | Add-Member -NotePropertyName pet -NotePropertyValue $pet -Force
$tmp = "$statePath.tmp"
[IO.File]::WriteAllText($tmp, ($state | ConvertTo-Json -Depth 10), $Utf8)
Move-Item -LiteralPath $tmp -Destination $statePath -Force

$newStay = 1; if ($zoneName -eq $prevZone) { $newStay = $stay + 1 }
$recent = @(@($recent | Where-Object { $_ -ne $zoneName }) + $zoneName | Select-Object -Last 3)
$ps = [ordered]@{ x_pct = $xPct; y_pct = $yPct; zone = $zoneName; stay = $newStay; recent = $recent; state = $sprState; at = $clock.ToString('yyyy-MM-ddTHH:mm:ss', $Inv) }
[IO.File]::WriteAllText($prevPath, ($ps | ConvertTo-Json), $Utf8)
