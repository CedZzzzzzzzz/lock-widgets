$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.IO.Compression.FileSystem
$root = Split-Path -Parent $PSScriptRoot
$work = Join-Path $PSScriptRoot 'artwork'
$ids = @('nyx','byte','drako','kitsu','mochi','spectre','bun','glitch')
$sheet = New-Object System.Drawing.Bitmap(1024,384)
$g = [System.Drawing.Graphics]::FromImage($sheet)
$g.Clear([System.Drawing.Color]::FromArgb(225,225,232))
$g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
$g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::Half
$dark = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(24,24,32))
$font = New-Object System.Drawing.Font('Arial',12)
for($i=0;$i -lt $ids.Count;$i++) {
 $id = $ids[$i]
 $pet = Join-Path $root ('pets/'+$id)
 $config = Get-Content (Join-Path $pet ($id+'.json')) -Raw | ConvertFrom-Json
 $size = [int]$config.frame_size[0]
 $x = ($i%4)*256
 $y = [Math]::Floor($i/4)*192
 $g.FillRectangle($dark,($x+128),$y,128,192)
 $g.DrawString($config.name,$font,[System.Drawing.Brushes]::Black,($x+8),($y+8))
 $g.DrawString($config.name,$font,[System.Drawing.Brushes]::White,($x+136),($y+8))
 $im=[System.Drawing.Image]::FromFile((Join-Path $pet ($id+'_idle.png')))
 foreach($left in @(0,128)) {
  $dest=New-Object System.Drawing.Rectangle(($x+$left+64-$size),($y+160-$size*2),($size*2),($size*2))
  $g.DrawImage($im,$dest,0,0,$size,$size,[System.Drawing.GraphicsUnit]::Pixel)
 }
 $im.Dispose()
}
$sheet.Save((Join-Path $work 'all-pets-preview.png'),[System.Drawing.Imaging.ImageFormat]::Png)
$g.Dispose(); $font.Dispose(); $dark.Dispose(); $sheet.Dispose()
$zip = Join-Path $work 'pet-sprite-packs.zip'
if(Test-Path $zip){Remove-Item -LiteralPath $zip}
[IO.Compression.ZipFile]::CreateFromDirectory((Join-Path $root 'pets'),$zip,[IO.Compression.CompressionLevel]::Optimal,$true)
Write-Output $zip
