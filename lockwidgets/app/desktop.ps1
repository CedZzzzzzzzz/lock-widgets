# Live desktop widgets: the lock screen design, drawn live on the desktop with WPF (built into Windows).
#  - Widgets window: full work area, see-through, clicks pass through, kept behind other windows.
#  - Pet window: small, always on top, walks along the taskbar; hides while a full-screen app runs.
#  - Clock and music bar every second; music, CPU, memory, battery every 5 s; collect.ps1 (GitHub, Claude,
#    weather, tasks...) every 2 minutes into output\desktop, and at once when settings.txt or tasks.txt change.
#  - Tray icon: Settings, hide/show widgets, hide/show pet, refresh, quit.
# Settings: desktop = yes|no (widgets), desktop_pet = yes|no. Both no: the app quits.
# Live lock screen (lock_live = 3, 5 or 7): while the PC is locked and the screen is on, the lock screen
#   design is drawn here every few seconds and set as the lock picture, without Edge (see Save-LockShot).
# -SelfTest -StatePath <state.json> -Shot <png>: draw once off screen with that data, save pictures, exit.
# Must run with -STA. PowerShell 5.1 compatible.
param([string]$Root = '', [switch]$SelfTest, [string]$StatePath = '', [string]$Shot = '', [string]$Theme = '')
$ErrorActionPreference = 'Stop'
if (-not $Root) { $Root = Split-Path -Parent $PSScriptRoot }
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms, System.Drawing, Microsoft.VisualBasic
. (Join-Path $PSScriptRoot 'settings.ps1')
. (Join-Path $PSScriptRoot 'wallpaper-dim.ps1')
. (Join-Path $PSScriptRoot 'media.ps1')
$Inv = [Globalization.CultureInfo]::InvariantCulture
$Utf8 = New-Object Text.UTF8Encoding $false
$settingsPath = Join-Path $Root 'settings.txt'
$tasksPath = Join-Path $Root 'tasks.txt'
$dataDir = Join-Path $Root 'output\desktop'
$logPath = Join-Path $Root 'logs\update.log'
New-Item -ItemType Directory -Force $dataDir | Out-Null

function Write-DeskLog([string]$msg) {
    try {
        $d = Split-Path -Parent $logPath; if (-not (Test-Path $d)) { New-Item -ItemType Directory -Force $d | Out-Null }
        [IO.File]::AppendAllText($logPath, (Get-Date).ToString('yyyy-MM-dd HH:mm:ss', $Inv) + " desktop $msg`r`n", $Utf8)
    } catch { }
}

if (-not $SelfTest) {
    $script:mutex = New-Object Threading.Mutex($false, 'Local\LockWidgetsDesktop')
    if (-not $script:mutex.WaitOne(0)) { exit 0 }   # already running
}

Add-Type @'
using System; using System.Runtime.InteropServices; using System.Text;
public static class LwWin {
    [DllImport("user32.dll")] static extern int GetWindowLong(IntPtr h, int i);
    [DllImport("user32.dll")] static extern int SetWindowLong(IntPtr h, int i, int v);
    [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint f);
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
    [StructLayout(LayoutKind.Sequential)] struct RECT { public int L, T, R, B; }
    // clicks pass through, no taskbar button, never takes focus
    public static void ClickThrough(IntPtr h) { SetWindowLong(h, -20, GetWindowLong(h, -20) | 0x20 | 0x80 | 0x08000000); }
    // no taskbar button, never takes focus; see-through pixels still let clicks through (layered window)
    public static void NoActivate(IntPtr h) { SetWindowLong(h, -20, GetWindowLong(h, -20) | 0x80 | 0x08000000); }
    public static void ToBottom(IntPtr h) { SetWindowPos(h, new IntPtr(1), 0, 0, 0, 0, 0x13); }
    // true when the focused window covers the whole screen (video, game, slideshow) and is not the desktop
    public static bool FullScreenApp(int screenW, int screenH) {
        IntPtr f = GetForegroundWindow(); if (f == IntPtr.Zero) return false;
        StringBuilder c = new StringBuilder(64); GetClassName(f, c, 64); string n = c.ToString();
        if (n == "Progman" || n == "WorkerW" || n == "Shell_TrayWnd") return false;
        // a maximized window keeps its title bar (and fills the screen when the taskbar auto-hides): not full screen
        if ((GetWindowLong(f, -16) & 0x00C00000) == 0x00C00000) return false;
        RECT r; if (!GetWindowRect(f, out r)) return false;
        return r.L <= 0 && r.T <= 0 && r.R >= screenW && r.B >= screenH;
    }
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr FindWindow(string c, string n);
    // how much of the screen's bottom the taskbar covers now, as a share of the screen height:
    // 0 while an auto-hide taskbar is tucked away, its height while it shows (or slides up)
    public static double TaskbarShare(int screenH) {
        IntPtr t = FindWindow("Shell_TrayWnd", null); if (t == IntPtr.Zero) return 0;
        RECT r; if (!GetWindowRect(t, out r) || r.T <= 0 || r.T >= screenH) return 0;   // top-docked or fully off screen
        int px = screenH - r.T; if (px < 8) return 0;   // the 2 px strip a hidden taskbar leaves
        return (double)px / screenH;
    }
}
'@
# Tells whether the screen is on: Windows reports it to a hidden window (GUID_CONSOLE_DISPLAY_STATE).
Add-Type -ReferencedAssemblies System.Windows.Forms @'
using System; using System.Runtime.InteropServices; using System.Windows.Forms;
public class LwPower : NativeWindow {
    [DllImport("user32.dll")] static extern IntPtr RegisterPowerSettingNotification(IntPtr h, ref Guid g, int flags);
    public static bool DisplayOn = true;
    static LwPower inst;
    public static void Start() {
        if (inst != null) return;
        inst = new LwPower(); inst.CreateHandle(new CreateParams());
        Guid g = new Guid("6FE69556-704A-47A0-8F24-C28D936FDA47");
        RegisterPowerSettingNotification(inst.Handle, ref g, 0);
    }
    protected override void WndProc(ref Message m) {
        // WM_POWERBROADCAST / PBT_POWERSETTINGCHANGE: data is 0 off, 1 on, 2 dimmed
        if (m.Msg == 0x218 && m.WParam.ToInt64() == 0x8013) DisplayOn = Marshal.ReadInt32(m.LParam, 20) != 0;
        base.WndProc(ref m);
    }
}
'@

# ---------- small helpers ----------

$bc = New-Object Windows.Media.BrushConverter
function B([string]$c) { $bc.ConvertFromString($c) }
$SANS = New-Object Windows.Media.FontFamily 'Inter, Segoe UI Variable Text, Segoe UI'
$DISPLAY = New-Object Windows.Media.FontFamily 'Inter, Segoe UI Variable Display, Segoe UI'
$MONO = New-Object Windows.Media.FontFamily 'Geist Mono, Cascadia Mono, Consolas'
$TERM = New-Object Windows.Media.FontFamily 'Space Mono, Cascadia Mono, Consolas'
$AMBER = '#F0A030'; $RED = '#F85149'; $GREEN = '#1DB954'
$DEG = [string][char]0xB0; $MID = [string][char]0xB7   # keep this file ASCII: PS 5.1 reads BOM-less files as ANSI

function T([string]$text, [double]$size = 13, [string]$color = '#F2F2F2', [string]$weight = 'Medium', $font = $SANS) {
    $t = New-Object Windows.Controls.TextBlock
    $t.Text = $text; $t.FontSize = $size; $t.Foreground = (B $color); $t.FontFamily = $font
    $t.FontWeight = [Windows.FontWeights]::$weight; $t.VerticalAlignment = 'Center'
    $t
}
function Clip($t, [double]$max) { $t.MaxWidth = $max; $t.TextTrimming = 'CharacterEllipsis'; $t }
function Row($items, [double]$gap = 10) {
    $p = New-Object Windows.Controls.StackPanel; $p.Orientation = 'Horizontal'; $p.VerticalAlignment = 'Center'
    $first = $true
    foreach ($i in @($items)) { if ($null -eq $i) { continue }; if (-not $first) { $i.Margin = "$gap,0,0,0" }; $first = $false; [void]$p.Children.Add($i) }
    $p
}
function Col($items, [double]$gap = 4) {
    $p = New-Object Windows.Controls.StackPanel
    $first = $true
    foreach ($i in @($items)) { if ($null -eq $i) { continue }; if (-not $first) { $i.Margin = "0,$gap,0,0" }; $first = $false; [void]$p.Children.Add($i) }
    $p
}
function Box([double]$w, [double]$h, [string]$bg, [double]$radius = 0) {
    $b = New-Object Windows.Controls.Border; $b.Width = $w; $b.Height = $h; $b.Background = (B $bg); $b.CornerRadius = $radius; $b
}
function Pill($items, [double]$padLeft = 14) {
    $b = New-Object Windows.Controls.Border
    $b.Height = 38; $b.CornerRadius = 19; $b.Background = (B '#17171C'); $b.BorderBrush = (B '#1AFFFFFF'); $b.BorderThickness = 1
    $b.Padding = "$padLeft,0,14,0"; $b.Child = (Row $items 10); $b
}
# Progress / meter track: returns @{ el; fill } so the fill width can be changed live
function Track([double]$w, [double]$h, [double]$pct, [string]$color, [string]$bg = '#24FFFFFF', [double]$radius = 2.5) {
    $t = Box $w $h $bg $radius; $t.HorizontalAlignment = 'Left'
    $f = Box ([Math]::Max(0, $w * [Math]::Min(100, $pct) / 100)) $h $color $radius; $f.HorizontalAlignment = 'Left'
    $t.Child = $f
    @{ el = $t; fill = $f; width = $w }
}
function Icon([string[]]$paths, [string]$stroke, [double]$size = 16) {
    $c = New-Object Windows.Controls.Canvas; $c.Width = 24; $c.Height = 24
    foreach ($d in $paths) {
        $p = New-Object Windows.Shapes.Path
        try { $p.Data = [Windows.Media.Geometry]::Parse($d) } catch { continue }
        $p.Stroke = (B $stroke); $p.StrokeThickness = 2; $p.StrokeStartLineCap = 'Round'; $p.StrokeEndLineCap = 'Round'; $p.StrokeLineJoin = 'Round'
        [void]$c.Children.Add($p)
    }
    $v = New-Object Windows.Controls.Viewbox; $v.Width = $size; $v.Height = $size; $v.Child = $c; $v.VerticalAlignment = 'Center'; $v
}
$ICON = @{
    cpu   = @('M7 5h10a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2z', 'M9 9h6v6H9z', 'M9 2v3M15 2v3M9 19v3M15 19v3M2 9h3M2 15h3M19 9h3M19 15h3')
    mem   = @('M5 6h14a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2z', 'M7 10v4M11 10v4M15 10v4')
    task  = @('M8 3h8a5 5 0 0 1 5 5v8a5 5 0 0 1-5 5H8a5 5 0 0 1-5-5V8a5 5 0 0 1 5-5z', 'M8 12l3 3 5-6')
    pr    = @('M3.5 6a2.5 2.5 0 1 0 5 0a2.5 2.5 0 1 0-5 0', 'M15.5 18a2.5 2.5 0 1 0 5 0a2.5 2.5 0 1 0-5 0', 'M6 8.5v12M18 15.5V9a3 3 0 0 0-3-3h-4')
    rain  = @('M7 16a4 4 0 1 1 0.9-7.9A6 6 0 0 1 19 10a3.5 3.5 0 0 1-1 6.9', 'M9 19l-1 2M13 19l-1 2M17 19l-1 2')
    cloud = @('M7 18a4 4 0 1 1 0.9-7.9A6 6 0 0 1 19 12a3.5 3.5 0 0 1-1 6.9z')
    globe = @('M3 12a9 9 0 1 0 18 0a9 9 0 1 0-18 0', 'M3 12h18', 'M12 3a14 14 0 0 1 0 18M12 3a14 14 0 0 0 0 18')
    cal   = @('M5 5h14a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2z', 'M8 3v4M16 3v4M3 10h18')
    sun   = @('M8 12a4 4 0 1 0 8 0a4 4 0 1 0-8 0', 'M12 2v2M12 20v2M2 12h2M20 12h2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4')
}
function SpotifyIcon([double]$size, [double]$opacity = 1) {
    $c = New-Object Windows.Controls.Canvas; $c.Width = 24; $c.Height = 24
    $e = New-Object Windows.Shapes.Ellipse; $e.Width = 24; $e.Height = 24; $e.Fill = (B $GREEN); [void]$c.Children.Add($e)
    foreach ($a in @(@('M6.4 9.3C10.2 8.1 14.7 8.5 17.9 10.4', 2.1), @('M7.1 12.5C10.2 11.6 13.7 12 16.5 13.6', 1.8), @('M7.7 15.5C10.1 14.9 12.7 15.2 14.9 16.5', 1.5))) {
        $p = New-Object Windows.Shapes.Path; $p.Data = [Windows.Media.Geometry]::Parse($a[0]); $p.Stroke = [Windows.Media.Brushes]::Black
        $p.StrokeThickness = $a[1]; $p.StrokeStartLineCap = 'Round'; $p.StrokeEndLineCap = 'Round'; [void]$c.Children.Add($p)
    }
    $v = New-Object Windows.Controls.Viewbox; $v.Width = $size; $v.Height = $size; $v.Child = $c; $v.Opacity = $opacity; $v.VerticalAlignment = 'Center'; $v
}
$script:artCache = @{}
function Get-Picture([string]$path, [string]$key, [int]$width = 160) {
    if (-not $path -or -not (Test-Path -LiteralPath $path)) { return $null }
    $k = "$path|$key"
    if (-not $script:artCache.ContainsKey($k)) {
        $script:artCache.Clear()
        try {
            $b = New-Object Windows.Media.Imaging.BitmapImage
            $b.BeginInit(); $b.CacheOption = 'OnLoad'; $b.CreateOptions = 'IgnoreImageCache'; $b.DecodePixelWidth = $width
            $b.UriSource = New-Object Uri $path; $b.EndInit(); $b.Freeze()
            $script:artCache[$k] = $b
        } catch { return $null }
    }
    $script:artCache[$k]
}
$BRAND_MARKS = @{
    youtube = 'F0 M23.498 6.186a3.016 3.016 0 0 0-2.122-2.136C19.505 3.545 12 3.545 12 3.545s-7.505 0-9.377.505A3.017 3.017 0 0 0 .502 6.186C0 8.07 0 12 0 12s0 3.93.502 5.814a3.016 3.016 0 0 0 2.122 2.136c1.871.505 9.376.505 9.376.505s7.505 0 9.377-.505a3.015 3.015 0 0 0 2.122-2.136C24 15.93 24 12 24 12s0-3.93-.502-5.814zM9.545 15.568V8.432L15.818 12l-6.273 3.568z'
    tiktok = 'M12.525.02c1.31-.02 2.61-.01 3.91-.02.08 1.53.63 3.09 1.75 4.17 1.12 1.11 2.7 1.62 4.24 1.79v4.03c-1.44-.05-2.89-.35-4.2-.97-.57-.26-1.1-.59-1.62-.93-.01 2.92.01 5.84-.02 8.75-.08 1.4-.54 2.79-1.35 3.94-1.31 1.92-3.58 3.17-5.91 3.21-1.43.08-2.86-.31-4.08-1.03-2.02-1.19-3.44-3.37-3.65-5.71-.02-.5-.03-1-.01-1.49.18-1.9 1.12-3.72 2.58-4.96 1.66-1.44 3.98-2.13 6.15-1.72.02 1.48-.04 2.96-.04 4.44-.99-.32-2.15-.23-3.02.37-.63.41-1.11 1.04-1.36 1.75-.21.51-.15 1.07-.14 1.61.24 1.64 1.82 3.02 3.5 2.87 1.12-.01 2.19-.66 2.77-1.61.19-.33.4-.67.41-1.06.1-1.79.06-3.57.07-5.36.01-4.03-.01-8.05.02-12.07z'
}
function ArtTile($m, [double]$px, [double]$radius, [double]$opacity = 1) {
    $r = New-Object Windows.Shapes.Rectangle; $r.Width = $px; $r.Height = $px; $r.RadiusX = $radius; $r.RadiusY = $radius; $r.Opacity = $opacity
    $pic = Get-Picture $m.art_file "$($m.title)|$($m.artist)"
    if ($pic) { $ib = New-Object Windows.Media.ImageBrush $pic; $ib.Stretch = 'UniformToFill'; $r.Fill = $ib; $r.VerticalAlignment = 'Center'; return $r }
    # no cover (YouTube in a browser): a music note on the dark tile, not an empty square
    $r.Fill = (B '#2A2A33')
    $g = New-Object Windows.Controls.Grid; $g.Width = $px; $g.Height = $px; $g.VerticalAlignment = 'Center'; $g.Opacity = $opacity; $r.Opacity = 1
    [void]$g.Children.Add($r)
    # the app's logo when known (marks from Simple Icons, CC0), else a music note
    $lp = $px * 0.55
    $note = switch ([string]$m.brand) {
        'spotify' { SpotifyIcon $lp }
        'youtube' { Glyph $BRAND_MARKS.youtube $lp '#FF0033' }
        'tiktok' { Glyph $BRAND_MARKS.tiktok ($px * 0.5) '#F2F2F2' }
        default { Glyph 'M10 3v10.55A4 4 0 1 0 12 17V7h5V3z' $lp '#A3A3AC' }
    }
    $note.HorizontalAlignment = 'Center'; $note.VerticalAlignment = 'Center'; [void]$g.Children.Add($note)
    $g
}
function MeterColor([double]$pct, [string]$normal) { if ($pct -ge 90) { $RED } elseif ($pct -ge 75) { $AMBER } else { $normal } }
# The lock picture never draws a clock unless draw_clock = yes (Windows draws its own); the desktop follows show.
function Test-Clock { if ($script:forLock) { Get-SettingBool $script:S.draw_clock $false } else { Test-Shown $script:S 'clock' } }
function MmSs([double]$s, [bool]$pad = $false) {
    $s = [Math]::Max(0, [Math]::Round($s)); $m = [Math]::Floor($s / 60); $r = $s % 60
    $ms = "$m"; if ($pad -and $m -lt 10) { $ms = "0$m" }
    "{0}:{1:00}" -f $ms, $r
}

# ---------- data ----------

$script:S = Get-HomeSettings (Read-Settings $settingsPath)
$script:state = $null      # last collect.ps1 result (GitHub, LLM, weather, tasks...)
$script:media = $null      # polled every 5 s, with .at = when position_s was read
$script:sys = @{}
$script:live = @{}         # elements the 1-second tick updates
$script:worldOpen = $false # world clock pill opened to every city (a click toggles it)
$script:tasksOpen = $false # tasks pill opened to the tasks you can tick off
$script:notifOpen = $false # notifications pill opened to one pill per app
# the Claude spark, from Simple Icons (CC0), drawn in place of the letter
$CLAUDE_MARK = 'm4.7144 15.9555 4.7174-2.6471.079-.2307-.079-.1275h-.2307l-.7893-.0486-2.6956-.0729-2.3375-.0971-2.2646-.1214-.5707-.1215-.5343-.7042.0546-.3522.4797-.3218.686.0608 1.5179.1032 2.2767.1578 1.6514.0972 2.4468.255h.3886l.0546-.1579-.1336-.0971-.1032-.0972L6.973 9.8356l-2.55-1.6879-1.3356-.9714-.7225-.4918-.3643-.4614-.1578-1.0078.6557-.7225.8803.0607.2246.0607.8925.686 1.9064 1.4754 2.4893 1.8336.3643.3035.1457-.1032.0182-.0728-.164-.2733-1.3539-2.4467-1.445-2.4893-.6435-1.032-.17-.6194c-.0607-.255-.1032-.4674-.1032-.7285L6.287.1335 6.6997 0l.9957.1336.419.3642.6192 1.4147 1.0018 2.2282 1.5543 3.0296.4553.8985.2429.8318.091.255h.1579v-.1457l.1275-1.706.2368-2.0947.2307-2.6957.0789-.7589.3764-.9107.7468-.4918.5828.2793.4797.686-.0668.4433-.2853 1.8517-.5586 2.9021-.3643 1.9429h.2125l.2429-.2429.9835-1.3053 1.6514-2.0643.7286-.8196.85-.9046.5464-.4311h1.0321l.759 1.1293-.34 1.1657-1.0625 1.3478-.8804 1.1414-1.2628 1.7-.7893 1.36.0729.1093.1882-.0183 2.8535-.607 1.5421-.2794 1.8396-.3157.8318.3886.091.3946-.3278.8075-1.967.4857-2.3072.4614-3.4364.8136-.0425.0304.0486.0607 1.5482.1457.6618.0364h1.621l3.0175.2247.7892.522.4736.6376-.079.4857-1.2142.6193-1.6393-.3886-3.825-.9107-1.3113-.3279h-.1822v.1093l1.0929 1.0686 2.0035 1.8092 2.5075 2.3314.1275.5768-.3218.4554-.34-.0486-2.2039-1.6575-.85-.7468-1.9246-1.621h-.1275v.17l.4432.6496 2.3436 3.5214.1214 1.0807-.17.3521-.6071.2125-.6679-.1214-1.3721-1.9246L14.38 17.959l-1.1414-1.9428-.1397.079-.674 7.2552-.3156.3703-.7286.2793-.6071-.4614-.3218-.7468.3218-1.4753.3886-1.9246.3157-1.53.2853-1.9004.17-.6314-.0121-.0425-.1397.0182-1.4328 1.9672-2.1796 2.9446-1.7243 1.8456-.4128.164-.7164-.3704.0667-.6618.4008-.5889 2.386-3.0357 1.4389-1.882.929-1.0868-.0062-.1579h-.0546l-6.3385 4.1164-1.1293.1457-.4857-.4554.0608-.7467.2307-.2429 1.9064-1.3114Z'
$PROVIDERS = @{ claude = @('#D97757', '#FFFFFF', '#D97757', 'C'); codex = @('#FFFFFF', '#000000', '#19C37D', '>_'); grok = @('#000000', '#FFFFFF', '#9BA7FF', 'G') }
# Provider marks: the OpenAI mark (Simple Icons, CC0; F1 = nonzero fill) for Codex, the Grok mark (LobeHub Icons, MIT)
$LOGO_MARKS = @{ claude = $CLAUDE_MARK; codex = 'F1 M22.2819 9.8211a5.9847 5.9847 0 0 0-.5157-4.9108 6.0462 6.0462 0 0 0-6.5098-2.9A6.0651 6.0651 0 0 0 4.9807 4.1818a5.9847 5.9847 0 0 0-3.9977 2.9 6.0462 6.0462 0 0 0 .7427 7.0966 5.98 5.98 0 0 0 .511 4.9107 6.051 6.051 0 0 0 6.5146 2.9001A5.9847 5.9847 0 0 0 13.2599 24a6.0557 6.0557 0 0 0 5.7718-4.2058 5.9894 5.9894 0 0 0 3.9977-2.9001 6.0557 6.0557 0 0 0-.7475-7.0729zm-9.022 12.6081a4.4755 4.4755 0 0 1-2.8764-1.0408l.1419-.0804 4.7783-2.7582a.7948.7948 0 0 0 .3927-.6813v-6.7369l2.02 1.1686a.071.071 0 0 1 .038.052v5.5826a4.504 4.504 0 0 1-4.4945 4.4944zm-9.6607-4.1254a4.4708 4.4708 0 0 1-.5346-3.0137l.142.0852 4.783 2.7582a.7712.7712 0 0 0 .7806 0l5.8428-3.3685v2.3324a.0804.0804 0 0 1-.0332.0615L9.74 19.9502a4.4992 4.4992 0 0 1-6.1408-1.6464zM2.3408 7.8956a4.485 4.485 0 0 1 2.3655-1.9728V11.6a.7664.7664 0 0 0 .3879.6765l5.8144 3.3543-2.0201 1.1685a.0757.0757 0 0 1-.071 0l-4.8303-2.7865A4.504 4.504 0 0 1 2.3408 7.872zm16.5963 3.8558L13.1038 8.364 15.1192 7.2a.0757.0757 0 0 1 .071 0l4.8303 2.7913a4.4944 4.4944 0 0 1-.6765 8.1042v-5.6772a.79.79 0 0 0-.407-.667zm2.0107-3.0231l-.142-.0852-4.7735-2.7818a.7759.7759 0 0 0-.7854 0L9.409 9.2297V6.8974a.0662.0662 0 0 1 .0284-.0615l4.8303-2.7866a4.4992 4.4992 0 0 1 6.6802 4.66zM8.3065 12.863l-2.02-1.1638a.0804.0804 0 0 1-.038-.0567V6.0742a4.4992 4.4992 0 0 1 7.3757-3.4537l-.142.0805L8.704 5.459a.7948.7948 0 0 0-.3927.6813zm1.0976-2.3654l2.602-1.4998 2.6069 1.4998v2.9994l-2.5974 1.4997-2.6067-1.4997Z'; grok = 'M9.27 15.29l7.978-5.897c.391-.29.95-.177 1.137.272.98 2.369.542 5.215-1.41 7.169-1.951 1.954-4.667 2.382-7.149 1.406l-2.711 1.257c3.889 2.661 8.611 2.003 11.562-.953 2.341-2.344 3.066-5.539 2.388-8.42l.006.007c-.983-4.232.242-5.924 2.75-9.383.06-.082.12-.164.179-.248l-3.301 3.305v-.01L9.267 15.292M7.623 16.723c-2.792-2.67-2.31-6.801.071-9.184 1.761-1.763 4.647-2.483 7.166-1.425l2.705-1.25a7.808 7.808 0 00-1.829-1A8.975 8.975 0 005.984 5.83c-2.533 2.536-3.33 6.436-1.962 9.764 1.022 2.487-.653 4.246-2.34 6.022-.599.63-1.199 1.259-1.682 1.925l7.62-6.815' }

$script:cpuCounter = $null
try { $script:cpuCounter = New-Object Diagnostics.PerformanceCounter('Processor', '% Processor Time', '_Total'); [void]$script:cpuCounter.NextValue() } catch { }
$script:computer = New-Object Microsoft.VisualBasic.Devices.ComputerInfo

function Update-System {
    $s = @{}
    if (Test-Shown $script:S 'system') {
        try { if ($script:cpuCounter) { $s.cpu = [int][Math]::Round($script:cpuCounter.NextValue()) } else { $s.cpu = [int](Get-CimInstance Win32_Processor | Measure-Object LoadPercentage -Average).Average } } catch { }
        try { $s.mem = [int][Math]::Round(100 * (1 - $script:computer.AvailablePhysicalMemory / $script:computer.TotalPhysicalMemory)) } catch { }
    }
    if (Test-Shown $script:S 'battery') {
        $ps = [Windows.Forms.SystemInformation]::PowerStatus
        if ($ps.BatteryChargeStatus -ne 'NoSystemBattery' -and $ps.BatteryLifePercent -le 1) { $s.battery = [int][Math]::Round($ps.BatteryLifePercent * 100) }
    }
    $script:sys = $s
}
function Update-Media {
    if (-not (Test-Shown $script:S 'music')) { $script:media = $null; return }
    try {
        $skip = ''; if ($script:media) { $skip = "$($script:media.title)|$($script:media.artist)" }
        $m = Get-NowPlaying (Join-Path $dataDir 'album_art_live') $skip
        if ($m) { $m.at = Get-Date }
        $script:media = $m
    } catch { $script:media = $null }
}
function Read-State {
    $p = Join-Path $dataDir 'state.json'
    if ($StatePath) { $p = $StatePath }
    if (Test-Path $p) { try { $script:state = [IO.File]::ReadAllText($p) | ConvertFrom-Json } catch { Write-DeskLog "could not read state.json: $($_.Exception.Message)" } }
}
$script:collect = $null
function Start-Collect {
    if ($SelfTest -or ($script:collect -and -not $script:collect.HasExited)) { return }
    $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$(Join-Path $PSScriptRoot 'collect.ps1')`"", '-Root', "`"$Root`"", '-OutDir', "`"$dataDir`"", '-LogPath', "`"$logPath`"", '-ForHome')
    $script:collect = Start-LwHidden $a
    $script:lastCollect = Get-Date
}

# World clocks are worked out here every minute (collect's copy is up to 2 minutes old)
function Get-World {
    $rows = @()
    $now = Get-Date
    $local = [TimeZoneInfo]::Local.GetUtcOffset($now).TotalHours
    $hc = ([string]$script:S.home_clock) -split '\|'
    if ($hc[0].Trim()) { $code = ''; if ($hc.Count -gt 1) { $code = $hc[1].Trim() }; $rows += @{ city = $hc[0].Trim().ToUpper(); code = $code; time = $now.ToString('HH:mm', $Inv); diff = 'HOME'; home = $true; tz = [TimeZoneInfo]::Local } }
    foreach ($e in (([string]$script:S.world_clocks) -split ',')) {
        $f = $e -split '\|'
        if ($f.Count -lt 2 -or -not $f[0].Trim()) { continue }
        try { $tz = [TimeZoneInfo]::FindSystemTimeZoneById($f[1].Trim()) } catch { continue }
        $h = $tz.GetUtcOffset($now).TotalHours - $local
        $sign = '+'; if ($h -lt 0) { $sign = '-' }
        $code = ''; if ($f.Count -gt 2) { $code = $f[2].Trim() }
        $rows += @{ city = $f[0].Trim().ToUpper(); code = $code; time = ([TimeZoneInfo]::ConvertTime($now, $tz)).ToString('HH:mm', $Inv); diff = $sign + [Math]::Abs($h).ToString('0.##', $Inv) + 'H'; home = $false; tz = $tz }
    }
    $rows
}

# ---------- music (live position) ----------

function Get-MusicPos {
    $m = $script:media
    if (-not $m -or -not $m.duration_s) { return $null }
    $pos = [double]$m.position_s
    if ($m.state -eq 'playing') { $pos += ((Get-Date) - $m.at).TotalSeconds }
    [Math]::Min([double]$m.duration_s, $pos)
}
function Update-MusicLive {
    $l = $script:live.music
    if (-not $l) { return }
    $pos = Get-MusicPos
    if ($null -eq $pos) { return }
    $dur = [double]$script:media.duration_s
    $l.track.fill.Width = $l.track.width * $pos / $dur
    foreach ($k in 'pos', 'both', 'pct') { if ($l[$k]) {
        switch ($k) {
            'pos' { $l.pos.Text = MmSs $pos $l.pad }
            'both' { $l.both.Text = (MmSs $pos $l.pad) + ' / ' + (MmSs $dur $l.pad) }
            'pct' { $l.pct.Text = (MmSs $pos $true) + " $MID " + [Math]::Round(100 * $pos / $dur) + "% $MID " + (MmSs $dur $true) }
        } } }
}
# Buttons that control the player the widget shows (Spotify, a browser tab...), through Windows' media session
$script:mediaSoon = New-Object Windows.Threading.DispatcherTimer
$script:mediaSoon.Interval = [TimeSpan]::FromMilliseconds(300)
$script:mediaSoon.Add_Tick({ $script:mediaSoon.Stop(); try { Update-Media; Build-All } catch { } })
function Send-Media([string]$what) {
    $s = $null; $win = $null; if ($script:media) { $s = $script:media.session; $win = $script:media.window }
    if (-not $script:media) { return }
    try {
        if ($s) { switch ($what) { 'toggle' { [void]$s.TryTogglePlayPauseAsync() } 'next' { [void]$s.TrySkipNextAsync() } 'prev' { [void]$s.TrySkipPreviousAsync() } } }
        elseif ($win) { [LwAudio]::AppCommand([long]$win, @{ toggle = 14; next = 11; prev = 12 }[$what]) }   # Spotify not on Windows' media feed
        else { [LwAudio]::MediaKey(@{ toggle = 0xB3; next = 0xB0; prev = 0xB1 }[$what]) }   # browser tab: press the media key
    } catch { Write-DeskLog "music button failed: $($_.Exception.Message)" }
    $script:mediaSoon.Stop(); $script:mediaSoon.Start()   # show the new state shortly
}
function Glyph([string]$d, [double]$size, [string]$color) {
    $c = New-Object Windows.Controls.Canvas; $c.Width = 24; $c.Height = 24
    $p = New-Object Windows.Shapes.Path; $p.Data = [Windows.Media.Geometry]::Parse($d); $p.Fill = (B $color); [void]$c.Children.Add($p)
    $v = New-Object Windows.Controls.Viewbox; $v.Width = $size; $v.Height = $size; $v.Child = $c; $v
}
function New-MediaButton($content, [string]$what) {
    $b = New-Object Windows.Controls.Border
    $b.Background = (B '#01FFFFFF')   # almost clear but not fully: fully clear pixels let the click through
    $b.Cursor = [Windows.Input.Cursors]::Hand; $b.Padding = '3,2'; $b.VerticalAlignment = 'Center'; $b.Tag = $what; $b.Child = $content
    $b.Add_MouseLeftButtonUp({ Send-Media ([string]$this.Tag); $_.Handled = $true })
    $b
}
function New-MediaControls([string]$look, [double]$size = 16) {
    if ($script:forLock) { return $null }   # a picture has no buttons
    $playing = $script:media.state -eq 'playing'
    $mid = 'M8 5v14l11-7z'; if ($playing) { $mid = 'M6 5h4v14H6zM14 5h4v14h-4z' }
    $side = '#A3A3AC'; $main = '#F2F2F2'; $gap = 4
    if ($look -eq 'terminal') { $side = '#D4D4DA'; $main = $AMBER; $gap = 14; $size = 22 }
    Row @((New-MediaButton (Glyph 'M6 6h2v12H6zM9.5 12l8.5 6V6z' $size $side) 'prev'), (New-MediaButton (Glyph $mid ($size + 2) $main) 'toggle'), (New-MediaButton (Glyph 'M16 6h2v12h-2zM6 18l8.5-6L6 6z' $size $side) 'next')) $gap
}

# ---------- ticking off tasks (a click on a task in the widgets) ----------

$todoistPath = Join-Path $Root 'todoist.dat'
$script:doneKeys = @{}   # tasks ticked here: hidden until collect.ps1 catches up (3 minutes at most)
$script:taskJobs = @()   # Todoist calls still running in the background
function Get-TaskKey($x) { if ($x.id) { "id:$($x.id)" } else { "line:$($x.line)|$($x.title)" } }
function Test-TaskDone($x) { $t = $script:doneKeys[(Get-TaskKey $x)]; [bool]($t -and ((Get-Date) - $t).TotalMinutes -lt 3) }
function Test-TaskTickable($x) { [bool]($x -and ($x.id -or $null -ne $x.line)) }
function Complete-Task($x) {
    $script:doneKeys[(Get-TaskKey $x)] = Get-Date
    try {
        if ($x.id) {
            # in the background, so the widgets never freeze waiting on the internet
            $ps = [PowerShell]::Create()
            [void]$ps.AddScript({ param($tok, $id)
                [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
                Invoke-RestMethod -Method Post ('https://api.todoist.com/api/v1/tasks/' + [uri]::EscapeDataString($id) + '/close') -Headers @{ Authorization = "Bearer $tok" } -TimeoutSec 15 | Out-Null
            }).AddArgument((Unprotect-LwSecret $todoistPath)).AddArgument([string]$x.id)
            $script:taskJobs += @{ ps = $ps; h = $ps.BeginInvoke() }
        } elseif ($null -ne $x.line) {
            $lines = [IO.File]::ReadAllLines($tasksPath); $i = [int]$x.line
            # only if that line still holds the task: the file may have been edited since
            if ($i -lt $lines.Count -and ($lines[$i].Trim() -replace '^\[\s?\]\s*', '') -eq [string]$x.title) {
                $lines[$i] = '[x] ' + [string]$x.title
                [IO.File]::WriteAllText($tasksPath, (($lines -join "`r`n") + "`r`n"), $Utf8)   # the tasks.txt watcher then refreshes
            }
        }
    } catch { Write-DeskLog "could not tick off a task: $($_.Exception.Message)" }
    Build-All
}
function Update-TaskJobs {
    foreach ($j in @($script:taskJobs)) {
        if (-not $j.h.IsCompleted) { continue }
        try { [void]$j.ps.EndInvoke($j.h); if ($j.ps.HadErrors) { Write-DeskLog "Todoist did not close a task: $($j.ps.Streams.Error[0].Exception.Message)" } }
        catch { Write-DeskLog "Todoist did not close a task: $($_.Exception.Message)" }
        $j.ps.Dispose()
        $script:taskJobs = @($script:taskJobs | Where-Object { -not [object]::ReferenceEquals($_, $j) })
        Start-Collect
    }
}
function Add-TaskClick($el, $x) {
    $el.Cursor = [Windows.Input.Cursors]::Hand; $el.Tag = $x; $el.ToolTip = 'Mark as done'
    $el.Add_MouseLeftButtonUp({ $_.Handled = $true; Complete-Task $this.Tag })
    $el
}
function New-TickBox([string]$color) {
    $b = New-Object Windows.Controls.Border; $b.Width = 14; $b.Height = 14; $b.CornerRadius = 4; $b.BorderBrush = (B $color); $b.BorderThickness = 1.5; $b.VerticalAlignment = 'Center'; $b
}

function New-MusicPills([string]$style, [double]$titleMax = 220, [double]$artistMax = 140) {
    $m = $script:media; $paused = $m.state -eq 'paused'; $spotify = $m.source -eq 'spotify'
    $pos = Get-MusicPos
    $l = @{ pad = $false }
    if ($style -eq 'card') {
        $bar = '#F2F2F2'; if ($spotify) { $bar = $GREEN }; if ($paused) { $bar = '#A3A3AC' }
        $src = if ($paused) { if ($spotify) { Row @((SpotifyIcon 14 0.5), (T 'Paused on Spotify' 12 '#A3A3AC')) 6 } else { T 'Paused' 12 '#A3A3AC' } }
               else { if ($spotify) { Row @((SpotifyIcon 16), (T 'Spotify' 12 '#A3A3AC')) 6 } else { T 'Now playing' 12 '#A3A3AC' } }
        $sub = (@($m.artist, $m.album) | Where-Object { $_ }) -join " $MID "
        $titleColor = '#F2F2F2'; if ($paused) { $titleColor = '#A3A3AC' }
        $text = Col @((Clip (T $m.title 15 $titleColor 'SemiBold') 262), $(if ($sub) { Clip (T $sub 13 '#A3A3AC' 'Normal') 262 }), $src) 4
        $artPx = 64; $op = 1; if ($paused) { $artPx = 56; $op = 0.5 }
        $top = Row @((ArtTile $m $artPx 10 $op), $text) 14
        $items = @($top)
        if ($null -ne $pos) {
            $l.track = Track 342 3 (100 * $pos / $m.duration_s) $bar '#24FFFFFF' 1.5
            $times = New-Object Windows.Controls.DockPanel; $times.Margin = '0,6,0,0'
            $l.pos = T (MmSs $pos) 11 '#8A8A93' 'Medium' $MONO
            $end = T (MmSs $m.duration_s) 11 '#8A8A93' 'Medium' $MONO; [Windows.Controls.DockPanel]::SetDock($end, 'Right'); $end.HorizontalAlignment = 'Right'
            [void]$times.Children.Add($end); [void]$times.Children.Add($l.pos)
            $items += (Col @($l.track.el, $times) 0)
        }
        $b = New-Object Windows.Controls.Border
        $b.Width = 380; $b.Padding = 18; $b.CornerRadius = 20; $b.Background = (B '#17171C'); $b.BorderBrush = (B '#1AFFFFFF'); $b.BorderThickness = 1
        $ctl = New-MediaControls 'pills' 20; if ($ctl) { $ctl.HorizontalAlignment = 'Center'; $items += $ctl }
        $b.Child = (Col $items 14)
        $script:live.music = $l
        return $b
    }
    $icon = if ($spotify) { SpotifyIcon 20 $(if ($paused) { 0.5 } else { 1 }) } else { ArtTile $m 24 7 $(if ($paused) { 0.5 } else { 1 }) }
    $titleColor = '#F2F2F2'; if ($paused) { $titleColor = '#A3A3AC' }
    $label = Row @((Clip (T $m.title 13 $titleColor) $titleMax), $(if ($m.artist -and $artistMax -ge 30) { Clip (T $m.artist 13 '#A3A3AC' 'Normal') $artistMax })) 6
    $tail = $null
    if ($paused) { $tail = T 'Paused' 12 '#A3A3AC' 'Normal' }
    elseif ($null -ne $pos) {
        $l.both = T ((MmSs $pos) + ' / ' + (MmSs $m.duration_s)) 12 '#A3A3AC' 'Medium' $MONO
        $l.track = Track 0 0 0 '#00000000'   # pill has no bar; keeps Update-MusicLive simple
        $tail = $l.both
    }
    $script:live.music = $l
    $pad = 7; if ($spotify) { $pad = 9 }
    Pill @($icon, $label, $tail, (New-MediaControls 'pills')) $pad
}
function New-MusicTerminal([string]$style, [double]$maxw) {
    $m = $script:media; $paused = $m.state -eq 'paused'; $spotify = $m.source -eq 'spotify'
    $pos = Get-MusicPos
    $src = 'MEDIA'; if ($spotify) { $src = 'SPOTIFY' }
    $stateT = 'PLAYING'; if ($paused) { $stateT = 'PAUSED' }
    $bar = '#F2F2F2'; if ($spotify) { $bar = $GREEN }; if ($paused) { $bar = '#8A8A93' }
    $l = @{ pad = $true }
    $items = @()
    if ($style -eq 'block') {
        $w = [Math]::Min(560, $maxw)
        $items += Row @((Row @((T 'SOURCE' 18 '#8A8A93' 'Normal' $TERM), (T $src 18 $AMBER 'Normal' $TERM)) 10), (Row @((T 'STATE' 18 '#8A8A93' 'Normal' $TERM), (T $stateT 18 '#F2F2F2' 'Normal' $TERM)) 10)) 28
        $items += Clip (T $m.title.ToUpper() 28 '#F2F2F2' 'Bold' $TERM) $w
        $sub = (@($m.artist, $m.album) | Where-Object { $_ }) -join ' / '
        if ($sub) { $items += Clip (T $sub.ToUpper() 20 '#8A8A93' 'Normal' $TERM) $w }
        if ($null -ne $pos) {
            $l.track = Track $w 2 (100 * $pos / $m.duration_s) $bar '#38FFFFFF' 0; $items += $l.track.el
            $l.pct = T '' 18 '#8A8A93' 'Normal' $TERM; $items += $l.pct
        }
    } else {
        $w = [Math]::Min(520, $maxw)
        $head = New-Object Windows.Controls.DockPanel; $head.Width = $w
        $st = T $stateT 18 '#F2F2F2' 'Normal' $TERM; [Windows.Controls.DockPanel]::SetDock($st, 'Right'); $st.HorizontalAlignment = 'Right'
        [void]$head.Children.Add($st); [void]$head.Children.Add((Row @((T 'NOW PLAYING /' 18 '#8A8A93' 'Normal' $TERM), (T $src 18 $AMBER 'Normal' $TERM)) 10))
        $items += $head
        $t = $m.title; if ($m.artist) { $t += ' / ' + $m.artist }
        $items += Clip (T $t.ToUpper() 22 '#F2F2F2' 'Bold' $TERM) $w
        if ($null -ne $pos) {
            $l.both = T '' 18 '#8A8A93' 'Normal' $TERM; $items += $l.both
            $l.track = Track $w 2 (100 * $pos / $m.duration_s) $bar '#38FFFFFF' 0; $items += $l.track.el
        }
    }
    $script:live.music = $l
    $items += (New-MediaControls 'terminal')
    Update-MusicLive
    Col $items 8
}

# ---------- Pills theme ----------

$SPOTS = 'top-left', 'top-middle', 'top-right', 'below-clock', 'middle-left', 'middle-right', 'bottom-left', 'bottom-middle', 'bottom-right'
$PLACE_DEFAULTS = @{ music = 'top-left'; weather = 'top-left'; notifications = 'top-right'; system = 'top-right'; battery = 'top-right'
    claude = 'below-clock'; codex = 'below-clock'; grok = 'below-clock'; tasks = 'bottom-left'; github = 'bottom-right'; streak = 'bottom-left'; meeting = 'bottom-left'; world = 'top-middle' }

function New-Spot([string]$spot, [double]$clockBottom, [double]$SH) {
    $p = New-Object Windows.Controls.StackPanel
    switch ($spot) {
        'top-left' { $p.Orientation = 'Horizontal'; $p.HorizontalAlignment = 'Left'; $p.VerticalAlignment = 'Top'; $p.Margin = '28,24,0,0' }
        'top-right' { $p.Orientation = 'Horizontal'; $p.HorizontalAlignment = 'Right'; $p.VerticalAlignment = 'Top'; $p.Margin = '0,24,28,0' }
        'below-clock' { $p.Orientation = 'Horizontal'; $p.HorizontalAlignment = 'Center'; $p.VerticalAlignment = 'Top'; $p.Margin = "28,$([Math]::Max($SH * 0.37, $clockBottom + 16)),28,0" }
        'middle-left' { $p.HorizontalAlignment = 'Left'; $p.VerticalAlignment = 'Center'; $p.Margin = '28,0,0,0' }
        'middle-right' { $p.HorizontalAlignment = 'Right'; $p.VerticalAlignment = 'Center'; $p.Margin = '0,0,28,0' }
        'bottom-left' { $p.HorizontalAlignment = 'Left'; $p.VerticalAlignment = 'Bottom'; $p.Margin = '28,0,0,28' }
        'bottom-right' { $p.HorizontalAlignment = 'Right'; $p.VerticalAlignment = 'Bottom'; $p.Margin = '0,0,28,28' }
        'top-middle' { $p.Orientation = 'Horizontal'; $p.HorizontalAlignment = 'Center'; $p.VerticalAlignment = 'Top'; $p.Margin = '28,24,28,0' }
        'bottom-middle' { $p.Orientation = 'Horizontal'; $p.HorizontalAlignment = 'Center'; $p.VerticalAlignment = 'Bottom'; $p.Margin = '28,0,28,28' }
    }
    $p
}

function Build-Pills($stage, $c, [double]$SH) {
    $st = $script:state
    $place = @{}; foreach ($k in $PLACE_DEFAULTS.Keys) { $place[$k] = $PLACE_DEFAULTS[$k] }
    if ($st -and $st.place) { foreach ($pr in $st.place.PSObject.Properties) { if ($SPOTS -contains $pr.Value) { $place[$pr.Name] = $pr.Value } } }
    # the home screen's own spots, straight from settings so a change shows within seconds
    foreach ($k in @($place.Keys)) { $v = ([string]$script:S["$($k)_place"]).Trim().ToLowerInvariant(); if ($SPOTS -contains $v) { $place[$k] = $v } }
    $spots = [ordered]@{}
    function Put([string]$key, $el) {
        if ($null -eq $el) { return }
        $spot = $place[$key]; if (-not $spot) { $spot = 'bottom-left' }
        if (-not $spots.Contains($spot)) { $spots[$spot] = New-Spot $spot $c.b $SH }
        $p = $spots[$spot]
        $gap = 10; if (@('below-clock', 'top-middle', 'bottom-middle') -contains $spot) { $gap = 12 }
        if ($p.Children.Count) { if ($p.Orientation -eq 'Horizontal') { $el.Margin = "$gap,0,0,0" } else { $el.Margin = "0,$gap,0,0" } }
        if ($p.Orientation -ne 'Horizontal') { $el.HorizontalAlignment = $p.HorizontalAlignment }
        [void]$p.Children.Add($el)
    }

    # top-middle sits above the clock: only the one-line pill fits there, unless the clock is turned off
    $cardFits = $place['music'] -ne 'top-middle' -or -not (Test-Clock)
    if ($script:media) { $mp = New-MusicPills $(if ((@('card', 'block') -contains [string]$script:S.music_style) -and $cardFits) { 'card' } else { 'pill' }); $mp.Tag = 'music'; Put 'music' $mp }
    if ($st -and $st.weather -and $null -ne $st.weather.temp_c) {
        $w = $st.weather; $lbl = [string]$w.label
        $ic = if ($lbl -match 'rain|drizzle|shower|storm|thunder') { Icon $ICON.rain '#8FD3FF' } elseif ($lbl -match 'clear|sun') { Icon $ICON.sun '#FFD27A' } else { Icon $ICON.cloud '#8FD3FF' }
        $txt = "$([Math]::Round([double]$w.temp_c))$DEG"; if ($lbl) { $txt += " $MID $lbl" }
        Put 'weather' (Pill @($ic, (T $txt)))
    }
    if ($st -and $st.notifications -and $st.notifications.unread -gt 0) {
        $n = $st.notifications
        $items = @((T "$($n.unread) new" 13 '#F2F2F2' 'SemiBold'))
        if ($n.sources) { $items += (T ([string]$n.sources) 13 '#A3A3AC' 'Normal') }
        $np = Pill $items
        # a click opens one pill per app with its latest messages (and closes them again)
        $apps = @($n.apps | Where-Object { $_ })
        if ($apps.Count) {
            $np.Cursor = 'Hand'; $np.ToolTip = $(if ($script:notifOpen) { 'Hide the list' } else { 'Show by app' })
            $np.Add_MouseLeftButtonUp({ $script:notifOpen = -not $script:notifOpen; Build-All })
        }
        if ($script:notifOpen -and $apps.Count) {
            $sum = @(); if ($n.summary) { $sum = @(Pill @((Clip (T ([string]$n.summary) 13 '#F2F2F2' 'Normal') 420))) }   # from the local Ollama
            $col = Col (@($np) + $sum + @(foreach ($a in $apps) {
                $lines = @(Row @((T ([string]$a.name) 13 '#F2F2F2' 'SemiBold'), (T "$($a.count)" 13 '#A3A3AC' 'Medium' $MONO)) 8)
                foreach ($x in @($a.items | Where-Object { $_ })) {
                    $msg = [string]$x.title; if ($x.text) { $msg += " $MID $($x.text)" }
                    $lines += (Clip (T $msg 12 '#A3A3AC' 'Normal') 380)
                }
                $card = Pill @((Col $lines 2)); $card.Height = [double]::NaN; $card.CornerRadius = 14; $card.Padding = '14,8,14,8'; $card
            })) 6
            Put 'notifications' $col
            $ha = $col.HorizontalAlignment; if ($ha -eq 'Stretch') { $ha = 'Right' }
            foreach ($ch in $col.Children) { $ch.HorizontalAlignment = $ha }
        } else { Put 'notifications' $np }
    }
    $sy = $script:sys
    if ($null -ne $sy.cpu -or $null -ne $sy.mem) {
        $items = @()
        if ($null -ne $sy.cpu) { $items += (Icon $ICON.cpu '#F2F2F2' 15); $items += (T "$($sy.cpu)%" 13 '#F2F2F2' 'Medium' $MONO) }
        if ($null -ne $sy.mem) { $items += (Icon $ICON.mem '#F2F2F2' 15); $items += (T "$($sy.mem)%" 13 '#F2F2F2' 'Medium' $MONO) }
        Put 'system' (Pill $items)
    }
    if ($null -ne $sy.battery) {
        $bat = New-Object Windows.Controls.Canvas; $bat.Width = 24; $bat.Height = 16; $bat.VerticalAlignment = 'Center'
        $o = New-Object Windows.Shapes.Rectangle; $o.Width = 21; $o.Height = 10; $o.RadiusX = 2.5; $o.RadiusY = 2.5; $o.Stroke = (B '#F2F2F2'); $o.StrokeThickness = 1.6
        [Windows.Controls.Canvas]::SetTop($o, 3); [void]$bat.Children.Add($o)
        $f = New-Object Windows.Shapes.Rectangle; $f.Width = [Math]::Max(1, 15 * $sy.battery / 100); $f.Height = 5.6; $f.Fill = (B '#F2F2F2'); $f.RadiusX = 1.2; $f.RadiusY = 1.2
        [Windows.Controls.Canvas]::SetLeft($f, 3); [Windows.Controls.Canvas]::SetTop($f, 5.2); [void]$bat.Children.Add($f)
        Put 'battery' (Pill @($bat, (T "$($sy.battery)%" 13 '#F2F2F2' 'Medium' $MONO)))
    }
    if ($st -and $st.llm) {
        foreach ($p in @($st.llm)) {
            if (-not $p) { continue }
            $pv = $PROVIDERS[[string]$p.id]; if (-not $pv) { $pv = @('#3D4450', '#FFFFFF', '#9BA7FF', ([string]$p.name).Substring(0, 1)) }
            $meters = @()
            foreach ($m in @($p.a, $p.b)) {
                if (-not $m -or $null -eq $m.pct) { continue }
                $col = MeterColor $m.pct $pv[2]; $txt = '#F2F2F2'; if ($m.pct -ge 75) { $txt = $col }
                $meters += (Row @((T ([string]$m.label) 11 '#8A8A93' 'Medium' $MONO), (Track 52 5 $m.pct $col).el, (T "$($m.pct)%" 12 $txt 'Medium' $MONO)) 6)
            }
            if (-not $meters.Count) { continue }
            $logo = New-Object Windows.Controls.Border; $logo.Width = 26; $logo.Height = 26; $logo.CornerRadius = 13; $logo.Background = (B $pv[0])
            if ($LOGO_MARKS.ContainsKey([string]$p.id)) { $lt = Glyph $LOGO_MARKS[[string]$p.id] 16 $pv[1] } else { $lt = T $pv[3] 10 $pv[1] 'SemiBold' }
            $lt.HorizontalAlignment = 'Center'; $lt.VerticalAlignment = 'Center'; $logo.Child = $lt
            $png = Join-Path $PSScriptRoot "template\logos\$($p.id).png"
            if (Test-Path $png) { $img = New-Object Windows.Controls.Image; $img.Source = (Get-Picture $png 'logo'); $logo.Child = $img }
            $items = @($logo, (T ([string]$p.name) 13 '#F2F2F2' 'SemiBold'), $meters[0])
            if ($meters.Count -gt 1) { $items += (Box 1 14 '#29FFFFFF'); $items += $meters[1] }
            Put ([string]$p.id) (Pill $items 6)
        }
    }
    if ($st -and $st.tasks -and $null -ne $st.tasks.open) {
        $items = @((Icon $ICON.task '#9BE7C4'), (T "$($st.tasks.open) left" 13 '#F2F2F2' 'SemiBold'))
        if ($st.tasks.next) { $items += (Clip (T "Next: $($st.tasks.next)" 13 '#A3A3AC' 'Normal') 420) }
        $tp = Pill $items
        # a click opens the tasks, each one a pill to tick off (and closes them again)
        $todo = @(); if ($st.tasks.items) { $todo = @($st.tasks.items | Where-Object { (Test-TaskTickable $_) -and -not (Test-TaskDone $_) }) }
        if ($todo.Count) {
            $tp.Cursor = 'Hand'; $tp.ToolTip = $(if ($script:tasksOpen) { 'Hide the list' } else { 'Show tasks to tick off' })
            $tp.Add_MouseLeftButtonUp({ $script:tasksOpen = -not $script:tasksOpen; Build-All })
        }
        if ($script:tasksOpen -and $todo.Count) {
            $col = Col (@($tp) + @(foreach ($x in $todo) { Add-TaskClick (Pill @((New-TickBox '#9BE7C4'), (Clip (T ([string]$x.title) 13 '#F2F2F2' 'Normal') 420))) $x })) 6
            Put 'tasks' $col
            $ha = $col.HorizontalAlignment; if ($ha -eq 'Stretch') { $ha = 'Left' }
            foreach ($ch in $col.Children) { $ch.HorizontalAlignment = $ha }
        } else { Put 'tasks' $tp }
    }
    if ($st -and $st.meeting -and $st.meeting.label) { Put 'meeting' (Pill @((Icon $ICON.cal '#9BA7FF'), (Clip (T ([string]$st.meeting.label)) 420))) }
    # world clocks: the other cities (the clock shows this PC's time), code then time; times tick in Update-Live
    if (Test-Shown $script:S 'world') {
        $away = @(Get-World | Where-Object { -not $_.home })
        if ($away.Count) {
            # two cities, then "+3": a click opens the full list (and closes it again)
            $shown = $away; if (-not $script:worldOpen -and $away.Count -gt 2) { $shown = @($away[0], $away[1]) }
            $items = @(Icon $ICON.globe '#9BA7FF'); $script:live.world = @()
            foreach ($w in $shown) {
                if ($items.Count -gt 1) { $items += (Box 1 14 '#29FFFFFF') }
                $code = [string]$w.code; if (-not $code) { $code = ([string]$w.city).Substring(0, [Math]::Min(3, ([string]$w.city).Length)) }
                $tt = T $w.time 13 '#F2F2F2' 'Medium' $MONO
                $script:live.world += @{ tb = $tt; tz = $w.tz }
                $items += (Row @((T $code 12 '#8A8A93' 'Medium' $MONO), $tt) 6)
            }
            if ($away.Count -gt $shown.Count) { $items += (T "+$($away.Count - $shown.Count)" 12 '#A3A3AC' 'Medium' $MONO) }
            $wp = Pill $items
            if ($away.Count -gt 2) {
                $wp.Cursor = 'Hand'; $wp.ToolTip = $(if ($script:worldOpen) { 'Show fewer' } else { 'Show all cities' })
                $wp.Add_MouseLeftButtonUp({ $script:worldOpen = -not $script:worldOpen; Build-All })
            }
            Put 'world' $wp
        }
    }
    if ($st -and $st.streak -and $st.streak.days -gt 0) {
        $sq = Row @(@($st.streak.week) | ForEach-Object { $b = Box 8 8 '#39D353' 2; $b.Opacity = [Math]::Max(0.15, [Math]::Min(1, [double]$_)); $b }) 2
        $items = @($sq, (T "$($st.streak.days)-day streak"))
        if ($st.github -and $st.github.today -gt 0) { $items += (T "$($st.github.today) today" 13 '#A3A3AC' 'Normal') }
        Put 'streak' (Pill $items)
    }
    if ($st -and $st.github) {
        $g = $st.github; $parts = @()
        foreach ($x in @(@($g.reviews, 'review', 'reviews'), @($g.my_prs, 'open PR', 'open PRs'), @(([int]$g.issues + [int]$g.assigned), 'assigned', 'assigned'))) {
            if ([int]$x[0] -gt 0) { $word = $x[2]; if ([int]$x[0] -eq 1) { $word = $x[1] }; $parts += (T "$($x[0]) $word") }
        }
        $repo = $null; if ($g.ci_repo) { $repo = T (([string]$g.ci_repo) -split '/')[-1] 13 '#A3A3AC' 'Normal' }
        switch ([string]$g.ci) {
            'failing' { $parts += (Row @((T 'CI failing' 13 '#FF8A84'), $repo) 6) }
            'passing' { $parts += (Row @((T 'CI passing' 13 '#9BE7C4'), $repo) 6) }
            'running' { $parts += (Row @((T 'CI running' 13 '#FFD27A'), $repo) 6) }
        }
        if ($parts.Count) {
            $items = @((Icon $ICON.pr '#A371F7')); $i = 0
            foreach ($p in $parts) { if ($i) { $items += (Box 1 14 '#29FFFFFF') }; $items += $p; $i++ }
            Put 'github' (Pill $items)
        }
    }
    # a middle row that would run into the corner pills: centred if it fits, else fitted into the gap between them
    # (the song title shortened), else moved a line down (or up)
    $inf = New-Object Windows.Size ([double]::PositiveInfinity), ([double]::PositiveInfinity)
    foreach ($row in @(@('top-middle', 'top-left', 'top-right'), @('bottom-middle', 'bottom-left', 'bottom-right'))) {
        $mid = $spots[$row[0]]; if (-not $mid) { continue }
        $w2 = @(0.0, 0.0); $tall = 0.0   # corner widths, without their 28 px screen margin
        for ($s = 1; $s -le 2; $s++) { $p = $spots[$row[$s]]; if ($p) { $p.Measure($inf); $w2[$s - 1] = $p.DesiredSize.Width - 28; $tall = [Math]::Max($tall, $p.DesiredSize.Height) } }
        if ($w2[0] -le 0 -and $w2[1] -le 0) { continue }
        $mid.Measure($inf); $need = $mid.DesiredSize.Width - 56
        if ($need -le $SW - 2 * ([Math]::Max($w2[0], $w2[1]) + 28 + 16)) { continue }
        $gap = $SW - $w2[0] - $w2[1] - 2 * 28 - 2 * 16
        $top = $row[0] -eq 'top-middle'
        if ($gap -ge 260) {
            $i = -1; for ($j = 0; $j -lt $mid.Children.Count; $j++) { if ($mid.Children[$j].Tag -eq 'music') { $i = $j } }
            if ($i -ge 0 -and $need -gt $gap) {   # shorten the song title (then the artist); a card becomes the one-line pill
                $t = 220 - ($need - $gap); $a = 140
                if ($t -lt 60) { $a = 140 + $t - 60; $t = 60 }
                $new = New-MusicPills 'pill' $t $a; $new.Tag = 'music'; $new.Margin = $mid.Children[$i].Margin
                $mid.Children.RemoveAt($i); $mid.Children.Insert($i, $new); $mid.Measure($inf); $need = $mid.DesiredSize.Width - 56
            }
            if ($need -le $gap) {
                $l = 28; if ($w2[0] -gt 0) { $l = 28 + $w2[0] + 16 }; $r = 28; if ($w2[1] -gt 0) { $r = 28 + $w2[1] + 16 }
                if ($top) { $mid.Margin = "$l,24,$r,0" } else { $mid.Margin = "$l,0,$r,28" }
                continue
            }
        }
        if ($top) { $mid.Margin = "28,$(24 + $tall + 12),28,0" } else { $mid.Margin = "28,0,28,$(28 + $tall + 12)" }
    }
    foreach ($p in $spots.Values) { [void]$stage.Children.Add($p) }

    # Clock: where Windows draws it on the lock screen
    if (Test-Clock) {
        $time = T '' 148 '#FFFFFF' 'SemiBold' $DISPLAY; $time.HorizontalAlignment = 'Center'; $time.LineStackingStrategy = 'BlockLineHeight'; $time.LineHeight = 160
        $date = T '' 26 '#FFFFFF' 'Medium' $SANS; $date.HorizontalAlignment = 'Center'
        foreach ($t in $time, $date) { $fx = New-Object Windows.Media.Effects.DropShadowEffect; $fx.BlurRadius = 24; $fx.ShadowDepth = 1; $fx.Opacity = 0.55; $fx.Color = [Windows.Media.Colors]::Black; $t.Effect = $fx }
        $box = Col @($time, $date) 0
        Put-Clock $stage $c $box
        $script:live.clock = @{ time = $time; date = $date; dots = $null }
    }
}
function Put-Clock($stage, $c, $content) {
    $g = New-Object Windows.Controls.Grid
    $g.HorizontalAlignment = 'Left'; $g.VerticalAlignment = 'Top'; $g.Margin = "$($c.l),$($c.t),0,0"; $g.Width = $c.r - $c.l; $g.Height = $c.b - $c.t
    $content.HorizontalAlignment = 'Center'; $content.VerticalAlignment = 'Center'
    [void]$g.Children.Add($content); [void]$stage.Children.Add($g)
}

# ---------- Terminal theme ----------

$DOTS = @{
    '0' = '01110,10001,10011,10101,11001,10001,01110'; '1' = '00100,01100,00100,00100,00100,00100,01110'
    '2' = '01110,10001,00001,00010,00100,01000,11111'; '3' = '11110,00001,00001,01110,00001,00001,11110'
    '4' = '00010,00110,01010,10010,11111,00010,00010'; '5' = '11111,10000,11110,00001,00001,10001,01110'
    '6' = '00110,01000,10000,11110,10001,10001,01110'; '7' = '11111,00001,00010,00100,01000,01000,01000'
    '8' = '01110,10001,10001,01110,10001,10001,01110'; '9' = '01110,10001,10001,01111,00001,00010,01100'
    ':' = '0,0,1,0,1,0,0'
}
function New-DotText([string]$text, [double]$cell = 18, [string]$color = '#F2F2F2') {
    $c = New-Object Windows.Controls.Canvas
    $x = 0
    foreach ($ch in $text.ToCharArray()) {
        $rows = ($DOTS[[string]$ch]) -split ','
        if (-not $rows) { continue }
        for ($r = 0; $r -lt $rows.Count; $r++) {
            for ($k = 0; $k -lt $rows[$r].Length; $k++) {
                if ($rows[$r][$k] -ne '1') { continue }
                $d = New-Object Windows.Shapes.Rectangle; $d.Width = $cell - 4; $d.Height = $cell - 4; $d.Fill = (B $color)
                [Windows.Controls.Canvas]::SetLeft($d, $x + $k * $cell); [Windows.Controls.Canvas]::SetTop($d, $r * $cell); [void]$c.Children.Add($d)
            }
        }
        $x += ($rows[0].Length + 1) * $cell
    }
    $c.Width = $x - $cell; $c.Height = 7 * $cell
    $c
}
# Small Terminal list: a header row (left text, right element) then rows of cells @(@{ t; color; w (0 = fill); right }).
function TermList([string]$head, $headRight, $rows, [double]$width) {
    $g = New-Object Windows.Controls.Grid; $g.Width = $width; $g.HorizontalAlignment = 'Left'   # not centered in a wider column
    $cols = $rows[0]
    foreach ($cell in $cols) { $cd = New-Object Windows.Controls.ColumnDefinition; if ($cell.w -gt 0) { $cd.Width = $cell.w } elseif ($cell.w -lt 0) { $cd.Width = 'Auto' }; $g.ColumnDefinitions.Add($cd) }
    $g.RowDefinitions.Add((New-Object Windows.Controls.RowDefinition))
    $h = T $head 16 '#8A8A93' 'Normal' $TERM; [Windows.Controls.Grid]::SetColumnSpan($h, $cols.Count); [void]$g.Children.Add($h)
    if ($headRight) { $headRight.HorizontalAlignment = 'Right'; [Windows.Controls.Grid]::SetColumnSpan($headRight, $cols.Count); [void]$g.Children.Add($headRight) }
    $ri = 1
    foreach ($r in $rows) {
        $g.RowDefinitions.Add((New-Object Windows.Controls.RowDefinition))
        for ($k = 0; $k -lt $r.Count; $k++) {
            $t = T ([string]$r[$k].t) 16 $r[$k].color 'Normal' $TERM; $t.TextTrimming = 'CharacterEllipsis'; $t.Margin = '0,2,10,2'
            if ($r[$k].right) { $t.HorizontalAlignment = 'Right'; $t.Margin = '0,2,0,2' }
            [Windows.Controls.Grid]::SetRow($t, $ri); [Windows.Controls.Grid]::SetColumn($t, $k); [void]$g.Children.Add($t)
        }
        if ($r[0].click) {   # on top of the row: almost clear, so it still catches the click
            $hit = New-Object Windows.Controls.Border; $hit.Background = (B '#01FFFFFF')
            [Windows.Controls.Grid]::SetRow($hit, $ri); [Windows.Controls.Grid]::SetColumnSpan($hit, $r.Count); [void]$g.Children.Add((Add-TaskClick $hit $r[0].click))
        }
        $ri++
    }
    $g
}

function Build-Terminal($stage, $c, [double]$SH) {
    $st = $script:state
    $maxw = [Math]::Max(200, $c.l - 80 - 24)
    # top left: status line, then music
    $bits = @(); $sy = $script:sys
    if ($null -ne $sy.cpu) { $bits += "CPU $($sy.cpu)%" }
    if ($null -ne $sy.mem) { $bits += "MEM $($sy.mem)%" }
    if ($null -ne $sy.battery) { $bits += "BAT $($sy.battery)%" }
    if ($st -and $st.weather -and $null -ne $st.weather.temp_c) { $bits += "$([Math]::Round([double]$st.weather.temp_c))$DEG $($st.weather.label)" }
    $top = @(); $status = @()
    if ($bits.Count) { $status += (Clip (T ($bits -join '  ').ToUpper() 18 '#8A8A93' 'Normal' $TERM) $maxw) }
    $evs = @(); if ($st -and $st.meeting -and $st.meeting.events) { $evs = @($st.meeting.events | Where-Object { $_ }) }
    if (-not $evs.Count -and $st -and $st.meeting -and $st.meeting.label) { $status += (Clip (T ('NEXT  ' + [string]$st.meeting.label).ToUpper() 18 '#8A8A93' 'Normal' $TERM) $maxw) }
    if ($status.Count) { $top += (Col $status 8) }
    if ($script:media) { $top += (New-MusicTerminal $(if (@('card', 'block') -contains [string]$script:S.music_style) { 'block' } else { 'line' }) $maxw) }
    # $ cal: the next three events, NOW in amber with the minutes left
    if ($evs.Count) {
        $rows = @(foreach ($e in $evs) {
            $col = '#8A8A93'; if ($e.tag -eq 'NOW') { $col = $AMBER } elseif (-not $e.tag) { $col = '#F2F2F2' }
            , @(@{ t = $e.tag; color = $col; w = 54 }, @{ t = $e.time; color = $col; w = 60 }, @{ t = ([string]$e.title).ToUpper(); color = $col; w = 0 }, @{ t = $e.left; color = '#8A8A93'; w = -1; right = $true })
        })
        $top += (TermList '$ cal' $null $rows ([Math]::Min(560, $maxw)))
    }
    # $ notify: unread per app, most first
    if ($st -and $st.notifications -and $st.notifications.unread -gt 0) {
        $napps = @($st.notifications.apps | Where-Object { $_ -and $_.count -gt 0 } | Select-Object -First 4)
        $rows = @(foreach ($a in $napps) { , @(@{ t = ([string]$a.name).ToUpper(); color = '#F2F2F2'; w = 0 }, @{ t = [string]$a.count; color = '#F2F2F2'; w = 60; right = $true }) })
        if (-not $rows.Count) { $rows = @(, @(@{ t = ''; color = '#F2F2F2'; w = 0 })) }
        $top += (TermList '$ notify' (T "$($st.notifications.unread) NEW" 16 '#F2F2F2' 'Normal' $TERM) $rows ([Math]::Min(460, $maxw)))
    }
    # the lock picture keeps render.html's edges (72 px from the top, 80 from the bottom), so the live picture
    # lines up with the Edge one; the home screen keeps its own tighter spacing
    $edgeTop = 56; $edgeBottom = 64; if ($script:forLock) { $edgeTop = 72; $edgeBottom = 80 }
    if ($top.Count) { $p = Col $top 28; $p.HorizontalAlignment = 'Left'; $p.VerticalAlignment = 'Top'; $p.Margin = "80,$edgeTop,0,0"; [void]$stage.Children.Add($p) }

    # right column, top right (home screen; the lock screen picture has no clock): dot clock and date, LLM rows, world board
    $cw = 600
    $colItems = @()
    $llmItems = @()
    if ($st -and $st.llm) {
        foreach ($p in @($st.llm)) {
            if (-not $p) { continue }
            $ms = @()
            foreach ($m in @($p.a, $p.b)) {
                if (-not $m -or $null -eq $m.pct) { continue }
                $col = MeterColor $m.pct '#F2F2F2'
                $lbl = ([string]$m.label).ToUpper(); if ($lbl -eq 'WK') { $lbl = '7D' }
                $ms += (Col @((T "$lbl $($m.pct)%" 22 $col 'Normal' $TERM), (Track 110 2 $m.pct $col '#38FFFFFF' 0).el) 5)
            }
            if ($ms.Count) { $r = Row (@((T ([string]$p.name).ToUpper() 22 '#F2F2F2' 'Normal' $TERM)) + $ms) 28; $r.HorizontalAlignment = 'Right'; $llmItems += $r }
        }
    }
    if (Test-Shown $script:S 'world') {
        $world = @(Get-World)
        if ($world.Count) {
            $g = New-Object Windows.Controls.Grid; $g.Width = $cw; $g.Margin = '0,14,0,0'
            $g.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition))   # city fills, then code, time, diff
            foreach ($w in 100, 110, 80) { $cd = New-Object Windows.Controls.ColumnDefinition; $cd.Width = $w; $g.ColumnDefinitions.Add($cd) }
            $rowsData = @(, @('DESTINATION', 'CODE', 'TIME', 'DIFF', '#8A8A93')) + @($world | ForEach-Object { $col = '#F2F2F2'; if ($_.home) { $col = $AMBER }; , @($_.city, $_.code, $_.time, $_.diff, $col) })
            $ri = 0
            foreach ($rd in $rowsData) {
                $g.RowDefinitions.Add((New-Object Windows.Controls.RowDefinition))
                for ($k = 0; $k -lt 4; $k++) {
                    $t = T ([string]$rd[$k]) 20 $rd[4] 'Normal' $TERM; if ($k -eq 3) { $t.HorizontalAlignment = 'Right' }
                    if ($k -eq 2 -and $ri -gt 0) { $script:live.world = @($script:live.world) + @(@{ tb = $t; tz = $world[$ri - 1].tz }) }
                    $t.Margin = '0,2,0,2'; if ($ri -eq 0) { $t.Margin = '0,2,0,10' }
                    [Windows.Controls.Grid]::SetRow($t, $ri); [Windows.Controls.Grid]::SetColumn($t, $k); [void]$g.Children.Add($t)
                }
                $ri++
            }
            $line = Box $cw 1 '#38FFFFFF'; $line.VerticalAlignment = 'Bottom'; $line.Margin = '0,0,0,4'
            [Windows.Controls.Grid]::SetRow($line, 0); [Windows.Controls.Grid]::SetColumnSpan($line, 4); [void]$g.Children.Add($line)
            $colItems += $g
        }
    }
    $clockItems = @()
    if (Test-Clock) {
        $dots = New-Object Windows.Controls.Border; $dots.HorizontalAlignment = 'Right'
        $date = T '' 26 '#F2F2F2' 'Normal' $TERM; $date.HorizontalAlignment = 'Right'; $date.Margin = '0,6,0,8'
        $clockItems = @($dots, $date)
        $script:live.clock = @{ time = $null; date = $date; dots = $dots; last = '' }
    }
    $colTop = $edgeTop
    if ($script:forLock) {
        # the lock picture matches render.html: world board first, then LLM rows, wider and a little lower
        $colItems = @($clockItems) + @($colItems) + @($llmItems)
        $cw = [Math]::Min(780, $SW - 80 - $c.r - 40)
        foreach ($el in $colItems) { if ($el -is [Windows.Controls.Grid]) { $el.Width = $cw } }
    } else { $colItems = @($clockItems) + @($llmItems) + @($colItems) }
    if ($colItems.Count) { $p = Col $colItems 18; $p.HorizontalAlignment = 'Right'; $p.VerticalAlignment = 'Top'; $p.Margin = "0,$colTop,80,0"; $p.Width = $cw; [void]$stage.Children.Add($p) }

    # bottom left: gh status and streak
    $gh = @()
    if ($st -and $st.github) {
        $g = $st.github
        function GhRow($label, $v, $color) { $script:ghRows += (T (($label.PadRight(18)) + $v) 20 $color 'Normal' $TERM) }
        $script:ghRows = @()
        if ($null -ne $g.my_prs) { GhRow 'OPEN PRS' $g.my_prs '#F2F2F2' }
        if ($null -ne $g.assigned) { GhRow 'ASSIGNED' ([int]$g.assigned + [int]$g.issues) '#F2F2F2' }
        if ($null -ne $g.reviews) { GhRow 'REVIEW REQUESTS' $g.reviews $(if ($g.reviews -gt 0) { $AMBER } else { '#F2F2F2' }) }
        $on = ''; if ($g.ci_repo) { $on = ' ' + (([string]$g.ci_repo) -split '/')[-1].ToUpper() }
        switch ([string]$g.ci) { 'failing' { GhRow 'CHECKS' "FAILING$on" $RED } 'passing' { GhRow 'CHECKS' "PASSING$on" '#39D353' } 'running' { GhRow 'CHECKS' "RUNNING$on" $AMBER } }
        if ($null -ne $g.today) { GhRow 'TODAY' "$($g.today) CONTRIBUTIONS" '#F2F2F2' }
        if ($null -ne $g.notifications) { GhRow 'NOTIFICATIONS' $g.notifications '#F2F2F2' }
        if ($null -ne $g.mentions) { GhRow 'MENTIONS' $g.mentions '#F2F2F2' }
        if ($script:ghRows.Count) { $gh += (T '$ gh status' 20 '#8A8A93' 'Normal' $TERM); $gh += $script:ghRows }
    }
    if ($st -and $st.streak -and $st.streak.days -gt 0) {
        $w = [Math]::Min(300, [Math]::Round(200 * [Math]::Min($st.streak.days, 30) / 14))
        $s = Row @((T 'STREAK' 20 '#39D353' 'Normal' $TERM), (Box $w 12 '#39D353'), (T "$($st.streak.days)D" 20 '#39D353' 'Normal' $TERM)) 14
        $s.Margin = '0,10,0,0'; $gh += $s
    }
    if ($gh.Count) { $p = Col $gh 2; $p.HorizontalAlignment = 'Left'; $p.VerticalAlignment = 'Bottom'; $p.Margin = "80,0,0,$edgeBottom"; [void]$stage.Children.Add($p) }

    # bottom right: $ todoist (or $ tasks for tasks.txt), the top three with priority and due day
    if ((Test-Shown $script:S 'tasks') -and $st -and $st.tasks -and $null -ne $st.tasks.open) {
        $tk = $st.tasks
        $items = @(); if ($tk.items) { $items = @($tk.items | Where-Object { $_ -and -not (Test-TaskDone $_) }) } elseif ($tk.next) { $items = @(@{ title = $tk.next }) }
        $pcol = @{ 1 = $RED; 2 = $AMBER; 3 = '#9BA7FF'; 4 = '#8A8A93' }
        $rows = @(foreach ($x in $items) {
            $r = @()
            # [ ] = click the row to tick it off
            if (Test-TaskTickable $x) { $r += @{ t = '[ ]'; color = '#8A8A93'; w = 40; click = $x } }
            if ($null -ne $x.p) { $r += @{ t = "P$($x.p)"; color = $pcol[[int]$x.p]; w = 40 } }
            $r += @{ t = ([string]$x.title).ToUpper(); color = '#F2F2F2'; w = 0 }
            $dc = '#8A8A93'; if ($x.due -eq 'OVERDUE') { $dc = $RED }
            $r += @{ t = $x.due; color = $dc; w = 90; right = $true }
            , $r
        })
        $head = @((T "$($tk.open) LEFT" 16 '#F2F2F2' 'Normal' $TERM))
        if ($null -ne $tk.done) { $head += (T "$($tk.done) DONE" 16 '#39D353' 'Normal' $TERM) }
        $name = '$ tasks'; if ($tk.source -eq 'todoist') { $name = '$ todoist' }
        if ($rows.Count) { $p = TermList $name (Row $head 14) $rows 500 }
        else { $p = Row (@((T $name 16 '#8A8A93' 'Normal' $TERM)) + $head) 14 }
        $p.HorizontalAlignment = 'Right'; $p.VerticalAlignment = 'Bottom'; $p.Margin = "0,0,80,$edgeBottom"; [void]$stage.Children.Add($p)
    }

}

# ---------- widgets window ----------

# The window covers the whole screen; the stage stops where the taskbar starts, and follows it when an
# auto-hide taskbar slides up or away (Update-Taskbar), so bottom widgets and the pet sit just above it.
$scrW = [Windows.SystemParameters]::PrimaryScreenWidth; $scrH = [Windows.SystemParameters]::PrimaryScreenHeight
$pxH = [Windows.Forms.Screen]::PrimaryScreen.Bounds.Height
$script:floor = $scrH * (1 - [LwWin]::TaskbarShare($pxH))   # DIP y where the taskbar starts (screen bottom when hidden)
$SW = 1920.0
$SH = [Math]::Round($SW * $script:floor / $scrW)
$win = New-Object Windows.Window
$win.WindowStyle = 'None'; $win.AllowsTransparency = $true; $win.Background = [Windows.Media.Brushes]::Transparent
$win.ShowInTaskbar = $false; $win.ResizeMode = 'NoResize'; $win.ShowActivated = $false; $win.Title = 'Lock Widgets desktop'
$win.Left = 0; $win.Top = 0; $win.Width = $scrW; $win.Height = $scrH
$stage = New-Object Windows.Controls.Grid
$stage.Width = $SW; $stage.Height = $SH; $stage.VerticalAlignment = 'Top'
$stage.LayoutTransform = New-Object Windows.Media.ScaleTransform ($scrW / $SW), ($scrW / $SW)
function Update-Taskbar {
    $f = $scrH * (1 - [LwWin]::TaskbarShare($pxH))
    if ([Math]::Abs($f - $script:floor) -lt 1) { return }
    $script:floor = $f
    $script:SH = [Math]::Round($SW * $f / $scrW); $stage.Height = $script:SH   # bottom-anchored widgets move with it
}
$win.Content = $stage

function Build-All {
    $stage.Children.Clear()
    $script:live = @{}
    if (-not (Get-SettingBool $script:S.desktop $true)) { return }
    Build-Stage $stage $SH
    Update-Live
}
# Draws the widgets of $script:S's theme onto an empty grid $stg that is 1920 wide and $H tall.
function Build-Stage($stg, [double]$H) {
    $b = $script:S.clock_box; $cb = @(([string]$b) -split ',' | ForEach-Object { Get-SettingNumber $_ -1 })
    if ($cb.Count -ne 4) { $cb = @(38, 9, 62, 29) }
    $c = @{ l = $cb[0] * $SW / 100; t = $cb[1] * $H / 100; r = $cb[2] * $SW / 100; b = $cb[3] * $H / 100 }
    $look = [string]$script:S.theme; if ($Theme) { $look = $Theme }   # not $theme: PowerShell names ignore case
    try {
        if ($look -eq 'terminal') {
            Build-Terminal $stg $c $H
            # no dark card behind Terminal text, so give it a soft shadow to read on any desktop picture
            foreach ($el in $stg.Children) { $fx = New-Object Windows.Media.Effects.DropShadowEffect; $fx.BlurRadius = 10; $fx.ShadowDepth = 0; $fx.Opacity = 0.9; $fx.Color = [Windows.Media.Colors]::Black; $el.Effect = $fx }
        } else { Build-Pills $stg $c $H }
    } catch { Write-DeskLog "drawing failed: $($_.Exception.Message) at line $($_.InvocationInfo.ScriptLineNumber)" }
}
function Update-Live {
    $now = Get-Date
    $cl = $script:live.clock
    if ($cl) {
        if ($cl.time) { $cl.time.Text = $now.ToString('HH:mm', $Inv) }
        if ($cl.dots) { $t = $now.ToString('HH:mm', $Inv); if ($t -ne $cl.last) { $cl.dots.Child = (New-DotText $t); $cl.last = $t } }
        if ($cl.dots) { $cl.date.Text = $now.ToString('ddd dd MMM', $Inv).ToUpper() } else { $cl.date.Text = $now.ToString('dddd, MMMM d', $Inv) }
    }
    foreach ($w in @($script:live.world)) { if ($w -and $w.tb -and $w.tz) { $w.tb.Text = ([TimeZoneInfo]::ConvertTime($now, $w.tz)).ToString('HH:mm', $Inv) } }
    Update-MusicLive
}

# ---------- pet window ----------

$script:pet = $null
function Initialize-Pet {
    $id = ([string]$script:S.pet).Trim(); if (-not $id) { return }
    $dir = Join-Path $Root "pets\$id"; $cfgPath = Join-Path $dir "$id.json"
    if (-not (Test-Path $cfgPath)) { Write-DeskLog "pet '$id' not found"; return }
    $cfg = [IO.File]::ReadAllText($cfgPath) | ConvertFrom-Json
    $fw = [int]$cfg.frame_size[0]; $fh = [int]$cfg.frame_size[1]
    $scale = [double](Get-SettingNumber $script:S.pet_scale 3)
    $frames = @{}
    foreach ($pr in $cfg.states.PSObject.Properties) {
        $file = Join-Path $dir $pr.Value.file
        if (-not (Test-Path $file)) { continue }
        $bmp = New-Object Windows.Media.Imaging.BitmapImage
        $bmp.BeginInit(); $bmp.CacheOption = 'OnLoad'; $bmp.UriSource = New-Object Uri $file; $bmp.EndInit(); $bmp.Freeze()
        $list = @()
        for ($i = 0; $i -lt [int]$pr.Value.frames; $i++) {
            $cr = New-Object Windows.Media.Imaging.CroppedBitmap $bmp, (New-Object Windows.Int32Rect ($i * $fw), 0, $fw, $fh); $cr.Freeze(); $list += $cr
        }
        $frames[$pr.Name] = @{ list = $list; ms = [double]$pr.Value.duration_ms; loop = [bool]$pr.Value.loop }
    }
    if (-not $frames.idle) { Write-DeskLog "pet '$id' has no idle frames"; return }

    $W = 420; $H = [Math]::Ceiling($fh * $scale) + 70
    $pw = New-Object Windows.Window
    $pw.WindowStyle = 'None'; $pw.AllowsTransparency = $true; $pw.Background = [Windows.Media.Brushes]::Transparent
    $pw.ShowInTaskbar = $false; $pw.Topmost = $true; $pw.ResizeMode = 'NoResize'; $pw.ShowActivated = $false; $pw.Width = $W; $pw.Height = $H
    $cv = New-Object Windows.Controls.Canvas; $pw.Content = $cv
    $img = New-Object Windows.Controls.Image; $img.Width = $fw * $scale; $img.Height = $fh * $scale; $img.Stretch = 'Fill'
    [Windows.Media.RenderOptions]::SetBitmapScalingMode($img, 'NearestNeighbor')
    $img.RenderTransformOrigin = '0.5,0.5'; $img.RenderTransform = New-Object Windows.Media.ScaleTransform 1, 1
    $ax = [double]$cfg.anchor[0]; $ay = [double]$cfg.anchor[1]
    [Windows.Controls.Canvas]::SetLeft($img, $W / 2 - ($ax + 0.5) * $scale); [Windows.Controls.Canvas]::SetTop($img, $H - ($ay + 1) * $scale)
    [void]$cv.Children.Add($img)
    $mark = New-Object Windows.Controls.Border; $mark.Width = 22; $mark.Height = 22; $mark.CornerRadius = 7; $mark.Visibility = 'Collapsed'
    $markT = T '' 14 '#1B1530' 'Bold'; $markT.HorizontalAlignment = 'Center'; $mark.Child = $markT
    [Windows.Controls.Canvas]::SetLeft($mark, $W / 2 + 6); [Windows.Controls.Canvas]::SetTop($mark, $H - $fh * $scale - 18); [void]$cv.Children.Add($mark)
    $bubble = New-Object Windows.Controls.Border; $bubble.Padding = '12,7'; $bubble.CornerRadius = 14; $bubble.Background = (B '#17171C')
    $bubble.BorderBrush = (B '#1AFFFFFF'); $bubble.BorderThickness = 1; $bubble.Visibility = 'Collapsed'
    $bubbleT = T '' 13 '#D4D4DA' 'Normal'; $bubble.Child = $bubbleT
    [Windows.Controls.Canvas]::SetTop($bubble, 0); [void]$cv.Children.Add($bubble)

    $script:pet = @{
        win = $pw; img = $img; frames = $frames; native = [string]$cfg.facing; name = [string]$cfg.name; scale = $scale; W = $W; H = $H
        mark = $mark; markT = $markT; bubble = $bubble; bubbleT = $bubbleT
        state = 'idle'; frame = 0; acc = 0.0; until = (Get-Date).AddSeconds(4); x = $scrW * 0.7; target = $null; facing = 'left'
        alerted = @{}; lastDone = $null; speechUntil = [DateTime]::MinValue
    }
    $pw.Add_SourceInitialized({ [LwWin]::ClickThrough((New-Object Windows.Interop.WindowInteropHelper $script:pet.win).Handle) })
    Set-PetState 'idle' 4
}
function Set-PetState([string]$s, [double]$seconds) {
    $p = $script:pet
    if (-not $p.frames[$s]) { $s = 'idle' }
    $p.state = $s; $p.frame = 0; $p.acc = 0.0; $p.until = (Get-Date).AddSeconds($seconds)
    $p.img.Source = $p.frames[$s].list[0]
    $mk = ''; $bg = $AMBER
    switch ($s) { 'sleep' { $mk = 'z'; $bg = '#8B77BF' } 'react' { $mk = '!' } 'happy' { $mk = [string][char]0x2665; $bg = '#FF6FA8' } }
    if ($mk) { $p.markT.Text = $mk; $p.mark.Background = (B $bg); $p.mark.Visibility = 'Visible' } else { $p.mark.Visibility = 'Collapsed' }
}
function Show-Speech([string]$text) {
    $p = $script:pet
    $p.bubbleT.Text = $text; $p.bubble.Visibility = 'Visible'; $p.speechUntil = (Get-Date).AddSeconds(7)
    $p.bubble.Measure([Windows.Size]::new([double]::PositiveInfinity, [double]::PositiveInfinity))
    [Windows.Controls.Canvas]::SetLeft($p.bubble, [Math]::Max(0, $p.W / 2 - $p.bubble.DesiredSize.Width / 2))
}
function Select-PetBehavior {
    $p = $script:pet; $now = Get-Date; $st = $script:state
    # quiet hours: sleep
    $qs = [TimeSpan]::Zero; $qe = [TimeSpan]::Zero
    if ([TimeSpan]::TryParse([string]$script:S.quiet_start, [ref]$qs) -and [TimeSpan]::TryParse([string]$script:S.quiet_end, [ref]$qe)) {
        $t = $now.TimeOfDay
        $quiet = if ($qs -le $qe) { $t -ge $qs -and $t -lt $qe } else { $t -ge $qs -or $t -lt $qe }
        if ($quiet) { Set-PetState 'sleep' 60; return }
    }
    # a usage meter at 90% or more, once per meter per hour
    if ($st -and $st.llm) {
        foreach ($l in @($st.llm)) { foreach ($m in @($l.a, $l.b)) {
            if (-not $m -or $m.pct -lt 90) { continue }
            $k = "$($l.id)$($m.label)"
            if ($p.alerted[$k] -and ($now - $p.alerted[$k]).TotalMinutes -lt 60) { continue }
            $p.alerted[$k] = $now
            Set-PetState 'react' 4
            if (Get-SettingBool $script:S.show_speech $true) { Show-Speech "$($l.name) $($m.label) is at $($m.pct)%" }
            return
        } }
    }
    # a task was ticked off since the last check
    if ($st -and $st.tasks -and $null -ne $st.tasks.done) {
        if ($null -ne $p.lastDone -and [int]$st.tasks.done -gt $p.lastDone) { $p.lastDone = [int]$st.tasks.done; Set-PetState 'happy' 3; return }
        $p.lastDone = [int]$st.tasks.done
    }
    # mix of moods; walks are short strolls so the other animations get screen time
    $r = Get-Random -Maximum 100
    if ($r -lt 20) { Set-PetState 'idle' (Get-Random -Minimum 3 -Maximum 7) }
    elseif ($r -lt 45) {
        $lo = 80; $hi = $scrW - 80
        $dist = Get-Random -Minimum 120 -Maximum 450
        if ((Get-Random -Maximum 2) -eq 0) { $dist = -$dist }
        $tx = $p.x + $dist
        if ($tx -lt $lo -or $tx -gt $hi) { $tx = $p.x - $dist }
        $p.target = [double][Math]::Max($lo, [Math]::Min($hi, $tx))
        Set-PetState 'walk' 30
    }
    elseif ($r -lt 65) { Set-PetState 'sit' (Get-Random -Minimum 5 -Maximum 10) }
    elseif ($r -lt 80 -and $p.frames.play) { Set-PetState 'play' (Get-Random -Minimum 4 -Maximum 7) }
    elseif ($r -lt 92 -and $p.frames.special) { Set-PetState 'special' 4 }
    elseif ($p.frames.sleep) { Set-PetState 'sleep' (Get-Random -Minimum 8 -Maximum 15) }   # short nap
    else { Set-PetState 'idle' 4 }
}
$script:lastPetTick = Get-Date
function Step-Pet {
    $p = $script:pet; if (-not $p) { return }
    $now = Get-Date; $dt = ($now - $script:lastPetTick).TotalMilliseconds; $script:lastPetTick = $now
    if ($dt -gt 500) { $dt = 500 }
    $f = $p.frames[$p.state]
    $p.acc += $dt
    while ($p.acc -ge $f.ms) {
        $p.acc -= $f.ms; $p.frame++
        if ($p.frame -ge $f.list.Count) { if ($f.loop) { $p.frame = 0 } else { $p.frame = $f.list.Count - 1 } }
    }
    $p.img.Source = $f.list[$p.frame]
    if ($p.state -eq 'walk' -and $null -ne $p.target) {
        $speed = 18 * $p.scale   # DIP per second
        $d = $p.target - $p.x
        $p.facing = 'right'; if ($d -lt 0) { $p.facing = 'left' }
        $step = $speed * $dt / 1000
        if ([Math]::Abs($d) -le $step) { $p.x = $p.target; $p.target = $null; $p.until = $now }
        else { $p.x += [Math]::Sign($d) * $step }
    }
    $flip = 1; if ($p.facing -ne $p.native) { $flip = -1 }
    $p.img.RenderTransform.ScaleX = $flip
    $p.win.Left = $p.x - $p.W / 2; $p.win.Top = $script:floor - $p.H
    if ($p.bubble.Visibility -eq 'Visible' -and $now -gt $p.speechUntil) { $p.bubble.Visibility = 'Collapsed' }
    if ($now -ge $p.until) { Select-PetBehavior }
}

# ---------- tray icon ----------

function New-TrayIcon {
    $ico = [Drawing.SystemIcons]::Application
    try { $ico = New-Object Drawing.Icon (Join-Path $PSScriptRoot 'lockwidgets.ico'), ([Windows.Forms.SystemInformation]::SmallIconSize) } catch { }   # the app logo, at the tray's size
    $tray = New-Object Windows.Forms.NotifyIcon
    $tray.Icon = $ico; $tray.Text = 'Lock Widgets'; $tray.Visible = $true
    $menu = New-Object Windows.Forms.ContextMenuStrip
    $miSettings = $menu.Items.Add('Settings...')
    $miSettings.Add_Click({ [void](Start-LwHidden @('-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-File', "`"$(Join-Path $PSScriptRoot 'settings-ui.ps1')`"")) })
    $script:miWidgets = $menu.Items.Add('Hide widgets')
    $script:miWidgets.Add_Click({ if ($win.Visibility -eq 'Visible') { $win.Hide(); $script:miWidgets.Text = 'Show widgets' } else { $win.Show(); [LwWin]::ToBottom((New-Object Windows.Interop.WindowInteropHelper $win).Handle); $script:miWidgets.Text = 'Hide widgets' } })
    $script:miPet = $menu.Items.Add('Hide pet')
    $script:miPet.Add_Click({ if (-not $script:pet) { return }; $script:petHidden = -not $script:petHidden; if ($script:petHidden) { $script:pet.win.Hide(); $script:miPet.Text = 'Show pet' } else { $script:pet.win.Show(); $script:miPet.Text = 'Hide pet' } })
    $miRefresh = $menu.Items.Add('Refresh now')
    $miRefresh.Add_Click({ Start-Collect })
    [void]$menu.Items.Add('-')
    $miQuit = $menu.Items.Add('Quit')
    $miQuit.Add_Click({ Stop-App })
    $tray.ContextMenuStrip = $menu
    $tray.Add_DoubleClick({ [void](Start-LwHidden @('-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-File', "`"$(Join-Path $PSScriptRoot 'settings-ui.ps1')`"")) })
    $tray
}
function Stop-App {
    try { Sync-WallpaperDim $false $dataDir } catch { }   # put the owner's wallpaper back
    try { $script:tray.Visible = $false; $script:tray.Dispose() } catch { }
    [Windows.Application]::Current.Shutdown()
}

# ---------- live lock screen ----------
# The lock picture from the lock settings and output\state.json (update.ps1 -DataOnly keeps it fresh while
# locked), drawn with the same builders as the desktop. Saved as output\lock_<time>.png like render.ps1,
# skipped when it is the same as the last one. -OutFile: save there only, never set the lock screen (tests).
$script:forLock = $false
$script:lockHash = ''
$script:lockWall = @{ key = ''; brush = $null }
function Save-LockShot([string]$statePath, [string]$OutFile = '') {
    if (-not (Test-Path $statePath)) { return }
    $L = Read-Settings $settingsPath
    $lst = [IO.File]::ReadAllText($statePath) | ConvertFrom-Json
    $wPx = 1920; $hPx = 1080; if ($lst.screen -and $lst.screen.w -gt 0 -and $lst.screen.h -gt 0) { $wPx = [int]$lst.screen.w; $hPx = [int]$lst.screen.h }
    # widget_size: a narrower page scaled up to the screen. A local $SW: PowerShell scoping is dynamic, so the
    # builders called from here use it too, and the desktop's own $SW is untouched.
    $zoom = 1.0; if ($lst.screen -and $lst.screen.zoom -gt 0) { $zoom = [double]$lst.screen.zoom }
    $SW = [Math]::Round(1920 / $zoom)
    $LH = [Math]::Round($SW * $hPx / $wPx)   # logical height (PowerShell names ignore case: keep it apart from the pixel sizes)
    $terminal = [string]$L.theme -eq 'terminal'; if ($Theme) { $terminal = $Theme -eq 'terminal' }

    $outer = New-Object Windows.Controls.Grid; $outer.Width = $SW; $outer.Height = $LH; $outer.Background = [Windows.Media.Brushes]::Black
    $wp = [string]$lst.wallpaper
    if ($wp) {
        if ($script:lockWall.key -ne "$wp|$wPx") {   # decode the wallpaper once, not every few seconds
            $script:lockWall = @{ key = "$wp|$wPx"; brush = $null }
            try {
                $bi = New-Object Windows.Media.Imaging.BitmapImage
                $bi.BeginInit(); $bi.CacheOption = 'OnLoad'; $bi.DecodePixelWidth = $wPx; $bi.UriSource = New-Object Uri $wp; $bi.EndInit(); $bi.Freeze()
                $ib = New-Object Windows.Media.ImageBrush $bi; $ib.Stretch = 'UniformToFill'; $ib.Freeze(); $script:lockWall.brush = $ib
            } catch { Write-DeskLog "lock wallpaper: $($_.Exception.Message)" }
        }
        if ($script:lockWall.brush) { $outer.Background = $script:lockWall.brush }
    }
    if ($terminal) { $dim = New-Object Windows.Shapes.Rectangle; $dim.Fill = [Windows.Media.Brushes]::Black; $dim.Opacity = 0.68; [void]$outer.Children.Add($dim) }   # brightness(.32) in render.html
    $g = New-Object Windows.Controls.Grid; $g.Width = $SW; $g.Height = $LH; [void]$outer.Children.Add($g)

    # draw with the lock settings and data, then put the desktop's own back
    $keep = @{ S = $script:S; state = $script:state; media = $script:media; sys = $script:sys; live = $script:live; w = $script:worldOpen; t = $script:tasksOpen; n = $script:notifOpen }
    try {
        $script:forLock = $true; $script:S = $L; $script:state = $lst; $script:live = @{}
        $script:worldOpen = $false; $script:tasksOpen = $false; $script:notifOpen = $false
        if (-not (Test-Shown $L 'music')) { $script:media = $null }
        elseif (-not $script:media -and $lst.media) {
            $at = Get-Date; try { $at = [datetime]$lst.updated_at } catch { }
            $m = $lst.media; $script:media = @{ title = $m.title; artist = $m.artist; album = $m.album; state = $m.state; source = $m.source; brand = $m.brand; position_s = $m.position_s; duration_s = $m.duration_s; art_file = $null; at = $at }
        }
        # CPU, memory, battery: the live values (5 s old at most) when the desktop reads them, else state.json's
        $ls = $keep.sys; if (-not $ls -or $ls.Count -eq 0) { $ls = @{}; if ($lst.system) { $ls = @{ cpu = $lst.system.cpu; mem = $lst.system.mem; battery = $lst.system.battery } } }
        $script:sys = @{}
        if (Test-Shown $L 'system') { $script:sys.cpu = $ls.cpu; $script:sys.mem = $ls.mem }
        if (Test-Shown $L 'battery') { $script:sys.battery = $ls.battery }
        Build-Stage $g $LH
        Update-Live
    } finally {
        $script:forLock = $false; $script:S = $keep.S; $script:state = $keep.state; $script:media = $keep.media; $script:sys = $keep.sys; $script:live = $keep.live
        $script:worldOpen = $keep.w; $script:tasksOpen = $keep.t; $script:notifOpen = $keep.n
    }
    try { Add-LockPet $outer $lst $LH } catch { Write-DeskLog "lock pet: $($_.Exception.Message)" }

    $outer.Measure([Windows.Size]::new($SW, $LH)); $outer.Arrange([Windows.Rect]::new(0, 0, $SW, $LH)); $outer.UpdateLayout()
    $dpi = 96.0 * $wPx / $SW
    $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap $wPx, $hPx, $dpi, $dpi, ([Windows.Media.PixelFormats]::Pbgra32)
    $bmp.Render($outer)
    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder; $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bmp))
    $ms = New-Object IO.MemoryStream; $enc.Save($ms); $bytes = $ms.ToArray(); $ms.Dispose()
    if ($OutFile) { [IO.File]::WriteAllBytes($OutFile, $bytes); return }

    $hash = [BitConverter]::ToString([Security.Cryptography.SHA1]::Create().ComputeHash($bytes))
    if ($hash -eq $script:lockHash) { return }   # same picture: no disk write
    $outDir = Split-Path -Parent $statePath
    $png = Join-Path $outDir ('lock_' + (Get-Date).ToString('yyyyMMdd-HHmmss-fff', $Inv) + '.png')
    [IO.File]::WriteAllBytes($png, $bytes)
    & (Join-Path $PSScriptRoot 'setlock.ps1') -Png $png -Method winrt
    $script:lockHash = $hash
    Get-ChildItem -Path $outDir -Filter 'lock_*.png' | Sort-Object LastWriteTime -Descending | Select-Object -Skip 3 |
        ForEach-Object { Remove-Item -LiteralPath $_.FullName -ErrorAction SilentlyContinue }
}
# The pet as pet.ps1 placed it in state.json (same anchor maths as renderPet in render.html).
# shortcut: no outline, Terminal amber tint, mark or speech bubble; port them from renderPet if the owner misses them
function Add-LockPet($outer, $lst, [double]$H) {
    $p = $lst.pet; if (-not $p -or -not $p.sprite -or -not $p.config) { return }
    $cfg = $p.config; $s8 = $cfg.states.([string]$p.state); if (-not $s8) { return }
    $fw = [int]$cfg.frame_size[0]; $fh = [int]$cfg.frame_size[1]
    $an = @(($fw / 2), ($fh - 1)); if ($cfg.anchor) { $an = @([double]$cfg.anchor[0], [double]$cfg.anchor[1]) }
    $s = [double]$p.scale; if ($s -le 0) { $s = 3 }
    $frame = [Math]::Max(0, [Math]::Min([int]$s8.frames - 1, [int]$p.frame))
    $left = [string]$p.facing -eq 'left'
    $anX = $an[0]; if ($left) { $anX = $fw - 1 - $an[0] }
    $x0 = [Math]::Round([double]$p.x_pct * $SW / 100 - ($anX + 0.5) * $s); $y0 = [Math]::Round([double]$p.y_pct * $H / 100 - ($an[1] + 1) * $s)
    $bi = New-Object Windows.Media.Imaging.BitmapImage
    $bi.BeginInit(); $bi.CacheOption = 'OnLoad'; $bi.UriSource = New-Object Uri ([string]$p.sprite); $bi.EndInit()
    $img = New-Object Windows.Controls.Image; $img.Source = New-Object Windows.Media.Imaging.CroppedBitmap $bi, (New-Object Windows.Int32Rect ($frame * $fw), 0, $fw, $fh)
    $img.Width = $fw * $s; $img.Height = $fh * $s; $img.Stretch = 'Fill'; $img.HorizontalAlignment = 'Left'; $img.VerticalAlignment = 'Top'; $img.Margin = "$x0,$y0,0,0"
    [Windows.Media.RenderOptions]::SetBitmapScalingMode($img, 'NearestNeighbor')
    if ($left) { $img.RenderTransformOrigin = '0.5,0.5'; $img.RenderTransform = New-Object Windows.Media.ScaleTransform -1, 1 }
    [void]$outer.Children.Add($img)
}
# Once a second: while lock_live is on, the PC is locked and the screen is on, a new picture every lock_live seconds,
# and fresh data (update.ps1 -DataOnly) every 2 minutes. LogonUI runs only while the lock screen is up.
$script:lockLastShot = [DateTime]::MinValue; $script:lockLastFeed = [DateTime]::MinValue; $script:lockFeed = $null; $script:lockCspLogged = $false
function Step-LockLive {
    $n = [int](Get-SettingNumber $script:S.lock_live 0)
    if (@(3, 5, 7) -notcontains $n) { return }
    if (-not $script:locked) { $script:lockLastFeed = [DateTime]::MinValue; return }   # unlocked: fresh data at the next lock
    if (-not [LwPower]::DisplayOn) { return }
    if ([string]$script:S.set_method -eq 'csp') {   # csp needs admin; this app runs without it
        if (-not $script:lockCspLogged) { $script:lockCspLogged = $true; Write-DeskLog 'live lock screen needs set_method = winrt' }
        return
    }
    $now = Get-Date
    if (($now - $script:lockLastFeed).TotalMinutes -ge 2 -and -not ($script:lockFeed -and -not $script:lockFeed.HasExited)) {
        $script:lockFeed = Start-LwHidden @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$(Join-Path $PSScriptRoot 'update.ps1')`"", '-DataOnly')
        $script:lockLastFeed = $now
    }
    if (($now - $script:lockLastShot).TotalSeconds -lt $n - 0.5) { return }
    $script:lockLastShot = $now
    Save-LockShot (Join-Path $Root 'output\state.json')
}

# ---------- self test: pictures for checks ----------

if ($SelfTest) {
    Read-State
    if ($script:state -and $script:state.media) {
        $m = $script:state.media
        $script:media = @{ title = $m.title; artist = $m.artist; album = $m.album; state = $m.state; source = $m.source; brand = $m.brand; position_s = $m.position_s; duration_s = $m.duration_s; art_file = $null; at = Get-Date }
    }
    if ($script:state -and $script:state.system) { $script:sys = @{ cpu = $script:state.system.cpu; mem = $script:state.system.mem; battery = $script:state.system.battery } }
    $wall = Join-Path $Root ([string]$script:S.wallpaper)
    if (Test-Path -LiteralPath $wall) { $ib = New-Object Windows.Media.ImageBrush (Get-Picture $wall 'wall' 1920); $ib.Stretch = 'UniformToFill'; $stage.Background = $ib }
    $script:notifOpen = $true   # show the opened notifications list
    Build-All
    $stage.Measure([Windows.Size]::new($SW, $SH)); $stage.Arrange([Windows.Rect]::new(0, 0, $SW, $SH)); $stage.UpdateLayout()
    $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int]$SW), ([int]$SH), 96, 96, ([Windows.Media.PixelFormats]::Pbgra32)
    $bmp.Render($stage)
    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder; $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bmp))
    $fs = [IO.File]::Create($Shot); try { $enc.Save($fs) } finally { $fs.Dispose() }
    Initialize-Pet
    if ($script:pet) {
        foreach ($s in 'walk', 'react') { Set-PetState $s 5; Step-Pet }
        Show-Speech 'Claude 5h is at 91%'
        $pc = $script:pet.win.Content
        $pc.Background = (B '#2A2A33')
        $pc.Measure([Windows.Size]::new($script:pet.W, $script:pet.H)); $pc.Arrange([Windows.Rect]::new(0, 0, $script:pet.W, $script:pet.H)); $pc.UpdateLayout()
        $pb = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int]$script:pet.W), ([int]$script:pet.H), 96, 96, ([Windows.Media.PixelFormats]::Pbgra32)
        $pb.Render($pc)
        $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder; $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($pb))
        $fs = [IO.File]::Create(($Shot -replace '\.png$', '-pet.png')); try { $enc.Save($fs) } finally { $fs.Dispose() }
    }
    Save-LockShot $StatePath ($Shot -replace '\.png$', '-lock.png')
    return
}

# ---------- run ----------

$app = New-Object Windows.Application
$app.ShutdownMode = 'OnExplicitShutdown'
# Not click-through: the music buttons need clicks. Empty (see-through) areas still pass clicks to the desktop.
$win.Add_SourceInitialized({ $h = (New-Object Windows.Interop.WindowInteropHelper $win).Handle; [LwWin]::NoActivate($h); [LwWin]::ToBottom($h) })

Read-State; Update-System; Update-Media
Initialize-Pet
$script:petKey = "$($script:S.pet)|$($script:S.pet_scale)"
$script:petHidden = $false
if (Get-SettingBool $script:S.desktop $true) { $win.Show() }
if ($script:pet -and (Get-SettingBool $script:S.desktop_pet $true)) { $script:pet.win.Show() }
Build-All
$script:tray = New-TrayIcon
# Saved data shows at once; the first collect waits ~45 s so it does not add to the sign-in rush (the timer below starts it)
if (Test-Path (Join-Path $dataDir 'state.json')) { $script:lastCollect = (Get-Date).AddSeconds(-75) } else { Start-Collect }

$script:stamp = @{}
function Get-Stamp([string]$p) { if (Test-Path $p) { (Get-Item $p).LastWriteTimeUtc.Ticks } else { 0 } }
$script:stamp.settings = Get-Stamp $settingsPath; $script:stamp.tasks = Get-Stamp $tasksPath; $script:stamp.state = Get-Stamp (Join-Path $dataDir 'state.json')

$screenW = [Windows.Forms.Screen]::PrimaryScreen.Bounds.Width; $screenH = [Windows.Forms.Screen]::PrimaryScreen.Bounds.Height
$every1 = New-Object Windows.Threading.DispatcherTimer; $every1.Interval = [TimeSpan]::FromSeconds(1)
$every1.Add_Tick({
    try {
        # music every second: a new song, play/pause or a jump in the song shows at once
        $before = ''; if ($script:media) { $before = "$($script:media.title)|$($script:media.artist)|$($script:media.state)|$($script:media.source)" }
        Update-Media
        $after = ''; if ($script:media) { $after = "$($script:media.title)|$($script:media.artist)|$($script:media.state)|$($script:media.source)" }
        if (-not $script:away) { if ($after -ne $before) { Build-All } else { Update-Live } }
        Update-TaskJobs
        # the pet steps aside while a full-screen app (video, game) has the screen
        if (-not $script:away -and $script:pet -and -not $script:petHidden -and (Get-SettingBool $script:S.desktop_pet $true)) {
            if ([LwWin]::FullScreenApp($screenW, $screenH)) { if ($script:pet.win.IsVisible) { $script:pet.win.Hide() } } elseif (-not $script:pet.win.IsVisible) { $script:pet.win.Show() }
        }
    } catch { Write-OnceLog 'tick' $_ }
})
$every5 = New-Object Windows.Threading.DispatcherTimer; $every5.Interval = [TimeSpan]::FromSeconds(5)
$every5.Add_Tick({
    try {
        $s = Get-Stamp $settingsPath; $t = Get-Stamp $tasksPath
        if ($s -ne $script:stamp.settings -or $t -ne $script:stamp.tasks) {
            $script:stamp.settings = $s; $script:stamp.tasks = $t
            $script:S = Get-HomeSettings (Read-Settings $settingsPath)
            if (-not (Get-SettingBool $script:S.desktop $true) -and -not (Get-SettingBool $script:S.desktop_pet $true)) { Stop-App; return }
            if (Get-SettingBool $script:S.desktop $true) { if (-not $win.IsVisible) { $win.Show() } } else { $win.Hide() }
            # another pet or size picked: swap the pet window
            $pk = "$($script:S.pet)|$($script:S.pet_scale)"
            if ($pk -ne $script:petKey) {
                $script:petKey = $pk
                if ($script:pet) { $script:pet.win.Close(); $script:pet = $null }
                Initialize-Pet
            }
            if ($script:pet) { if ((Get-SettingBool $script:S.desktop_pet $true) -and -not $script:petHidden) { $script:pet.win.Show() } else { $script:pet.win.Hide() } }
            Start-Collect
        }
        $st = Get-Stamp (Join-Path $dataDir 'state.json')
        if ($st -ne $script:stamp.state) { $script:stamp.state = $st; Read-State }
        if (((Get-Date) - $script:lastCollect).TotalMinutes -ge 2) { Start-Collect }
        Update-System   # music is read every second (see above)
        # Terminal on the home screen: darker wallpaper, like the lock screen picture
        try { Sync-WallpaperDim ((Get-SettingBool $script:S.desktop $true) -and [string]$script:S.theme -eq 'terminal') $dataDir } catch { Write-OnceLog 'dim' $_ }
        if (-not $script:away) {   # nobody sees the desktop while locked or with the screen off
            Build-All
            if ($win.IsVisible) { [LwWin]::ToBottom((New-Object Windows.Interop.WindowInteropHelper $win).Handle) }
        }
    } catch { Write-DeskLog "refresh failed: $($_.Exception.Message)" }
})
$petTimer = New-Object Windows.Threading.DispatcherTimer; $petTimer.Interval = [TimeSpan]::FromMilliseconds(50)
$script:errSeen = @{}
function Write-OnceLog([string]$where, $err) { $k = "$where|$($err.Exception.Message)"; if (-not $script:errSeen[$k]) { $script:errSeen[$k] = $true; Write-DeskLog "$where failed: $($err.Exception.Message) (line $($err.InvocationInfo.ScriptLineNumber))" } }
$petTimer.Add_Tick({ if ($script:away) { return }; try { Step-Pet } catch { Write-OnceLog 'pet' $_ } })
# the taskbar, ten times a second: an auto-hide taskbar slides in about a fifth of a second
$barTimer = New-Object Windows.Threading.DispatcherTimer; $barTimer.Interval = [TimeSpan]::FromMilliseconds(100)
$barTimer.Add_Tick({ if ($script:away) { return }; try { Update-Taskbar } catch { Write-OnceLog 'taskbar' $_ } })
$lockTimer = New-Object Windows.Threading.DispatcherTimer; $lockTimer.Interval = [TimeSpan]::FromSeconds(1)
# Once a second: locked (LogonUI runs only while the lock screen is up) or screen off = away: the desktop stops
# drawing and the pet rests until the owner is back.
$script:locked = $false; $script:away = $false
$lockTimer.Add_Tick({
    try {
        $was = $script:away
        $script:locked = [bool](Get-Process LogonUI -ErrorAction SilentlyContinue)
        $script:away = $script:locked -or -not [LwPower]::DisplayOn
        if ($was -and -not $script:away) { $script:lastPetTick = Get-Date; Build-All }   # back: show what changed meanwhile
        Step-LockLive
    } catch { Write-OnceLog 'live lock' $_ }
})
try { [LwPower]::Start() } catch { Write-DeskLog "display listener: $($_.Exception.Message)" }   # without it, assume the screen is on
$every1.Start(); $every5.Start(); $barTimer.Start(); $petTimer.Start(); $lockTimer.Start()   # the pet tick skips while there is no pet
Write-DeskLog 'started'
[void]$app.Run()
