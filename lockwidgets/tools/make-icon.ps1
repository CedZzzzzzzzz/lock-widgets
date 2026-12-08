# Dev only: draws the Lock Widgets logo ("Pill stack", design canvas Logo page, option D) into app\lockwidgets.ico.
# Sizes 16-256, each drawn at its own size (not scaled down) so the small ones stay sharp. Run with Windows PowerShell.
param([string]$Out = (Join-Path (Split-Path -Parent $PSScriptRoot) 'app\lockwidgets.ico'))
Add-Type -AssemblyName System.Drawing

function New-RoundRect([double]$x, [double]$y, [double]$w, [double]$h, [double]$r) {
    $p = New-Object Drawing.Drawing2D.GraphicsPath
    $d = [Math]::Min(2 * $r, [Math]::Min($w, $h))
    $p.AddArc($x, $y, $d, $d, 180, 90); $p.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
    $p.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90); $p.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
    $p.CloseFigure(); $p
}

# The 64-unit design: x, y, w, h, radius, colour
$shapes = @(
    @(0, 0, 64, 64, 14, '#121216'),
    @(11, 13, 42, 11, 5.5, '#2E2E37'), @(16, 17.5, 20, 2, 1, '#D97757'),
    @(11, 27, 32, 11, 5.5, '#F2F2F2'),
    @(11, 41, 42, 11, 5.5, '#2E2E37'), @(16, 45.5, 27, 2, 1, '#F0A030')
)

function New-LogoPng([int]$size) {
    $bmp = New-Object Drawing.Bitmap $size, $size
    $g = [Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'; $g.PixelOffsetMode = 'HighQuality'
    $k = $size / 64.0
    foreach ($s in $shapes) {
        # meters stay at least 1 px tall at 16 px
        $h = [Math]::Max($s[3] * $k, 1.0)
        $path = New-RoundRect ($s[0] * $k) ($s[1] * $k) ($s[2] * $k) $h ($s[4] * $k)
        $g.FillPath((New-Object Drawing.SolidBrush ([Drawing.ColorTranslator]::FromHtml($s[5]))), $path)
    }
    $g.Dispose()
    $ms = New-Object IO.MemoryStream
    if ($size -ge 256) { $bmp.Save($ms, [Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose(); return , $ms.ToArray() }
    # Below 256: a 32-bit DIB entry. .NET's Drawing.Icon (the tray icon) misreads small PNG entries.
    $w = New-Object IO.BinaryWriter $ms
    $w.Write([uint32]40); $w.Write([int32]$size); $w.Write([int32]($size * 2)); $w.Write([uint16]1); $w.Write([uint16]32)
    $w.Write([uint32]0); $w.Write([uint32]0); $w.Write([int32]0); $w.Write([int32]0); $w.Write([uint32]0); $w.Write([uint32]0)
    for ($y = $size - 1; $y -ge 0; $y--) {
        for ($x = 0; $x -lt $size; $x++) { $c = $bmp.GetPixel($x, $y); $w.Write([byte]$c.B); $w.Write([byte]$c.G); $w.Write([byte]$c.R); $w.Write([byte]$c.A) }
    }
    $maskRow = [int]([Math]::Ceiling($size / 32.0) * 4)   # AND mask: all zero, alpha does the work
    $w.Write((New-Object byte[] ($maskRow * $size)))
    $w.Flush(); $bmp.Dispose()
    , $ms.ToArray()
}

# ICO: DIB entries up to 64 px, a PNG entry at 256
$sizes = 16, 20, 24, 32, 40, 48, 64, 256
$pngs = @($sizes | ForEach-Object { , (New-LogoPng $_) })
$ms = New-Object IO.MemoryStream; $w = New-Object IO.BinaryWriter $ms
$w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]$sizes.Count)
$offset = 6 + 16 * $sizes.Count
for ($i = 0; $i -lt $sizes.Count; $i++) {
    $s = $sizes[$i]; $b = [byte]($s % 256)   # 256 is written as 0
    $w.Write($b); $w.Write($b); $w.Write([byte]0); $w.Write([byte]0)
    $w.Write([uint16]1); $w.Write([uint16]32); $w.Write([uint32]$pngs[$i].Length); $w.Write([uint32]$offset)
    $offset += $pngs[$i].Length
}
foreach ($p in $pngs) { $w.Write($p) }
$w.Flush(); [IO.File]::WriteAllBytes($Out, $ms.ToArray())
Write-Host "Wrote $Out"
