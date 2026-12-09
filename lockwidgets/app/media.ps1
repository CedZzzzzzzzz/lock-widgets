# Now playing, from Windows' media sessions (WinRT). Used by collect.ps1 (lock screen) and desktop.ps1
# (every few seconds). Dot-source it. PowerShell 5.1 compatible.

Add-Type -AssemblyName System.Runtime.WindowsRuntime
$script:LwAsTask = [WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
    $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' } | Select-Object -First 1
function Wait-WinRt($op, [type]$t) { $task = $script:LwAsTask.MakeGenericMethod($t).Invoke($null, @($op)); if (-not $task.Wait(5000)) { throw 'timed out' }; $task.Result }

# Returns title, artist, album, state (playing|paused), source (spotify|other), position_s, duration_s,
# art_file (cover saved to $ArtPath, or $null), or $null when nothing is playing or paused.
# $SkipArtFor: "title|artist" of the track whose cover is already saved; its cover is not read again.
function Get-NowPlaying([string]$ArtPath, [string]$SkipArtFor = '') {
    $mgrType = [Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager,Windows.Media.Control,ContentType=WindowsRuntime]
    $propType = [Windows.Media.Control.GlobalSystemMediaTransportControlsSessionMediaProperties,Windows.Media.Control,ContentType=WindowsRuntime]
    $mgr = Wait-WinRt ($mgrType::RequestAsync()) $mgrType
    # Prefer a session that is playing (Spotify first), else a paused one; stopped/closed players are skipped
    $ranked = @($mgr.GetSessions()) | ForEach-Object {
        $status = [string]$_.GetPlaybackInfo().PlaybackStatus
        $score = 0
        if ($status -eq 'Playing') { $score = 2 } elseif ($status -eq 'Paused') { $score = 1 }
        if ($score -gt 0 -and [string]$_.SourceAppUserModelId -match 'spotify') { $score += 0.5 }
        [pscustomobject]@{ s = $_; status = $status; score = $score }
    } | Where-Object { $_.score -gt 0 } | Sort-Object score -Descending
    $pick = @($ranked)[0]
    # Nothing playing through Windows' media feed: Spotify or a browser may still play without reporting to Windows
    if (-not $pick -or $pick.status -ne 'Playing') {
        $yt = $null; try { $yt = Get-SpotifyTitleMedia $ArtPath; if (-not $yt) { $yt = Get-BrowserTitleMedia } } catch { }
        if ($yt) { return $yt }
    }
    if (-not $pick) { return $null }
    $session = $pick.s
    $p = Wait-WinRt ($session.TryGetMediaPropertiesAsync()) $propType
    if ([string]$p.Title -eq '') { return $null }

    $app = [string]$session.SourceAppUserModelId
    $source = 'other'; if ($app -match 'spotify') { $source = 'spotify' }
    # brand: whose logo stands in for a missing cover
    $brand = $null; foreach ($b in 'spotify', 'youtube', 'tiktok') { if ($app -match $b) { $brand = $b; break } }
    $o = [ordered]@{ title = [string]$p.Title; artist = $null; album = $null; state = $pick.status.ToLowerInvariant(); source = $source; brand = $brand; position_s = $null; duration_s = $null; art_file = $null }
    if ([string]$p.Artist -ne '') { $o.artist = [string]$p.Artist }
    # A browser tab with no artist is a video page (TikTok, YouTube feed), not music
    # (unless the tab title says YouTube or TikTok)
    if ($app -match 'msedge|chrome|firefox|brave|opera|vivaldi' -and -not $o.artist) { try { return (Get-BrowserTitleMedia) } catch { return $null } }
    if ([string]$p.AlbumTitle -ne '') { $o.album = [string]$p.AlbumTitle }
    try {
        $tl = $session.GetTimelineProperties()
        $dur = ($tl.EndTime - $tl.StartTime).TotalSeconds
        if ($dur -gt 0) {
            $o.duration_s = [int]$dur
            $pos = ($tl.Position - $tl.StartTime).TotalSeconds
            # Players report the position only now and then; add the time since that report while playing
            if ($o.state -eq 'playing' -and $tl.LastUpdatedTime.Year -gt 2000) { $pos += ([DateTimeOffset]::Now - $tl.LastUpdatedTime).TotalSeconds }
            $o.position_s = [int][Math]::Max(0, [Math]::Min($dur, $pos))
        }
    } catch { }
    $o.session = $session   # desktop.ps1 uses it for the play/pause buttons
    $o.title_only = $false
    $key = "$($o.title)|$($o.artist)"
    if ($key -eq $SkipArtFor -and (Test-Path -LiteralPath $ArtPath)) { $o.art_file = $ArtPath }
    elseif ($p.Thumbnail -and $ArtPath) {
        try {
            $streamType = [Windows.Storage.Streams.IRandomAccessStreamWithContentType,Windows.Storage.Streams,ContentType=WindowsRuntime]
            $ws = Wait-WinRt ($p.Thumbnail.OpenReadAsync()) $streamType
            # PS 5.1 sees the stream as __ComObject, so the direct call finds no overload; reflection casts it
            $inType = [Windows.Storage.Streams.IInputStream,Windows.Storage.Streams,ContentType=WindowsRuntime]
            $in = [IO.WindowsRuntimeStreamExtensions].GetMethod('AsStreamForRead', [Type[]]@($inType)).Invoke($null, @($ws))
            $dir = Split-Path -Parent $ArtPath
            if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
            $fs = [IO.File]::Create($ArtPath)
            try { $in.CopyTo($fs) } finally { $fs.Dispose(); $in.Dispose() }
            if ((Get-Item -LiteralPath $ArtPath).Length -gt 0) { $o.art_file = $ArtPath }
        } catch { }
    }
    $o
}

# ---------- YouTube from the browser's window title ----------
# For when Chrome's "Hardware Media Key Handling" is off (that hides Windows' own player, and also the media feed
# above). Shows only while a browser process is playing sound, so a paused or idle tab is not shown.
# shortcut: only the tab in front of each browser window is seen; no time or cover. Browser tabs get no buttons
# (media keys are off with that flag); Spotify gets them through WM_APPCOMMAND to its window.

$script:LwBrowsers = 'chrome', 'msedge', 'brave', 'firefox', 'opera', 'vivaldi'

function Initialize-LwAudio {
    if ('LwAudio' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

public static class LwAudio {
    [ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")] class MMDeviceEnumerator { }

    [ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IMMDeviceEnumerator {
        int EnumAudioEndpoints(int dataFlow, int mask, out IntPtr devices);
        int GetDefaultAudioEndpoint(int dataFlow, int role, out IMMDevice device);
    }
    [ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IMMDevice {
        int Activate(ref Guid iid, int clsCtx, IntPtr p, [MarshalAs(UnmanagedType.IUnknown)] out object o);
    }
    [ComImport, Guid("77AA99A0-1BD6-484F-8BC7-2C654C9A9B6F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IAudioSessionManager2 {
        int GetAudioSessionControl(IntPtr a, int b, out IntPtr c);
        int GetSimpleAudioVolume(IntPtr a, int b, out IntPtr c);
        int GetSessionEnumerator(out IAudioSessionEnumerator e);
    }
    [ComImport, Guid("E2F5BB11-0570-40CA-ACDD-3AA01277DEE8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IAudioSessionEnumerator {
        int GetCount(out int n);
        int GetSession(int i, out IAudioSessionControl2 s);
    }
    [ComImport, Guid("bfb7ff88-7239-4fc9-8fa2-07c950be9c6d"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IAudioSessionControl2 {
        int GetState(out int state);
        int GetDisplayName(out IntPtr s);
        int SetDisplayName(IntPtr s, IntPtr g);
        int GetIconPath(out IntPtr s);
        int SetIconPath(IntPtr s, IntPtr g);
        int GetGroupingParam(out Guid g);
        int SetGroupingParam(IntPtr g, IntPtr c);
        int RegisterAudioSessionNotification(IntPtr n);
        int UnregisterAudioSessionNotification(IntPtr n);
        int GetSessionIdentifier(out IntPtr s);
        int GetSessionInstanceIdentifier(out IntPtr s);
        int GetProcessId(out uint pid);
    }
    [ComImport, Guid("C02216F6-8C67-4B5B-9D00-D008E73E0064"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IAudioMeterInformation { int GetPeakValue(out float peak); }

    // Process ids with an active, audible audio session on the default speakers
    public static uint[] SoundingPids() {
        var list = new List<uint>();
        var en = (IMMDeviceEnumerator)new MMDeviceEnumerator();
        IMMDevice dev; if (en.GetDefaultAudioEndpoint(0, 1, out dev) != 0 || dev == null) return list.ToArray();
        Guid iid = typeof(IAudioSessionManager2).GUID; object o;
        if (dev.Activate(ref iid, 23, IntPtr.Zero, out o) != 0) return list.ToArray();
        IAudioSessionEnumerator se; ((IAudioSessionManager2)o).GetSessionEnumerator(out se);
        int n; se.GetCount(out n);
        for (int i = 0; i < n; i++) {
            IAudioSessionControl2 s; se.GetSession(i, out s);
            int state; s.GetState(out state);
            if (state != 1) continue;                       // 1 = active
            float peak = 0; try { ((IAudioMeterInformation)s).GetPeakValue(out peak); } catch { }
            if (peak <= 0.0001f) continue;                  // stream open but silent (paused)
            uint pid; s.GetProcessId(out pid); list.Add(pid);
        }
        return list.ToArray();
    }

    delegate bool EnumProc(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc f, IntPtr l);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);

    // "handle<TAB>title" of top-level windows owned by the given processes (hidden ones too when asked: Spotify in the tray)
    public static string[] Titles(uint[] pids, bool hidden) {
        var want = new HashSet<uint>(pids); var list = new List<string>();
        EnumWindows((h, l) => {
            if (!hidden && !IsWindowVisible(h)) return true;
            uint pid; GetWindowThreadProcessId(h, out pid);
            if (!want.Contains(pid)) return true;
            var sb = new StringBuilder(512); GetWindowText(h, sb, 512);
            if (sb.Length > 0) list.Add(h.ToInt64() + "\t" + sb.ToString());
            return true;
        }, IntPtr.Zero);
        return list.ToArray();
    }

    [DllImport("user32.dll")] static extern IntPtr SendMessage(IntPtr h, int msg, IntPtr w, IntPtr l);
    // WM_APPCOMMAND to one window: 14 play/pause, 11 next, 12 previous
    public static void AppCommand(long h, int cmd) { SendMessage(new IntPtr(h), 0x319, new IntPtr(h), new IntPtr(cmd << 16)); }
    // a media key press, as from the keyboard: browsers playing YouTube answer it
    [DllImport("user32.dll")] static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
    public static void MediaKey(byte vk) { keybd_event(vk, 0, 1, UIntPtr.Zero); keybd_event(vk, 0, 3, UIntPtr.Zero); }
}
'@
}

# "(3) Song name - YouTube - Google Chrome" -> @{ title = 'Song name'; site = 'YouTube' }, else $null
function ConvertFrom-YouTubeTitle([string]$t) {
    if ($t -match '^(?:\(\d+\)\s*)?(.+?) - (YouTube Music|YouTube)(?: - |, | and \d+ more| ?$)') { return @{ title = $Matches[1].Trim(); site = $Matches[2] } }
    # "(2) caption | TikTok - Google Chrome", or "TikTok - Make Your Day" on the feed
    if ($t -match '^(?:\(\d+\)\s*)?(?:(.+?) \| )?TikTok(?: - |, | ?$)') { $c = 'TikTok'; if ($Matches[1]) { $c = $Matches[1].Trim() }; return @{ title = $c; site = 'TikTok' } }
    $null
}

# Spotify's window title is "Artist - Song" while playing and "Spotify ..." when paused.
# The last song is kept so a paused Spotify still shows (with its play button).
$script:LwLastSpotify = $null
function Get-SpotifyTitleMedia([string]$ArtPath = '') {
    $sp = @(Get-Process -Name 'Spotify' -ErrorAction SilentlyContinue)
    if (-not $sp) { $script:LwLastSpotify = $null; return $null }
    Initialize-LwAudio
    $rows = @([LwAudio]::Titles([uint32[]]@($sp | ForEach-Object { [uint32]$_.Id }), $true))
    # Connected to Spotify: its answer wins, whatever the window title looks like (a song with no artist has no " - ")
    $api = Get-SpotifyApiMedia $ArtPath
    if ($api) {
        foreach ($row in $rows) { $h, $t = $row -split "`t", 2; if ($t -notmatch '^(Default IME|MSCTFIME UI|GDI\+ Window)') { $api.window = [long]$h; break } }
        return $api
    }
    $main = $null
    foreach ($row in $rows) {
        $h, $t = $row -split "`t", 2
        if ($t -match '^Spotify( |$)') { $main = @{ h = [long]$h; t = $t } }
        elseif ($t -match '^(.+?) - (.+)$') {
            $script:LwLastSpotify = @{ title = $Matches[2].Trim(); artist = $Matches[1].Trim() }
            return [ordered]@{ title = $script:LwLastSpotify.title; artist = $script:LwLastSpotify.artist; album = $null; state = 'playing'; source = 'spotify'; brand = 'spotify'
                position_s = $null; duration_s = $null; art_file = $null; session = $null; title_only = $true; window = [long]$h }
        }
    }
    if ($main -and $script:LwLastSpotify) {
        return [ordered]@{ title = $script:LwLastSpotify.title; artist = $script:LwLastSpotify.artist; album = $null; state = 'paused'; source = 'spotify'; brand = 'spotify'
            position_s = $null; duration_s = $null; art_file = $null; session = $null; title_only = $true; window = $main.h }
    }
    $null
}

# ---------- Spotify Web API (connect-spotify.ps1 saves spotify.dat) ----------
# The window title has no time or cover. When Spotify is connected, ask Spotify what plays: at most every
# 5 seconds, with the position moved on by the time since in between. On an error, wait 30 s and use the title.
$script:LwSpotifyDat = Join-Path (Split-Path -Parent $PSScriptRoot) 'spotify.dat'
$script:LwSpot = @{ token = $null; until = [DateTime]::MinValue; next = [DateTime]::MinValue; last = $null; lastAt = [DateTime]::MinValue; artId = '' }
function Get-SpotifyToken {
    if ($script:LwSpot.token -and (Get-Date) -lt $script:LwSpot.until) { return $script:LwSpot.token }
    $cfg = (Unprotect-LwSecret $script:LwSpotifyDat) | ConvertFrom-Json
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $r = Invoke-RestMethod 'https://accounts.spotify.com/api/token' -Method Post -TimeoutSec 5 `
        -Body @{ grant_type = 'refresh_token'; refresh_token = [string]$cfg.refresh_token; client_id = [string]$cfg.client_id }
    # Spotify may hand out a new refresh token; the old one can stop working, so keep the new one
    if ($r.refresh_token -and $r.refresh_token -ne $cfg.refresh_token) {
        Protect-LwSecret $script:LwSpotifyDat (@{ client_id = [string]$cfg.client_id; refresh_token = [string]$r.refresh_token } | ConvertTo-Json -Compress)
    }
    $script:LwSpot.token = [string]$r.access_token; $script:LwSpot.until = (Get-Date).AddSeconds([int]$r.expires_in - 60)
    $script:LwSpot.token
}
function Get-SpotifyApiMedia([string]$ArtPath = '') {
    if (-not (Test-Path -LiteralPath $script:LwSpotifyDat)) { return $null }
    $now = Get-Date
    if ($now -ge $script:LwSpot.next) {
        $script:LwSpot.next = $now.AddSeconds(5)
        try {
            $t = Get-SpotifyToken
            $r = Invoke-RestMethod 'https://api.spotify.com/v1/me/player/currently-playing?additional_types=episode' -Headers @{ Authorization = "Bearer $t" } -TimeoutSec 3
            $o = $null
            if ($r -and $r.item) {
                $it = $r.item
                $artist = $null; if ($it.artists) { $artist = (@($it.artists | ForEach-Object { [string]$_.name }) -join ', ') } elseif ($it.show) { $artist = [string]$it.show.name }
                $state = 'paused'; if ($r.is_playing) { $state = 'playing' }
                $o = [ordered]@{ title = [string]$it.name; artist = $artist; album = $null; state = $state; source = 'spotify'; brand = 'spotify'
                    position_s = [int]([double]$r.progress_ms / 1000); duration_s = [int]([double]$it.duration_ms / 1000); art_file = $null; session = $null; title_only = $false; window = $null }
                if ($it.album) { $o.album = [string]$it.album.name }
                $imgs = @(); if ($it.album -and $it.album.images) { $imgs = @($it.album.images) } elseif ($it.images) { $imgs = @($it.images) }
                if ($ArtPath -and $imgs.Count -and [string]$it.id -ne $script:LwSpot.artId) {
                    $img = @($imgs | Where-Object { $_.width -le 300 } | Sort-Object width -Descending)[0]; if (-not $img) { $img = $imgs[-1] }
                    $dir = Split-Path -Parent $ArtPath; if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
                    try { Invoke-WebRequest ([string]$img.url) -OutFile $ArtPath -UseBasicParsing -TimeoutSec 3; $script:LwSpot.artId = [string]$it.id } catch { }
                }
                if ($ArtPath -and [string]$it.id -eq $script:LwSpot.artId -and (Test-Path -LiteralPath $ArtPath)) { $o.art_file = $ArtPath }
            }
            $script:LwSpot.last = $o; $script:LwSpot.lastAt = $now
        } catch {
            $script:LwSpot.last = $null; $script:LwSpot.next = $now.AddSeconds(30)
            $script:LwSpot.token = $null   # a rejected token is fetched again next time
        }
    }
    $o = $script:LwSpot.last; if (-not $o) { return $null }
    $c = [ordered]@{}; foreach ($k in $o.Keys) { $c[$k] = $o[$k] }
    if ($c.state -eq 'playing' -and $c.duration_s -gt 0) { $c.position_s = [int][Math]::Min($c.duration_s, $o.position_s + ($now - $script:LwSpot.lastAt).TotalSeconds) }
    $c
}

function Get-BrowserTitleMedia {
    $browsers = @(Get-Process -Name $script:LwBrowsers -ErrorAction SilentlyContinue)
    if (-not $browsers) { return $null }
    Initialize-LwAudio
    $sounding = @([LwAudio]::SoundingPids())
    if (-not ($browsers | Where-Object { $sounding -contains [uint32]$_.Id })) { return $null }
    $rows = @([LwAudio]::Titles([uint32[]]@($browsers | ForEach-Object { [uint32]$_.Id }), $false))
    foreach ($row in $rows) {
        $yt = ConvertFrom-YouTubeTitle (($row -split "`t", 2)[1])
        if ($yt) {
            return [ordered]@{ title = $yt.title; artist = $yt.site; album = $null; state = 'playing'; source = 'other'; brand = ($yt.site -replace ' Music$', '').ToLowerInvariant()
                position_s = $null; duration_s = $null; art_file = $null; session = $null; title_only = $true }
        }
    }
    # The window title only shows the tab in front. A YouTube tab behind other tabs (or in another window) is
    # found through the tab strip, read with UI Automation; Chrome and Edge name the playing tab "... - Audio playing".
    $yt = Get-BrowserTabTitle @($rows | ForEach-Object { [long](($_ -split "`t", 2)[0]) })
    if ($yt) {
        return [ordered]@{ title = $yt.title; artist = $yt.site; album = $null; state = 'playing'; source = 'other'; brand = ($yt.site -replace ' Music$', '').ToLowerInvariant()
            position_s = $null; duration_s = $null; art_file = $null; session = $null; title_only = $true }
    }
    $null
}

# Tab titles of the given browser windows -> the YouTube tab playing sound (else any YouTube tab), as ConvertFrom-YouTubeTitle
# gives it. Reading the tab strip takes about 0.1 s, so the answer is kept for 5 seconds.
$script:LwTabCache = @{ at = [DateTime]::MinValue; hit = $null }
function Get-BrowserTabTitle([long[]]$handles) {
    if (([DateTime]::Now - $script:LwTabCache.at).TotalSeconds -lt 5) { return $script:LwTabCache.hit }
    $hit = $null
    try {
        Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
        $cond = New-Object Windows.Automation.PropertyCondition ([Windows.Automation.AutomationElement]::ControlTypeProperty), ([Windows.Automation.ControlType]::TabItem)
        $any = $null
        foreach ($h in $handles) {
            $ae = [Windows.Automation.AutomationElement]::FromHandle([IntPtr]$h)
            foreach ($t in $ae.FindAll([Windows.Automation.TreeScope]::Descendants, $cond)) {
                $name = [string]$t.Current.Name
                $yt = ConvertFrom-YouTubeTitle $name
                if (-not $yt) { continue }
                if ($name -match '(?i)audio playing|playing audio') { $hit = $yt; break }
                if (-not $any) { $any = $yt }
            }
            if ($hit) { break }
        }
        if (-not $hit) { $hit = $any }
    } catch { $hit = $null }
    $script:LwTabCache = @{ at = [DateTime]::Now; hit = $hit }
    $hit
}
