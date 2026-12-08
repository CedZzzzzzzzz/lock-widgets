# Reads an iCalendar (.ics) feed, such as Google Calendar's "Secret address in iCal format", and finds the
# next event. Handles one-off and repeating events (RRULE daily/weekly/monthly/yearly with INTERVAL, COUNT,
# UNTIL, BYDAY, BYMONTHDAY), EXDATE, moved or cancelled single occurrences (RECURRENCE-ID) and time zones.
# All-day events are skipped: the widget is for meetings. Dot-source it. PowerShell 5.1 compatible.

# IANA zone (what Google uses) -> Windows zone id. An unknown zone is read as this PC's time.
# shortcut: a fixed table of common zones; add a line here if an event shows at the wrong time.
$script:IanaToWindows = @{
    'UTC' = 'UTC'; 'Etc/UTC' = 'UTC'; 'Etc/GMT' = 'UTC'; 'GMT' = 'UTC'
    'Pacific/Honolulu' = 'Hawaiian Standard Time'; 'America/Anchorage' = 'Alaskan Standard Time'
    'America/Los_Angeles' = 'Pacific Standard Time'; 'America/Vancouver' = 'Pacific Standard Time'; 'America/Tijuana' = 'Pacific Standard Time'
    'America/Denver' = 'Mountain Standard Time'; 'America/Edmonton' = 'Mountain Standard Time'; 'America/Phoenix' = 'US Mountain Standard Time'
    'America/Chicago' = 'Central Standard Time'; 'America/Winnipeg' = 'Central Standard Time'; 'America/Mexico_City' = 'Central Standard Time (Mexico)'
    'America/New_York' = 'Eastern Standard Time'; 'America/Toronto' = 'Eastern Standard Time'; 'America/Detroit' = 'Eastern Standard Time'
    'America/Bogota' = 'SA Pacific Standard Time'; 'America/Lima' = 'SA Pacific Standard Time'; 'America/Santiago' = 'Pacific SA Standard Time'
    'America/Halifax' = 'Atlantic Standard Time'; 'America/Argentina/Buenos_Aires' = 'Argentina Standard Time'; 'America/Sao_Paulo' = 'E. South America Standard Time'
    'Atlantic/Reykjavik' = 'Greenwich Standard Time'; 'Europe/London' = 'GMT Standard Time'; 'Europe/Dublin' = 'GMT Standard Time'; 'Europe/Lisbon' = 'GMT Standard Time'
    'Europe/Paris' = 'Romance Standard Time'; 'Europe/Madrid' = 'Romance Standard Time'; 'Europe/Brussels' = 'Romance Standard Time'; 'Europe/Copenhagen' = 'Romance Standard Time'
    'Europe/Berlin' = 'W. Europe Standard Time'; 'Europe/Amsterdam' = 'W. Europe Standard Time'; 'Europe/Rome' = 'W. Europe Standard Time'
    'Europe/Zurich' = 'W. Europe Standard Time'; 'Europe/Stockholm' = 'W. Europe Standard Time'; 'Europe/Oslo' = 'W. Europe Standard Time'; 'Europe/Vienna' = 'W. Europe Standard Time'
    'Europe/Warsaw' = 'Central European Standard Time'; 'Europe/Prague' = 'Central Europe Standard Time'; 'Europe/Budapest' = 'Central Europe Standard Time'
    'Europe/Athens' = 'GTB Standard Time'; 'Europe/Bucharest' = 'GTB Standard Time'; 'Europe/Helsinki' = 'FLE Standard Time'; 'Europe/Kiev' = 'FLE Standard Time'; 'Europe/Kyiv' = 'FLE Standard Time'
    'Europe/Istanbul' = 'Turkey Standard Time'; 'Europe/Moscow' = 'Russian Standard Time'; 'Africa/Cairo' = 'Egypt Standard Time'
    'Africa/Johannesburg' = 'South Africa Standard Time'; 'Africa/Lagos' = 'W. Central Africa Standard Time'; 'Africa/Nairobi' = 'E. Africa Standard Time'
    'Asia/Riyadh' = 'Arab Standard Time'; 'Asia/Jerusalem' = 'Israel Standard Time'; 'Asia/Tehran' = 'Iran Standard Time'; 'Asia/Dubai' = 'Arabian Standard Time'
    'Asia/Karachi' = 'Pakistan Standard Time'; 'Asia/Kolkata' = 'India Standard Time'; 'Asia/Calcutta' = 'India Standard Time'; 'Asia/Kathmandu' = 'Nepal Standard Time'
    'Asia/Dhaka' = 'Bangladesh Standard Time'; 'Asia/Bangkok' = 'SE Asia Standard Time'; 'Asia/Jakarta' = 'SE Asia Standard Time'; 'Asia/Ho_Chi_Minh' = 'SE Asia Standard Time'
    'Asia/Singapore' = 'Singapore Standard Time'; 'Asia/Kuala_Lumpur' = 'Singapore Standard Time'; 'Asia/Manila' = 'Singapore Standard Time'
    'Asia/Hong_Kong' = 'China Standard Time'; 'Asia/Shanghai' = 'China Standard Time'; 'Asia/Taipei' = 'Taipei Standard Time'
    'Australia/Perth' = 'W. Australia Standard Time'; 'Asia/Seoul' = 'Korea Standard Time'; 'Asia/Tokyo' = 'Tokyo Standard Time'
    'Australia/Adelaide' = 'Cen. Australia Standard Time'; 'Australia/Brisbane' = 'E. Australia Standard Time'
    'Australia/Sydney' = 'AUS Eastern Standard Time'; 'Australia/Melbourne' = 'AUS Eastern Standard Time'; 'Pacific/Auckland' = 'New Zealand Standard Time'
}

# "20261209T143000Z" / "20261209T143000" / "20261209" + TZID -> @{ t = local DateTime; allday = bool }
function ConvertFrom-IcsDate([string]$value, [string]$tzid) {
    $v = $value.Trim()
    if ($v -match '^\d{8}$') { return @{ t = [DateTime]::ParseExact($v, 'yyyyMMdd', $null); allday = $true } }
    if ($v -notmatch '^(\d{8}T\d{6})(Z?)$') { throw "bad date '$v'" }
    $t = [DateTime]::ParseExact($Matches[1], "yyyyMMdd'T'HHmmss", $null)
    if ($Matches[2] -eq 'Z') { return @{ t = [DateTime]::SpecifyKind($t, 'Utc').ToLocalTime(); allday = $false } }
    $win = $null; if ($tzid) { $win = $script:IanaToWindows[$tzid.Trim('"')] }
    if (-not $win -and $tzid) { try { [void][TimeZoneInfo]::FindSystemTimeZoneById($tzid.Trim('"')); $win = $tzid.Trim('"') } catch { } }
    if ($win) {
        $tz = [TimeZoneInfo]::FindSystemTimeZoneById($win)
        $t = [TimeZoneInfo]::ConvertTime([DateTime]::SpecifyKind($t, 'Unspecified'), $tz, [TimeZoneInfo]::Local)
    }
    @{ t = $t; allday = $false }
}

# "PT1H30M" / "P1D" -> TimeSpan
function ConvertFrom-IcsDuration([string]$d) {
    $ts = [TimeSpan]::Zero
    if ($d -match '(\d+)W') { $ts += [TimeSpan]::FromDays(7 * [int]$Matches[1]) }
    if ($d -match '(\d+)D') { $ts += [TimeSpan]::FromDays([int]$Matches[1]) }
    if ($d -match '(\d+)H') { $ts += [TimeSpan]::FromHours([int]$Matches[1]) }
    if ($d -match '(\d+)M') { $ts += [TimeSpan]::FromMinutes([int]$Matches[1]) }
    $ts
}

# ics text -> list of events: summary, uid, start/end (local), allday, rrule, exdates, recurrence id, cancelled
function ConvertFrom-Ics([string]$text) {
    $lines = ($text -replace "`r`n[ `t]", '' -replace "`n[ `t]", '') -split "`r?`n"   # unfold
    $events = New-Object Collections.ArrayList
    $ev = $null; $depth = 0
    foreach ($line in $lines) {
        if ($line -eq 'BEGIN:VEVENT') { $ev = @{ summary = ''; exdates = @(); rrule = ''; status = '' }; $depth = 0; continue }
        if (-not $ev) { continue }
        if ($line -like 'BEGIN:*') { $depth++; continue }   # VALARM inside the event
        if ($line -like 'END:*' -and $line -ne 'END:VEVENT') { $depth--; continue }
        if ($line -eq 'END:VEVENT') { [void]$events.Add($ev); $ev = $null; continue }
        if ($depth -gt 0) { continue }
        $i = $line.IndexOf(':'); if ($i -lt 1) { continue }
        $head = $line.Substring(0, $i); $val = $line.Substring($i + 1)
        $parts = $head -split ';'; $name = $parts[0].ToUpperInvariant()
        $tzid = ''; foreach ($p in $parts) { if ($p -like 'TZID=*') { $tzid = $p.Substring(5) } }
        switch ($name) {
            'SUMMARY' { $ev.summary = ($val -replace '\\,', ',' -replace '\\;', ';' -replace '\\n', ' ' -replace '\\\\', '\').Trim() }
            'UID' { $ev.uid = $val }
            'STATUS' { $ev.status = $val.ToUpperInvariant() }
            'RRULE' { $ev.rrule = $val }
            'DURATION' { $ev.duration = ConvertFrom-IcsDuration $val }
            'DTSTART' { $d = ConvertFrom-IcsDate $val $tzid; $ev.start = $d.t; $ev.allday = $d.allday; $ev.tzid = $tzid; $ev.raw = $val }
            'DTEND' { $ev.end = (ConvertFrom-IcsDate $val $tzid).t }
            'EXDATE' { foreach ($x in ($val -split ',')) { try { $ev.exdates += (ConvertFrom-IcsDate $x $tzid).t } catch { } } }
            'RECURRENCE-ID' { $ev.recurrence = (ConvertFrom-IcsDate $val $tzid).t }
        }
    }
    , $events
}

# Occurrence starts (local time) of one repeating event that fall in [$from, $to].
# Repeats are stepped in the event's own wall-clock time, so a 09:00 meeting stays at 09:00 across daylight saving.
function Get-IcsOccurrences($ev, [DateTime]$from, [DateTime]$to) {
    $r = @{}; foreach ($kv in ($ev.rrule -split ';')) { $p = $kv -split '=', 2; if ($p.Count -eq 2) { $r[$p[0].ToUpperInvariant()] = $p[1] } }
    $freq = $r['FREQ']; $interval = 1; if ($r['INTERVAL']) { $interval = [Math]::Max(1, [int]$r['INTERVAL']) }
    $count = 0; if ($r['COUNT']) { $count = [int]$r['COUNT'] }
    $until = $null; if ($r['UNTIL']) { try { $until = (ConvertFrom-IcsDate $r['UNTIL'] $ev.tzid).t } catch { } }
    # the start in the event's own zone: repeats keep its wall-clock time
    $wall = (ConvertFrom-IcsDate (($ev.raw -replace 'Z$', '')) '').t
    $zoneOf = { param([DateTime]$w) if ($ev.raw -match 'Z$') { [DateTime]::SpecifyKind($w, 'Utc').ToLocalTime() } else { (ConvertFrom-IcsDate $w.ToString("yyyyMMdd'T'HHmmss") $ev.tzid).t } }
    $days = @{ MO = 1; TU = 2; WE = 3; TH = 4; FR = 5; SA = 6; SU = 0 }
    $byday = @(); if ($r['BYDAY']) { $byday = @($r['BYDAY'] -split ',') }
    $bymd = @(); if ($r['BYMONTHDAY']) { $bymd = @($r['BYMONTHDAY'] -split ',' | ForEach-Object { [int]$_ }) }
    $tod = $wall.TimeOfDay
    $out = New-Object Collections.ArrayList
    $n = 0
    # skip ahead when there is no COUNT to keep: old daily meetings would otherwise step through years
    $skip = 0
    if (-not $count) {
        $gap = ($from.Date - $wall.Date).TotalDays - 7
        if ($gap -gt 0) {
            switch ($freq) { 'DAILY' { $skip = [Math]::Floor($gap / $interval) } 'WEEKLY' { $skip = [Math]::Floor($gap / (7 * $interval)) } 'MONTHLY' { $skip = [Math]::Floor($gap / (31 * $interval)) } 'YEARLY' { $skip = [Math]::Floor($gap / (366 * $interval)) } }
        }
    }
    for ($k = $skip; $k -lt $skip + 3000; $k++) {
        $cands = @()
        switch ($freq) {
            'DAILY' { $cands = @($wall.Date.AddDays($k * $interval)) }
            'WEEKLY' {
                $wk = $wall.Date.AddDays(-(([int]$wall.DayOfWeek + 6) % 7)).AddDays(7 * $k * $interval)   # Monday of that week
                if ($byday.Count) { $cands = @($byday | ForEach-Object { $d = $days[$_.Substring($_.Length - 2)]; $wk.AddDays(($d + 6) % 7) } | Sort-Object) } else { $cands = @($wk.AddDays(([int]$wall.DayOfWeek + 6) % 7)) }
            }
            'MONTHLY' {
                $m1 = (New-Object DateTime $wall.Year, $wall.Month, 1).AddMonths($k * $interval)
                $dim = [DateTime]::DaysInMonth($m1.Year, $m1.Month)
                if ($bymd.Count) { $cands = @($bymd | ForEach-Object { if ($_ -lt 0) { $dim + $_ + 1 } else { $_ } } | Where-Object { $_ -ge 1 -and $_ -le $dim } | ForEach-Object { $m1.AddDays($_ - 1) }) }
                elseif ($byday.Count) {
                    foreach ($b in $byday) {
                        if ($b -notmatch '^([+-]?\d+)?([A-Z]{2})$') { continue }
                        $nth = 1; if ($Matches[1]) { $nth = [int]$Matches[1] }; $dw = $days[$Matches[2]]
                        $all = @(0..($dim - 1) | ForEach-Object { $m1.AddDays($_) } | Where-Object { [int]$_.DayOfWeek -eq $dw })
                        if ($nth -gt 0 -and $nth -le $all.Count) { $cands += $all[$nth - 1] } elseif ($nth -lt 0 -and -$nth -le $all.Count) { $cands += $all[$all.Count + $nth] }
                    }
                }
                elseif ($wall.Day -le $dim) { $cands = @($m1.AddDays($wall.Day - 1)) }
            }
            'YEARLY' { $y = $wall.Year + $k * $interval; if ($wall.Month -ne 2 -or $wall.Day -ne 29 -or [DateTime]::IsLeapYear($y)) { $cands = @(New-Object DateTime $y, $wall.Month, $wall.Day) } }
            default { return , $out }
        }
        foreach ($c in $cands) {
            $w = $c.Date + $tod
            if ($w -lt $wall) { continue }
            $n++
            if ($count -and $n -gt $count) { return , $out }
            $t = & $zoneOf $w
            if ($until -and $t -gt $until) { return , $out }
            if ($t -gt $to) { return , $out }
            if ($t -ge $from) { [void]$out.Add($t) }
        }
    }
    , $out
}

# The next timed event that has not ended, starting within $hours. -> @{ title; start; end } or $null
function Get-NextIcsEvent([string]$text, [DateTime]$now, [double]$hours = 24) {
    $events = ConvertFrom-Ics $text
    $to = $now.AddHours($hours)
    $moved = @{}   # uid|original start -> replaced by its own RECURRENCE-ID event
    foreach ($e in $events) { if ($e.recurrence) { $moved["$($e.uid)|$($e.recurrence.ToString('yyyyMMddHHmm'))"] = $true } }
    $best = $null
    foreach ($e in $events) {
        if (-not $e.start -or $e.allday -or $e.status -eq 'CANCELLED') { continue }
        $len = [TimeSpan]::Zero
        if ($e.end) { $len = $e.end - $e.start } elseif ($e.duration) { $len = $e.duration }
        $starts = @()
        if ($e.rrule -and -not $e.recurrence) {
            $ex = @{}; foreach ($x in $e.exdates) { $ex[$x.ToString('yyyyMMddHHmm')] = $true }
            $occ = Get-IcsOccurrences $e $now.AddDays(-2) $to
            $starts = @($occ | Where-Object { -not $ex[$_.ToString('yyyyMMddHHmm')] -and -not $moved["$($e.uid)|$($_.ToString('yyyyMMddHHmm'))"] })
        }
        else { $starts = @($e.start) }
        foreach ($s in $starts) {
            $end = $s + $len
            if ($end -le $now -and $len -gt [TimeSpan]::Zero) { continue }
            if ($len -eq [TimeSpan]::Zero -and $s -lt $now) { continue }
            if ($s -gt $to) { continue }
            if (-not $best -or $s -lt $best.start) { $best = @{ title = $e.summary; start = $s; end = $end } }
        }
    }
    $best
}

# Widget text: "Now - Standup", "14:30 - Standup", "Tomorrow 09:00 - Standup" (with a middle dot)
function Format-IcsEvent($ev, [DateTime]$now) {
    $mid = [string][char]0xB7
    $title = $ev.title; if (-not $title) { $title = 'Busy' }
    if ($ev.start -le $now) { return "Now $mid $title" }
    $when = $ev.start.ToString('HH:mm', [Globalization.CultureInfo]::InvariantCulture)
    if ($ev.start.Date -eq $now.Date.AddDays(1)) { $when = "Tomorrow $when" }
    elseif ($ev.start.Date -gt $now.Date.AddDays(1)) { $when = $ev.start.ToString('ddd HH:mm', [Globalization.CultureInfo]::InvariantCulture) }
    "$when $mid $title"
}

# One row of the Terminal theme's calendar list: @{ tag = 'NOW'|''|'TMRW'|'WED'; time = '14:30'; title; left = '10M LEFT'|'' }
function Format-IcsRow($ev, [DateTime]$now) {
    $inv = [Globalization.CultureInfo]::InvariantCulture
    $title = $ev.title; if (-not $title) { $title = 'Busy' }
    $tag = ''; $left = ''
    if ($ev.start -le $now) {
        $tag = 'NOW'; $m = [Math]::Ceiling(($ev.end - $now).TotalMinutes)
        if ($m -gt 0) { if ($m -ge 60) { $left = "$([Math]::Floor($m / 60))H $($m % 60)M LEFT" } else { $left = "$($m)M LEFT" } }
    }
    elseif ($ev.start.Date -eq $now.Date.AddDays(1)) { $tag = 'TMRW' }
    elseif ($ev.start.Date -gt $now.Date.AddDays(1)) { $tag = $ev.start.ToString('ddd', $inv).ToUpper() }
    [ordered]@{ tag = $tag; time = $ev.start.ToString('HH:mm', $inv); title = $title; left = $left }
}
