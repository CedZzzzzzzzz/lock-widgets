# Darkens the desktop wallpaper while the home screen uses the Terminal theme, like the lock screen picture.
# A dark window over the desktop would also darken the icons and block clicks, so instead the desktop gets a
# darkened copy of the owner's wallpaper; the original is remembered and put back when the dim is not wanted.
# Used by desktop.ps1 (every few seconds) and uninstall.ps1 (put back). Dot-source it. PowerShell 5.1 compatible.

if (-not ('LwWall' -as [type])) {
    Add-Type -TypeDefinition @'
using System.Runtime.InteropServices;
public static class LwWall {
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool SystemParametersInfo(int a, int b, string c, int d);
    // SPI_SETDESKWALLPAPER, saved to the profile and announced to other apps
    public static bool Set(string path) { return SystemParametersInfo(20, 0, path, 3); }
}
'@
}

function Get-DeskWallpaper { [string](Get-ItemProperty 'HKCU:\Control Panel\Desktop' -Name WallPaper -ErrorAction SilentlyContinue).WallPaper }

# $want: dim on or off. $dir: where the dimmed copy and the original's path are kept.
function Sync-WallpaperDim([bool]$want, [string]$dir, [double]$brightness = 0.32) {
    $dim = Join-Path $dir 'home_dim.jpg'
    $note = Join-Path $dir 'wallpaper_original.txt'
    $cur = Get-DeskWallpaper
    $isDim = $cur -and ([IO.Path]::GetFullPath($cur) -eq [IO.Path]::GetFullPath($dim))
    if (-not $want) {
        if ($isDim -and (Test-Path -LiteralPath $note)) {
            $orig = ([IO.File]::ReadAllText($note)).Trim()
            [void][LwWall]::Set($orig)   # a blank original means a plain colour background
            Remove-Item -LiteralPath $note -ErrorAction SilentlyContinue
        }
        return
    }
    if ($isDim) { return }
    # a picture desktop only (a slideshow or plain colour has no single file to darken)
    if (-not $cur -or -not (Test-Path -LiteralPath $cur)) { return }
    Add-Type -AssemblyName System.Drawing
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
    $src = [Drawing.Image]::FromFile($cur)
    try {
        $bmp = New-Object Drawing.Bitmap $src.Width, $src.Height
        $g = [Drawing.Graphics]::FromImage($bmp)
        $m = New-Object Drawing.Imaging.ColorMatrix
        $m.Matrix00 = $brightness; $m.Matrix11 = $brightness; $m.Matrix22 = $brightness
        $ia = New-Object Drawing.Imaging.ImageAttributes; $ia.SetColorMatrix($m)
        $g.DrawImage($src, (New-Object Drawing.Rectangle 0, 0, $src.Width, $src.Height), 0, 0, $src.Width, $src.Height, 'Pixel', $ia)
        $g.Dispose()
    } finally { $src.Dispose() }
    $jpg = [Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' }
    $ep = New-Object Drawing.Imaging.EncoderParameters 1
    $ep.Param[0] = New-Object Drawing.Imaging.EncoderParameter ([Drawing.Imaging.Encoder]::Quality), 92L
    $bmp.Save($dim, $jpg, $ep); $bmp.Dispose()
    [IO.File]::WriteAllText($note, $cur, (New-Object Text.UTF8Encoding $false))
    [void][LwWall]::Set($dim)
}
