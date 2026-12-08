# M1 check: renders app/template/render.html with the sample states in Edge headless,
# saves screenshots to output/m1/, and fails if the in-page layout check reports a problem
# or a widget with null data is still shown.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$tpl = Join-Path $root 'app\template\render.html'
$out = Join-Path $root 'output\m1'
New-Item -ItemType Directory -Force $out | Out-Null

$edge = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") |
    Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $edge) { throw 'Microsoft Edge not found' }

$profileDir = Join-Path $env:TEMP 'lockwidgets-edge-check'
$base = ([Uri]$tpl).AbsoluteUri

function Invoke-Edge([string[]]$extra, [string]$url, [int]$w, [int]$h, [double]$scale) {
    $edgeArgs = @('--headless=new', '--disable-gpu', '--hide-scrollbars', "--user-data-dir=$profileDir",
        "--window-size=$w,$h", "--force-device-scale-factor=$scale", '--virtual-time-budget=4000') + $extra + @($url)
    $log = Join-Path $env:TEMP ("lockwidgets-edge-" + [guid]::NewGuid().ToString('N'))
    $p = Start-Process -FilePath $edge -ArgumentList $edgeArgs -PassThru -NoNewWindow -RedirectStandardOutput "$log.out" -RedirectStandardError "$log.err"
    if (-not $p.WaitForExit(30000)) { $p.Kill(); throw "Edge timed out on $url" }
    # Edge's helper processes can hold the redirected file for a moment after the main one exits.
    for ($i = 0; $i -lt 50; $i++) {
        try { $text = [IO.File]::ReadAllText("$log.out"); Remove-Item "$log.out", "$log.err" -ErrorAction SilentlyContinue; return $text }
        catch { Start-Sleep -Milliseconds 200 }
    }
    throw "Could not read Edge output for $url"
}

# screen size -> logical 1920 wide, scaled by the device scale factor
$sizes = @(@{ name = '1920x1080'; w = 1920; h = 1080 }, @{ name = '2560x1600'; w = 2560; h = 1600 })
$failed = 0

foreach ($size in $sizes) {
    $scale = $size.w / 1920
    $lw = 1920; $lh = [int][Math]::Round($size.h / $scale)
    foreach ($theme in 'pills', 'terminal') {
        $music = @{ pills = @('card', 'card&paused'); terminal = @('block', 'line&paused') }[$theme]
        foreach ($sample in @('sample', 'nulls') + ($music | ForEach-Object { "sample&music=$_" })) {
            $url = "$base`?state=state.$sample.js&theme=$theme&screen=$($size.name)&check"
            if ($sample -like 'sample&*') { $url = "$base`?state=state.sample.js&music=$($sample.Substring(13))&theme=$theme&screen=$($size.name)&check"; $sample = 'music-' + ($sample.Substring(13) -replace '&', '-') }
            $png = Join-Path $out "$theme-$sample-$($size.name).png"
            if (Test-Path $png) { Remove-Item $png }
            Invoke-Edge @("--screenshot=$png") $url $lw $lh $scale | Out-Null
            $dom = Invoke-Edge @('--dump-dom') $url $lw $lh $scale
            $m = [regex]::Match($dom, '<pre id="check"[^>]*>(.*?)</pre>', 'Singleline')
            if (-not $m.Success) { Write-Host "FAIL $theme/$sample/$($size.name): no check report"; $failed++; continue }
            $report = [Net.WebUtility]::HtmlDecode($m.Groups[1].Value) | ConvertFrom-Json
            $problems = @($report.problems)
            if ($sample -eq 'nulls') {
                $shown = @($report.widgets) -join ','
                foreach ($hidden in 'media', 'weather', 'notifications', 'battery', 'github', 'tasks', 'meeting', 'focus', 'streak', 'spend', 'world', 'llm-codex', 'pet-speech') {
                    if (",$shown," -like "*,$hidden,*") { $problems += "$hidden shown with null data" }
                }
            }
            $img = Get-Item $png -ErrorAction SilentlyContinue
            if (-not $img -or $img.Length -lt 50KB) { $problems += 'screenshot missing or under 50 KB' }
            else {
                Add-Type -AssemblyName System.Drawing
                $bmp = [Drawing.Image]::FromFile($png); $dim = "$($bmp.Width)x$($bmp.Height)"; $bmp.Dispose()
                if ($dim -ne $size.name) { $problems += "screenshot is $dim, expected $($size.name)" }
            }
            if ($problems.Count) { $failed++; Write-Host "FAIL $theme/$sample/$($size.name): $($problems -join '; ')" }
            else { Write-Host "ok   $theme/$sample/$($size.name)  [$(@($report.widgets) -join ' ')]" }
        }
    }
}
if ($failed) { Write-Host "$failed check(s) failed"; exit 1 }
Write-Host "All M1 checks passed. Screenshots in $out"
