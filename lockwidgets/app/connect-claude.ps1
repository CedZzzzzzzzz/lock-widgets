# Connects (or disconnects) Claude Code so Lock Widgets can show real Claude plan usage.
# It points Claude Code's statusLine at app/claude-statusline.ps1, keeping any status line command that was
# there (claude-statusline.ps1 still runs it). A backup of settings.json is written first.
# -Disconnect puts the previous status line back. PowerShell 5.1 compatible.
param([switch]$Disconnect)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$Utf8 = New-Object Text.UTF8Encoding $false
$claudeDir = $env:CLAUDE_CONFIG_DIR
if (-not $claudeDir) { $claudeDir = Join-Path $HOME '.claude' }
$settingsPath = Join-Path $claudeDir 'settings.json'
$prevFile = Join-Path $root 'claude_statusline_prev.txt'
$tap = Join-Path $root 'app\claude-statusline.ps1'
$ourCommand = "powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$tap`""

if (-not (Test-Path $claudeDir)) {
    Write-Host 'Claude Code is not set up on this PC, so Claude usage stays manual (claude_session / claude_weekly).'
    return
}

$settings = New-Object PSObject
if (Test-Path $settingsPath) {
    $text = [IO.File]::ReadAllText($settingsPath)
    if ($text.Trim()) { $settings = $text | ConvertFrom-Json }
}
$current = $null
if ($settings.PSObject.Properties['statusLine'] -and $settings.statusLine) { $current = [string]$settings.statusLine.command }
$isOurs = $current -and $current -like '*claude-statusline.ps1*'

function Save-ClaudeSettings {
    if (Test-Path $settingsPath) { Copy-Item -LiteralPath $settingsPath -Destination "$settingsPath.lockwidgets-backup" -Force }
    [IO.File]::WriteAllText($settingsPath, ($settings | ConvertTo-Json -Depth 50), $Utf8)
}

if ($Disconnect) {
    if (-not $isOurs) { Write-Host 'Claude Code was not connected to Lock Widgets.'; return }
    $prev = ''
    if (Test-Path $prevFile) { $prev = ([IO.File]::ReadAllText($prevFile)).Trim() }
    if ($prev) { $settings.statusLine = [pscustomobject]@{ type = 'command'; command = $prev } }
    else { $settings.PSObject.Properties.Remove('statusLine') }
    Save-ClaudeSettings
    Remove-Item -LiteralPath $prevFile -ErrorAction SilentlyContinue
    Write-Host 'Disconnected Claude Code; its previous status line is back.'
    return
}

if ($isOurs) {
    # already connected (maybe from another install path): just point at this copy
    $settings.statusLine.command = $ourCommand
} else {
    if ($current) { [IO.File]::WriteAllText($prevFile, $current, $Utf8) }
    else { Remove-Item -LiteralPath $prevFile -ErrorAction SilentlyContinue }
    $line = [pscustomobject]@{ type = 'command'; command = $ourCommand }
    if ($settings.PSObject.Properties['statusLine']) { $settings.statusLine = $line }
    else { $settings | Add-Member -NotePropertyName statusLine -NotePropertyValue $line }
}
Save-ClaudeSettings
Write-Host 'Connected Claude Code: your Claude plan usage updates after each Claude Code reply (Pro, Max and Ultra plans).'
