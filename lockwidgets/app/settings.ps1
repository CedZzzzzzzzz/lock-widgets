# Reads settings.txt ("name = value", # starts a note) into a hashtable.
# Unknown names are kept; missing names get the default below. Never throws on bad lines.

$script:SettingDefaults = [ordered]@{
    show = 'all'; theme = 'pills'; refresh_minutes = '10'; wallpaper = 'wallpaper.jpg'; screen = 'auto'; scale = 'auto'
    clock_box = '38,9,62,29'; draw_clock = 'no'; set_method = 'winrt'
    pet = 'nyx'; pet_scale = '3'; quiet_start = '00:30'; quiet_end = '07:00'; show_speech = 'yes'; notif_threshold = '5'; music_style = 'pill'; desktop = 'yes'; desktop_pet = 'yes'; lock_live = 'off'; widget_size = 'auto'
    claude_session = 'auto'; claude_weekly = 'auto'; codex_session = 'auto'; codex_weekly = 'auto'; grok_day = ''; grok_month = ''
    github_token = ''; github_user = ''; github_repo = ''; extra_notifications = '0'
    # apps whose notifications count (names as Windows shows them), or all
    ollama_model = 'qwen2.5-coder:1.5b'   # local Ollama model for the notification summary; blank = off
    notif_apps = 'Discord, Slack, Google Chrome, Microsoft Edge, Gmail, Facebook, Messenger, WhatsApp, Telegram, Outlook, Mail, Microsoft Teams, GitHub'
    weather_lat = '14.5995'; weather_lon = '120.9842'; home_clock = ''; world_clocks = ''; weather_city = ''
    home_theme = ''; home_show = ''
}

# Starts Windows PowerShell with no console window at all. Start-Process -WindowStyle Hidden is not enough:
# when Windows Terminal is the default console, it shows an empty terminal on the taskbar.
function Start-LwHidden([string[]]$ArgumentList) {
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $psi.Arguments = $ArgumentList -join ' '
    $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    [Diagnostics.Process]::Start($psi)
}

# Secrets (Todoist token, calendar address): encrypted with Windows DPAPI, readable only by this Windows account
function Protect-LwSecret([string]$path, [string]$text) {
    $enc = ConvertFrom-SecureString (ConvertTo-SecureString $text -AsPlainText -Force)
    [IO.File]::WriteAllText($path, $enc, (New-Object Text.UTF8Encoding $false))
}
function Unprotect-LwSecret([string]$path) {
    $sec = ConvertTo-SecureString ([IO.File]::ReadAllText($path)).Trim()
    $b = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
    try { [Runtime.InteropServices.Marshal]::PtrToStringBSTR($b) } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($b) }
}

# Home screen (desktop widgets) spots when <widget>_home_place is blank: the right side, clear of desktop icons
$script:HomePlaceDefaults = @{
    claude = 'middle-right'; codex = 'middle-right'; grok = 'middle-right'; music = 'top-right'; weather = 'top-right'
    notifications = 'top-right'; system = 'top-right'; battery = 'top-right'; tasks = 'bottom-right'; github = 'bottom-right'; streak = 'bottom-right'
    meeting = 'bottom-right'; world = 'top-right'
}
# Home screen layouts the settings window offers; "whole screen" is the Home screen, Pills design (no desktop icons)
$script:HomeLayouts = [ordered]@{
    right = $script:HomePlaceDefaults
    whole = @{
        claude = 'below-clock'; codex = 'below-clock'; grok = 'below-clock'; music = 'top-left'; weather = 'top-left'
        notifications = 'bottom-right'; system = 'top-right'; battery = 'top-right'; tasks = 'bottom-left'; github = 'bottom-right'; streak = 'bottom-left'
        meeting = 'bottom-left'; world = 'top-right'
    }
}

# The settings the home screen uses: a copy where home_theme, home_show and <widget>_home_place stand in for
# theme, show and <widget>_place. Blank home_theme / home_show = the same as the lock screen.
function Get-HomeSettings($settings) {
    $h = @{}
    foreach ($k in $settings.Keys) { $h[$k] = $settings[$k] }
    if (([string]$settings.home_theme).Trim()) { $h.theme = ([string]$settings.home_theme).Trim() }
    if (([string]$settings.home_show).Trim()) { $h.show = ([string]$settings.home_show).Trim() }
    foreach ($k in $script:HomePlaceDefaults.Keys) {
        $v = ([string]$settings["$($k)_home_place"]).Trim()
        if (-not $v) { $v = $script:HomePlaceDefaults[$k] }
        $h["$($k)_place"] = $v
    }
    $h
}

function Read-Settings([string]$path) {
    $s = @{}
    foreach ($k in $script:SettingDefaults.Keys) { $s[$k] = $script:SettingDefaults[$k] }
    if (-not (Test-Path -LiteralPath $path)) { return $s }
    foreach ($line in [IO.File]::ReadAllLines($path)) {
        $t = $line.Trim()
        if ($t -eq '' -or $t.StartsWith('#')) { continue }
        $i = $t.IndexOf('=')
        if ($i -lt 1) { continue }
        $name = $t.Substring(0, $i).Trim().ToLowerInvariant()
        $value = $t.Substring($i + 1)
        # " #" after a value starts a note; a # inside a token (a colour, a token) is kept
        $m = [regex]::Match($value, '\s#')
        if ($m.Success) { $value = $value.Substring(0, $m.Index) }
        $value = $value.Trim()
        # Blank is kept (it hides data widgets); readers fall back to defaults for layout settings
        $s[$name] = $value
    }
    return $s
}

# Helpers that turn a setting into a typed value, or $null when blank or bad.
function Get-SettingPct($v) {
    if ($null -eq $v) { return $null }
    $t = ([string]$v).Trim().TrimEnd('%').Trim()
    $n = 0.0
    if (-not [double]::TryParse($t, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$n)) { return $null }
    return [int][Math]::Round([Math]::Max(0, [Math]::Min(100, $n)))
}

function Get-SettingNumber($v, $default) {
    $n = 0.0
    if ($null -ne $v -and [double]::TryParse(([string]$v).Trim(), [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$n)) { return $n }
    return $default
}

# show = all, or a comma list of: claude codex grok music weather notifications system battery tasks github streak world pet
function Test-Shown($settings, [string]$name) {
    $list = ([string]$settings.show).ToLowerInvariant() -split '[,\s]+' | Where-Object { $_ }
    if (-not $list -or $list -contains 'all') { return $true }
    return $list -contains $name
}

function Get-SettingBool($v, [bool]$default) {
    $t = ([string]$v).Trim().ToLowerInvariant()
    if ($t -in 'yes', 'true', 'on', '1') { return $true }
    if ($t -in 'no', 'false', 'off', '0') { return $false }
    return $default
}

# GitHub contribution streak from calendar days (date yyyy-MM-dd, contributionCount), oldest first.
# Today with no contributions yet does not break the streak. week = 7 opacities (oldest first) for the pill.
function Get-StreakFromDays($days, [string]$today) {
    $days = @($days | Where-Object { [string]$_.date -le $today })
    if (-not $days.Count) { return $null }
    $i = $days.Count - 1
    if ([string]$days[$i].date -eq $today -and [int]$days[$i].contributionCount -eq 0) { $i-- }
    $n = 0
    while ($i -ge 0 -and [int]$days[$i].contributionCount -gt 0) { $n++; $i-- }
    if ($n -eq 0) { return $null }
    $last = @($days | Select-Object -Last 7)
    $max = ($last | Measure-Object -Property contributionCount -Maximum).Maximum
    if ($max -lt 1) { $max = 1 }
    $week = @($last | ForEach-Object { $c = [int]$_.contributionCount; if ($c -eq 0) { 0 } else { [Math]::Round(0.4 + 0.6 * $c / $max, 2) } })
    [ordered]@{ days = $n; week = $week }
}

# Writes changed values back into settings.txt, keeping every comment, note and unknown line.
# $changes: name -> value. Names not in the file yet are added at the end.
function Save-Settings([string]$path, $changes) {
    $text = ''
    if (Test-Path -LiteralPath $path) { $text = [IO.File]::ReadAllText($path) }
    $nl = "`n"; if ($text.Contains("`r`n")) { $nl = "`r`n" }
    $lines = New-Object Collections.Generic.List[string]
    if ($text -ne '') { $lines.AddRange([string[]]($text -split "\r?\n")) }
    if ($lines.Count -and $lines[$lines.Count - 1] -eq '') { $lines.RemoveAt($lines.Count - 1) }
    $wanted = @{}
    foreach ($k in @($changes.Keys)) { $wanted[([string]$k).ToLowerInvariant()] = ([string]$changes[$k]).Trim() }
    $done = @{}
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        $t = $line.Trim()
        if ($t -eq '' -or $t.StartsWith('#')) { continue }
        $eq = $line.IndexOf('=')
        if ($eq -lt 1) { continue }
        $name = $line.Substring(0, $eq).Trim().ToLowerInvariant()
        if (-not $wanted.ContainsKey($name)) { continue }
        $rest = $line.Substring($eq + 1)
        $note = ''; $col = 0
        $m = [regex]::Match($rest, '\s#')
        if ($m.Success) { $note = $rest.Substring($m.Index + 1); $col = $eq + 1 + $m.Index + 1 }
        $new = $line.Substring(0, $eq).TrimEnd() + ' = ' + $wanted[$name]
        if ($note) { $new = $new.TrimEnd().PadRight([Math]::Max($new.TrimEnd().Length + 1, $col)) + $note }
        $lines[$i] = $new.TrimEnd()
        $done[$name] = $true
    }
    foreach ($k in $wanted.Keys) { if (-not $done[$k]) { $lines.Add("$k = $($wanted[$k])".TrimEnd()) } }
    [IO.File]::WriteAllText($path, ($lines -join $nl) + $nl, (New-Object Text.UTF8Encoding $false))
}
