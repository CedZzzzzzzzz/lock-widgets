# Spotify check: Get-SpotifyApiMedia in media.ps1 with Spotify's answers faked (no network, no account).
# Song fields, cover, 5-second reuse with the position moved on, a new refresh token kept, errors -> $null.
# PowerShell 5.1 compatible.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'app\settings.ps1')
. (Join-Path $root 'app\media.ps1')
$tmp = Join-Path $env:TEMP ('lw-spotify-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force $tmp | Out-Null
$failed = 0
function Test-That([string]$name, [bool]$ok) { if ($ok) { Write-Host "ok   $name" } else { Write-Host "FAIL $name"; $script:failed++ } }

# fakes: functions win over the cmdlets of the same name
$script:calls = @{ token = 0; playing = 0; art = 0 }
$script:fail = $false
function Invoke-RestMethod {
    param($Uri, $Method, $Body, $Headers, $TimeoutSec)
    if ($script:fail) { throw 'The remote server returned an error: (503) Server Unavailable.' }
    if ($Uri -like '*accounts.spotify.com/api/token') {
        $script:calls.token++
        if ($Body.refresh_token -ne 'r1') { throw 'wrong refresh token' }
        return [pscustomobject]@{ access_token = 'a1'; expires_in = 3600; refresh_token = 'r2' }
    }
    $script:calls.playing++
    if ($Headers.Authorization -ne 'Bearer a1') { throw 'wrong access token' }
    '{"is_playing":true,"progress_ms":61000,"item":{"id":"t1","name":"Lucky","duration_ms":200000,"artists":[{"name":"Hanni"},{"name":"Lee Mujin"}],
      "album":{"name":"Single","images":[{"url":"https://i/640","width":640},{"url":"https://i/300","width":300},{"url":"https://i/64","width":64}]}}}' | ConvertFrom-Json
}
function Invoke-WebRequest { param($Uri, $OutFile, [switch]$UseBasicParsing, $TimeoutSec) $script:calls.art++; $script:artUrl = $Uri; [IO.File]::WriteAllText($OutFile, 'png') }

try {
    $script:LwSpotifyDat = Join-Path $tmp 'spotify.dat'
    $art = Join-Path $tmp 'art\cover.jpg'
    Test-That 'not connected: nothing' ($null -eq (Get-SpotifyApiMedia $art))

    Protect-LwSecret $script:LwSpotifyDat '{"client_id":"0123456789abcdef0123456789abcdef","refresh_token":"r1"}'
    $m = Get-SpotifyApiMedia $art
    Test-That 'song, artists, state' ($m.title -eq 'Lucky' -and $m.artist -eq 'Hanni, Lee Mujin' -and $m.state -eq 'playing' -and $m.source -eq 'spotify' -and -not $m.title_only)
    Test-That 'time from Spotify' ($m.position_s -eq 61 -and $m.duration_s -eq 200)
    Test-That 'cover saved (300 px)' ($m.art_file -eq $art -and $script:artUrl -eq 'https://i/300')
    $saved = (Unprotect-LwSecret $script:LwSpotifyDat) | ConvertFrom-Json
    Test-That 'new refresh token kept' ($saved.refresh_token -eq 'r2' -and $saved.client_id -eq '0123456789abcdef0123456789abcdef')

    $script:LwSpot.lastAt = $script:LwSpot.lastAt.AddSeconds(-3)   # as if asked 3 s ago
    $m2 = Get-SpotifyApiMedia $art
    Test-That 'asked once per 5 s' ($script:calls.playing -eq 1 -and $script:calls.token -eq 1)
    Test-That 'position moves on in between' ($m2.position_s -eq 64)
    $script:LwSpot.next = [DateTime]::MinValue
    [void](Get-SpotifyApiMedia $art)
    Test-That 'same song: cover not fetched again' ($script:calls.art -eq 1 -and $script:calls.playing -eq 2)

    $script:fail = $true; $script:LwSpot.next = [DateTime]::MinValue
    Test-That 'Spotify error: nothing, retry in 30 s' ($null -eq (Get-SpotifyApiMedia $art) -and ($script:LwSpot.next - (Get-Date)).TotalSeconds -gt 25)
} finally { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }
if ($failed) { Write-Host "$failed check(s) failed"; exit 1 }
Write-Host 'All Spotify checks passed.'
