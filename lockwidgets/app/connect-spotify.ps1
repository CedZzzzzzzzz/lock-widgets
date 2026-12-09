# Connects Spotify, so the music widget gets the song's time and cover without Windows' media feed
# (which would also put Windows' own player on the lock screen). The settings window starts it.
# Authorization code with PKCE: no client secret. The owner's own Spotify developer app gives the Client ID;
# its redirect URI must be http://127.0.0.1:8974/callback. Saves client id + refresh token to spotify.dat,
# encrypted for this Windows account. Writes "ok" or the problem to $ResultPath. PowerShell 5.1 compatible.
param(
    [Parameter(Mandatory = $true)][string]$ClientId,
    [string]$Root = '',   # default: the folder above app\ ($PSScriptRoot is empty here in PS 5.1 with -File)
    [string]$ResultPath = (Join-Path $env:TEMP 'LockWidgets-spotify.txt')
)
$ErrorActionPreference = 'Stop'
if (-not $Root) { $Root = Split-Path -Parent $PSScriptRoot }
. (Join-Path $PSScriptRoot 'settings.ps1')
$Utf8 = New-Object Text.UTF8Encoding $false
$port = 8974
$redirect = "http://127.0.0.1:$port/callback"

function ConvertTo-B64Url([byte[]]$b) { [Convert]::ToBase64String($b).TrimEnd('=').Replace('+', '-').Replace('/', '_') }
function New-Random([int]$n) { $b = New-Object byte[] $n; [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b); $b }

# One HTTP request from the browser: returns the path and query of its first line, answers with a short page.
function Read-Callback($client, [string]$page) {
    try {
        $client.ReceiveTimeout = 3000   # browsers open spare connections that never send anything
        $stream = $client.GetStream()
        $reader = New-Object IO.StreamReader($stream, [Text.Encoding]::ASCII)
        $line = $reader.ReadLine()
        $body = [Text.Encoding]::UTF8.GetBytes("<!DOCTYPE html><meta charset=utf-8><title>Lock Widgets</title><body style=""font:16px Segoe UI;margin:48px"">$page</body>")
        $head = [Text.Encoding]::ASCII.GetBytes("HTTP/1.1 200 OK`r`nContent-Type: text/html; charset=utf-8`r`nContent-Length: $($body.Length)`r`nConnection: close`r`n`r`n")
        $stream.Write($head, 0, $head.Length); $stream.Write($body, 0, $body.Length); $stream.Flush()
        if ($line -match '^GET (\S+) ') { return $Matches[1] }
    } catch { } finally { $client.Close() }
    return ''
}

try {
    if ($ClientId -notmatch '^[0-9a-fA-F]{32}$') { throw 'That does not look like a Client ID (32 letters and numbers).' }
    $verifier = ConvertTo-B64Url (New-Random 64)
    $challenge = ConvertTo-B64Url ([Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::ASCII.GetBytes($verifier)))
    $state = ConvertTo-B64Url (New-Random 16)

    $listener = New-Object Net.Sockets.TcpListener ([Net.IPAddress]::Loopback), $port
    try { $listener.Start() } catch { throw "Port $port is in use by another program. Close it and try again." }
    try {
        $q = 'response_type=code&client_id=' + $ClientId + '&scope=' + [Uri]::EscapeDataString('user-read-playback-state user-read-currently-playing') +
            '&redirect_uri=' + [Uri]::EscapeDataString($redirect) + '&code_challenge_method=S256&code_challenge=' + $challenge + '&state=' + $state
        Start-Process ('https://accounts.spotify.com/authorize?' + $q)

        $deadline = (Get-Date).AddMinutes(3); $got = $null
        while (-not $got) {
            $left = ($deadline - (Get-Date)).TotalMilliseconds
            if ($left -le 0) { throw 'Spotify did not answer within 3 minutes. Click Sign in to try again.' }
            $task = $listener.AcceptTcpClientAsync()
            if (-not $task.Wait([int]$left)) { continue }
            $path = Read-Callback $task.Result 'Lock Widgets is now connected to Spotify. You can close this tab.'
            if ($path -like '/callback?*') { $got = $path }
        }
    } finally { $listener.Stop() }

    $args2 = @{}
    foreach ($pair in ($got.Substring($got.IndexOf('?') + 1) -split '&')) { $k, $v = $pair -split '=', 2; $args2[$k] = [Uri]::UnescapeDataString([string]$v) }
    if ($args2.state -ne $state) { throw 'The answer from Spotify did not match this sign-in. Try again.' }
    if ($args2.error) { throw "Spotify said: $($args2.error)" }
    if (-not $args2.code) { throw 'Spotify sent no sign-in code. Try again.' }

    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $r = Invoke-RestMethod 'https://accounts.spotify.com/api/token' -Method Post -TimeoutSec 15 `
        -Body @{ grant_type = 'authorization_code'; code = $args2.code; redirect_uri = $redirect; client_id = $ClientId; code_verifier = $verifier }
    if (-not $r.refresh_token) { throw 'Spotify sent no refresh token.' }
    Protect-LwSecret (Join-Path $Root 'spotify.dat') (@{ client_id = $ClientId; refresh_token = [string]$r.refresh_token } | ConvertTo-Json -Compress)
    [IO.File]::WriteAllText($ResultPath, 'ok', $Utf8)
} catch {
    [IO.File]::WriteAllText($ResultPath, $_.Exception.Message, $Utf8)
    exit 1
}
