# M4 check: render.ps1 makes a PNG of the right size for each screen setting, the pixel art stays sharp,
# and old PNGs are pruned to 3.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$root = Split-Path -Parent $PSScriptRoot
$app = Join-Path $root 'app'
$work = Join-Path $env:TEMP ('lockwidgets-m4-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force $work | Out-Null
$failed = 0

function Test-That([string]$name, [bool]$ok, [string]$detail) {
    if ($ok) { Write-Host "ok   $name" } else { Write-Host "FAIL $name  $detail"; $script:failed++ }
}
function Invoke-Step([string]$script, [string[]]$a) {
    $out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $app $script) @a 2>&1
    if ($LASTEXITCODE -ne 0) { throw "$script failed: $($out | Out-String)" }
    return ($out | Select-Object -Last 1 | Out-String).Trim()
}
function New-State([string]$name, [string]$settings) {
    $dir = Join-Path $work $name
    New-Item -ItemType Directory -Force $dir | Out-Null
    [IO.File]::WriteAllText("$dir\settings.txt", $settings)
    Invoke-Step 'collect.ps1' @('-Root', $root, '-SettingsPath', "$dir\settings.txt", '-OutDir', $dir, '-CodexDir', "$dir\none", '-ClaudeUsagePath', "$dir\claude_usage.json", '-LogPath', "$dir\update.log") | Out-Null
    Invoke-Step 'pet.ps1' @('-Root', $root, '-SettingsPath', "$dir\settings.txt", '-OutDir', $dir, '-Now', '2026-12-08T14:00:00', '-Seed', '1') | Out-Null
    return $dir
}

# 1. Size follows the screen setting
foreach ($size in '1920x1080', '2560x1440', '2560x1600', '1366x768') {
    $dir = New-State "size-$size" "screen = $size`nclaude_session = 40`nclaude_weekly = 30`nweather_lat =`n"
    $png = Invoke-Step 'render.ps1' @('-Root', $root, '-OutDir', $dir)
    $img = [Drawing.Image]::FromFile($png); $dim = "$($img.Width)x$($img.Height)"; $img.Dispose()
    Test-That "screen = $size gives a $size PNG ($dim, $([int]((Get-Item $png).Length / 1KB)) KB)" ($dim -eq $size) ''
}

# 2. Pixel art stays sharp: render with and without the pet; the pixels it changes use only a few exact
#    colors (palette + outline). Smoothing would blend sprite and wallpaper into dozens of in-between colors.
foreach ($size in '1920x1080', '2560x1440') {
    $dir = New-State "sharp-$size" "screen = $size`nclaude_session =`nclaude_weekly =`ncodex_session =`ncodex_weekly =`nweather_lat =`n"
    $st = [IO.File]::ReadAllText("$dir\state.json") | ConvertFrom-Json
    $st.pet.state = 'idle'; $st.pet.frame = 0; $st.pet.x_pct = 50; $st.pet.y_pct = 96; $st.pet.mark = $null; $st.pet.speech = $null
    $st.pet.sprite = ([Uri](Join-Path $root 'pets\nyx\nyx_idle.png')).AbsoluteUri
    [IO.File]::WriteAllText("$dir\state.json", ($st | ConvertTo-Json -Depth 10))
    $withPet = Invoke-Step 'render.ps1' @('-Root', $root, '-OutDir', $dir)
    $st.pet = $null
    [IO.File]::WriteAllText("$dir\state.json", ($st | ConvertTo-Json -Depth 10))
    $noPet = Invoke-Step 'render.ps1' @('-Root', $root, '-OutDir', $dir)
    $a = New-Object Drawing.Bitmap $withPet; $b = New-Object Drawing.Bitmap $noPet
    $k = $a.Width / 1920.0; $s = 3 * $k
    $x0 = [int](960 * $k - 16.5 * $s); $y0 = [int]($a.Height * 0.96 - 32 * $s)
    $colors = @{}; $changed = 0
    for ($x = [Math]::Max(0, $x0 - 8); $x -lt [Math]::Min($a.Width, $x0 + 32 * $s + 8); $x++) {
        for ($y = [Math]::Max(0, $y0 - 8); $y -lt [Math]::Min($a.Height, $y0 + 32 * $s + 8); $y++) {
            $ca = $a.GetPixel($x, $y)
            if ($ca.ToArgb() -ne $b.GetPixel($x, $y).ToArgb()) { $colors[$ca.ToArgb()] = 1; $changed++ }
        }
    }
    $a.Dispose(); $b.Dispose()
    Test-That "pet stays sharp at $size ($($colors.Count) colors across $changed changed pixels)" ($changed -gt 1000 -and $colors.Count -le 10) ''
}

# 3. Old PNGs pruned to 3
$dir = New-State 'prune' "claude_session = 40`nweather_lat =`n"
1..5 | ForEach-Object { Invoke-Step 'render.ps1' @('-Root', $root, '-OutDir', $dir) | Out-Null }
$left = @(Get-ChildItem $dir -Filter 'lock_*.png').Count
Test-That "5 renders leave 3 PNGs ($left)" ($left -eq 3) ''

Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue
if ($failed) { Write-Host "$failed check(s) failed"; exit 1 }
Write-Host 'All M4 checks passed.'
