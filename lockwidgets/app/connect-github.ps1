# connect-github.bat runs this. Connects GitHub without editing settings.txt:
#  - if the GitHub CLI (gh) is installed and signed in, Lock Widgets asks gh for a token on each
#    refresh (nothing is copied or stored);
#  - otherwise it opens GitHub's token page with the right boxes ticked, you paste the token, and it
#    is saved encrypted for your Windows account only (DPAPI) in github.dat.
# -Disconnect removes github.dat. -Token <t> skips the prompt (used by tests). PowerShell 5.1 compatible.
param([switch]$Disconnect, [string]$Token = '', [string]$Root = (Split-Path -Parent $PSScriptRoot), [switch]$NoGh)
$ErrorActionPreference = 'Stop'
$dat = Join-Path $Root 'github.dat'
$Utf8 = New-Object Text.UTF8Encoding $false

if ($Disconnect) {
    if (Test-Path $dat) { Remove-Item $dat -Force; Write-Host 'GitHub disconnected.' } else { Write-Host 'GitHub was not connected.' }
    return
}

function Test-GitHubToken([string]$t) {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $h = @{ Authorization = "Bearer $t"; 'User-Agent' = 'LockWidgets'; Accept = 'application/vnd.github+json' }
    (Invoke-RestMethod 'https://api.github.com/user' -Headers $h -TimeoutSec 15).login
}

# 1. GitHub CLI already signed in
if (-not $Token -and -not $NoGh -and (Get-Command gh -ErrorAction SilentlyContinue)) {
    $t = (& gh auth token 2>$null | Out-String).Trim()
    if ($LASTEXITCODE -eq 0 -and $t) {
        $login = Test-GitHubToken $t
        [IO.File]::WriteAllText($dat, 'gh', $Utf8)
        Write-Host "Connected to GitHub as $login (through the GitHub CLI)." -ForegroundColor Green
        return
    }
}

# 2. Paste a token
if (-not $Token) {
    Write-Host 'Your browser will open GitHub''s "New personal access token" page.'
    Write-Host 'Scroll down, click "Generate token", copy it, then come back here and paste it (right-click pastes).'
    Start-Process 'https://github.com/settings/tokens/new?description=Lock%20Widgets&scopes=notifications,read:user,repo:status'
    $sec = Read-Host 'Paste the token and press Enter' -AsSecureString
    $Token = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec))
}
$Token = $Token.Trim()
if (-not $Token) { Write-Host 'No token pasted. GitHub is not connected.' -ForegroundColor Yellow; exit 1 }
try { $login = Test-GitHubToken $Token }
catch { Write-Host "GitHub did not accept that token ($($_.Exception.Message)). Nothing was saved." -ForegroundColor Yellow; exit 1 }
# DPAPI: only this Windows account on this PC can decrypt it
$enc = ConvertFrom-SecureString (ConvertTo-SecureString $Token -AsPlainText -Force)
[IO.File]::WriteAllText($dat, $enc, $Utf8)
Write-Host "Connected to GitHub as $login. The token is saved encrypted in github.dat." -ForegroundColor Green
