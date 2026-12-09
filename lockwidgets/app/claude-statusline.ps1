# Claude Code status line tap (set up by connect-claude.ps1).
# Claude Code pipes a JSON snapshot to its status line command after each reply. For Pro/Max/Ultra plans it holds
# rate_limits.five_hour / seven_day { used_percentage, resets_at }. This saves those to output/claude_usage.json
# for collect.ps1, then runs the status line command that was there before (if any), so the status line looks the same.
# PowerShell 5.1 compatible. Must never fail loudly: a broken status line would bother the owner on every reply.
$ErrorActionPreference = 'SilentlyContinue'
$root = Split-Path -Parent $PSScriptRoot
$Utf8 = New-Object Text.UTF8Encoding $false
$raw = [Console]::In.ReadToEnd()

try {
    $j = $raw | ConvertFrom-Json
    $rl = $j.rate_limits
    # Proof of life for the settings window: when Claude Code last called us and whether usage came with it
    $seenDir = Join-Path $root 'output'
    if (-not (Test-Path $seenDir)) { New-Item -ItemType Directory -Force $seenDir | Out-Null }
    $seen = [ordered]@{ at = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds(); usage = [bool]($rl -and ($rl.five_hour -or $rl.seven_day)); version = [string]$j.version }
    [IO.File]::WriteAllText((Join-Path $seenDir 'claude_seen.json'), ($seen | ConvertTo-Json), $Utf8)
    if ($rl -and ($rl.five_hour -or $rl.seven_day)) {
        $o = [ordered]@{ at = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() }
        foreach ($w in 'five_hour', 'seven_day') {
            $v = $rl.$w
            if ($v -and $null -ne $v.used_percentage) {
                $o[$w] = [ordered]@{ used_percentage = [double]$v.used_percentage; resets_at = $v.resets_at }
            }
        }
        $dir = Join-Path $root 'output'
        if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
        $tmp = Join-Path $dir 'claude_usage.json.tmp'
        [IO.File]::WriteAllText($tmp, ($o | ConvertTo-Json -Depth 4), $Utf8)
        Move-Item -LiteralPath $tmp -Destination (Join-Path $dir 'claude_usage.json') -Force
    }
} catch { }

# Pass through to the previous status line command, if connect-claude.ps1 saved one
$prevFile = Join-Path $root 'claude_statusline_prev.txt'
if (Test-Path $prevFile) {
    $prev = ([IO.File]::ReadAllText($prevFile)).Trim()
    if ($prev) {
        [Console]::OutputEncoding = $Utf8
        $raw | & cmd.exe /d /s /c $prev
    }
}
