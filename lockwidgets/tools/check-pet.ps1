# M3 check: pet.ps1 rules and zones.
# - ten runs in a row use at least 4 zones and 3 states, per theme, and every render passes the layout check
# - codex_weekly = 92 gives react with speech; quiet hours always give sleep
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$app = Join-Path $root 'app'
$tpl = ([Uri](Join-Path $app 'template\render.html')).AbsoluteUri
$work = Join-Path $env:TEMP ('lockwidgets-m3-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force $work | Out-Null
$edge = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
$failed = 0

function Test-That([string]$name, [bool]$ok, [string]$detail) {
    if ($ok) { Write-Host "ok   $name" } else { Write-Host "FAIL $name  $detail"; $script:failed++ }
}

function Invoke-Ps([string]$script, [string[]]$a) {
    $out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $app $script) @a 2>&1
    if ($LASTEXITCODE -ne 0) { throw "$script failed: $($out | Out-String)" }
}

# Fresh state.json from collect.ps1 with the given settings
function New-Case([string]$name, [string]$settings) {
    $dir = Join-Path $work $name
    New-Item -ItemType Directory -Force $dir | Out-Null
    [IO.File]::WriteAllText("$dir\settings.txt", $settings)
    Invoke-Ps 'collect.ps1' @('-Root', $root, '-SettingsPath', "$dir\settings.txt", '-OutDir', $dir, '-CodexDir', "$dir\none", '-ClaudeUsagePath', "$dir\claude_usage.json", '-LogPath', "$dir\update.log")
    return $dir
}

function Invoke-Pet([string]$dir, [string]$now, [int]$seed) {
    Invoke-Ps 'pet.ps1' @('-Root', $root, '-SettingsPath', "$dir\settings.txt", '-OutDir', $dir, '-Now', $now, '-Seed', $seed)
    return ([IO.File]::ReadAllText("$dir\state.json") | ConvertFrom-Json)
}

# Renders state.json through the template and returns the layout check's problems
function Get-LayoutProblems([string]$dir) {
    $json = [IO.File]::ReadAllText("$dir\state.json")
    [IO.File]::WriteAllText("$dir\state.js", "window.STATE = $json;", (New-Object Text.UTF8Encoding $false))
    $url = "$tpl`?state=$(([Uri]"$dir\state.js").AbsoluteUri)&check"
    $log = "$dir\edge-$([guid]::NewGuid().ToString('N'))"
    $p = Start-Process $edge -ArgumentList @('--headless=new', '--disable-gpu', "--user-data-dir=$work\edge", '--window-size=1920,1080', '--virtual-time-budget=4000', '--dump-dom', $url) -PassThru -NoNewWindow -RedirectStandardOutput "$log.out" -RedirectStandardError "$log.err"
    if (-not $p.WaitForExit(30000)) { $p.Kill(); return @('edge timed out') }
    for ($i = 0; $i -lt 50; $i++) { try { $dom = [IO.File]::ReadAllText("$log.out"); break } catch { Start-Sleep -Milliseconds 200 } }
    $m = [regex]::Match($dom, '<pre id="check"[^>]*>(.*?)</pre>', 'Singleline')
    if (-not $m.Success) { return @('no check report') }
    return @(([Net.WebUtility]::HtmlDecode($m.Groups[1].Value) | ConvertFrom-Json).problems)
}

# notif_threshold: this PC's real unread notifications must not pick the pet's state (5+ unread = always sit)
$calm = "claude_session = 40`nclaude_weekly = 30`ncodex_session = 20`ncodex_weekly = 30`ngrok_day = 10`ngrok_month = 10`nweather_lat =`nnotif_threshold = 100000`n"

# 1. Ten runs in a row, each theme
foreach ($theme in 'pills', 'terminal') {
    $dir = New-Case "ten-$theme" ($calm + "theme = $theme`n")
    $zones = @{}; $states = @{}; $bad = @()
    for ($run = 1; $run -le 10; $run++) {
        $st = Invoke-Pet $dir '2026-12-08T14:00:00' (100 + $run)
        $zones[$st.pet.zone] = 1; $states[$st.pet.state] = 1
        $probs = Get-LayoutProblems $dir
        if ($probs.Count) { $bad += "run $run ($($st.pet.zone)/$($st.pet.state)): $($probs -join ', ')" }
    }
    Test-That "$theme`: 10 runs use >= 4 zones ($(@($zones.Keys) -join ' '))" ($zones.Count -ge 4) ''
    Test-That "$theme`: 10 runs use >= 3 states ($(@($states.Keys) -join ' '))" ($states.Count -ge 3) ''
    Test-That "$theme`: no run overlaps clock_box or a widget" ($bad.Count -eq 0) ($bad -join ' | ')
}

# 2. codex_weekly = 92 -> react with speech, and the render still fits
foreach ($theme in 'pills', 'terminal') {
    $dir = New-Case "react-$theme" ("codex_session = 20`ncodex_weekly = 92`nclaude_session = 10`nclaude_weekly = 10`nweather_lat =`ntheme = $theme`n")
    $st = Invoke-Pet $dir '2026-12-08T14:00:00' 7
    Test-That "$theme`: codex_weekly 92 gives react + speech" ($st.pet.state -eq 'react' -and $st.pet.mark -eq '!' -and $st.pet.speech -eq 'Codex weekly is at 92%') ($st.pet | Select-Object state, mark, speech | ConvertTo-Json -Compress)
    $probs = Get-LayoutProblems $dir
    Test-That "$theme`: react render has no overlaps" ($probs.Count -eq 0) ($probs -join ', ')
}

# 3. Quiet hours: always sleep, including a window that wraps past midnight
$dir = New-Case 'quiet' $calm
$times = '2026-12-08T00:30:00', '2026-12-08T03:00:00', '2026-12-08T06:59:00'
$sleeps = @($times | ForEach-Object { $i = 0 } { $i++; (Invoke-Pet $dir $_ $i).pet.state })
Test-That "quiet 00:30-07:00: sleep at 00:30, 03:00, 06:59 ($($sleeps -join ' '))" (@($sleeps | Where-Object { $_ -ne 'sleep' }).Count -eq 0) ''
$awake = (Invoke-Pet $dir '2026-12-08T07:00:00' 3).pet.state
Test-That "quiet ends at 07:00 ($awake)" ($awake -ne 'sleep') ''
$dir = New-Case 'quiet-wrap' ($calm + "quiet_start = 22:00`nquiet_end = 06:00`n")
$wrap = @('2026-12-08T23:30:00', '2026-12-09T05:00:00' | ForEach-Object { (Invoke-Pet $dir $_ 5).pet.state })
Test-That "quiet 22:00-06:00 wraps midnight ($($wrap -join ' '))" (@($wrap | Where-Object { $_ -ne 'sleep' }).Count -eq 0) ''

# 4. 600 px walking limit between runs; a longer move only after 2+ runs in the same zone
$dir = New-Case 'walk' $calm
$last = $null; $jumps = @(); $stay = 0
for ($run = 1; $run -le 20; $run++) {
    $p = (Invoke-Pet $dir '2026-12-08T14:00:00' (200 + $run)).pet
    if ($last) {
        $d = [Math]::Sqrt([Math]::Pow(($p.x_pct - $last.x_pct) * 19.2, 2) + [Math]::Pow(($p.y_pct - $last.y_pct) * 10.8, 2))
        if ($d -gt 600 -and $stay -lt 2) { $jumps += "run $run moved $([int]$d) px after $stay run(s) in $($last.zone)" }
        if ($p.zone -eq $last.zone) { $stay++ } else { $stay = 1 }
    } else { $stay = 1 }
    $last = $p
}
Test-That 'moves at most 600 px, except after 2+ runs in one zone' ($jumps.Count -eq 0) ($jumps -join ' | ')

# 5. show without pet: no pet block
$dir = New-Case 'no-pet' ($calm + "show = claude`n")
$st = Invoke-Pet $dir '2026-12-08T14:00:00' 1
Test-That 'show = claude: no pet drawn' ($null -eq $st.pet) ''
$dir = New-Case 'with-pet' ($calm + "show = claude, pet`n")
$st = Invoke-Pet $dir '2026-12-08T14:00:00' 1
$probs = Get-LayoutProblems $dir
Test-That 'show = claude, pet: pet drawn, no overlaps' ($st.pet -and $probs.Count -eq 0) ($probs -join ', ')

# 6. Widgets moved to other spots: the pet still never overlaps them, and avoids the edge they use
foreach ($case in @(
        @{ name = 'moved-right'; s = "show = claude, codex, github, tasks, pet`nclaude_place = middle-right`ncodex_place = middle-right`ngithub_place = top-right`ntasks_place = below-clock`n" },
        @{ name = 'moved-left'; s = "claude_place = middle-left`ngithub_place = bottom-left`nsystem_place = below-clock`nweather_place = top-right`n" })) {
    $dir = New-Case $case.name ($calm + $case.s)
    $bad = @(); $edges = @()
    for ($run = 1; $run -le 10; $run++) {
        $st = Invoke-Pet $dir '2026-12-08T14:00:00' (300 + $run)
        if ($st.pet.zone -like '*_edge' -and $st.pet.zone -ne 'bottom_edge') { $edges += $st.pet.zone }
        $probs = Get-LayoutProblems $dir
        if ($probs.Count) { $bad += "run $run ($($st.pet.zone)): $($probs -join ', ')" }
    }
    $usedSide = 'right_edge'; if ($case.name -eq 'moved-left') { $usedSide = 'left_edge' }
    Test-That "$($case.name): 10 runs, no overlaps" ($bad.Count -eq 0) ($bad -join ' | ')
    Test-That "$($case.name): pet never climbs the $usedSide where widgets sit" ($edges -notcontains $usedSide) ($edges -join ',')
}

Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue
if ($failed) { Write-Host "$failed check(s) failed"; exit 1 }
Write-Host 'All M3 checks passed.'
