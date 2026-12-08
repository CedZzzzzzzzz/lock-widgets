param([Parameter(Mandatory=$true)][string]$Manifest)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.IO.Compression.FileSystem
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System;
using System.IO;
using System.Drawing;
using System.Drawing.Imaging;
using System.Collections.Generic;
public static class SpritePack {
 public static Color[] Pal;
 public static int Index(Color c) {if(c.A<128)return 0; int best=1,dist=int.MaxValue; for(int i=1;i<Pal.Length;i++){int d=(c.R-Pal[i].R)*(c.R-Pal[i].R)+(c.G-Pal[i].G)*(c.G-Pal[i].G)+(c.B-Pal[i].B)*(c.B-Pal[i].B); if(d<dist){best=i;dist=d;}}return best;}
 public static void Convert(string source,string output,int count,int height,int duration,bool loop,int size) {
  using(var src=new Bitmap(source)) {
   var bounds=new Rectangle[count]; var centers=new double[count]; double scale=100;
   for(int f=0;f<count;f++) {
    int x0=f*src.Width/count,x1=(f+1)*src.Width/count,l=x1,r=x0,t=src.Height,b=0;
    for(int y=0;y<src.Height;y++)for(int x=x0;x<x1;x++)if(src.GetPixel(x,y).A>=128){l=Math.Min(l,x);r=Math.Max(r,x);t=Math.Min(t,y);b=Math.Max(b,y);}
    if(r<l)throw new Exception("Empty frame");
    bounds[f]=Rectangle.FromLTRB(l,t,r+1,b+1);
    int fl=r,fr=l;
    for(int y=Math.Max(t,b-(b-t)/30);y<=b;y++)for(int x=l;x<=r;x++)if(src.GetPixel(x,y).A>=128){fl=Math.Min(fl,x);fr=Math.Max(fr,x);}
    centers[f]=(fl+fr)/2.0;
    scale=Math.Min(scale,Math.Min(height/(double)(b-t+1),Math.Min((size/2.0-2.5)/(centers[f]-l+0.5),(size/2.0-3)/(r-centers[f]+0.5))));
   }
   var frames=new List<byte[]>();
   using(var strip=new Bitmap(count*size,size,PixelFormat.Format32bppArgb)) {
    for(int f=0;f<count;f++) {
     byte[] pixels=new byte[size*size]; var box=bounds[f];
     for(int y=0;y<size;y++)for(int x=0;x<size;x++) {
      int sx=(int)Math.Round(centers[f]+(x-(size/2))/scale),sy=(int)Math.Floor(box.Bottom-((size-1)-y+0.5)/scale);
      int p=(sx>=box.Left && sx<box.Right && sy>=box.Top && sy<box.Bottom)?Index(src.GetPixel(sx,sy)):0;
      pixels[y*size+x]=(byte)p;
     }
     int footLeft=size,footRight=-1;
     for(int x=0;x<size;x++)if(pixels[(size-1)*size+x]!=0){footLeft=Math.Min(footLeft,x);footRight=Math.Max(footRight,x);}
     if(footRight<0)throw new Exception("No baseline contact");
     int shift=(size/2)-(footLeft+footRight)/2;
     byte[] aligned=new byte[size*size];
     for(int y=0;y<size;y++)for(int x=0;x<size;x++)if(pixels[y*size+x]!=0){int nx=x+shift;if(nx<0||nx>=size)throw new Exception("Anchor alignment would clip artwork");aligned[y*size+nx]=pixels[y*size+x];}
     pixels=aligned;
     for(int y=0;y<size;y++)for(int x=0;x<size;x++)strip.SetPixel(f*size+x,y,Pal[pixels[y*size+x]]);
     frames.Add(pixels);
    }
    strip.Save(output,ImageFormat.Png);
   }
   Gif(Path.Combine(Path.GetDirectoryName(output),"preview",Path.GetFileNameWithoutExtension(output)+".gif"),frames,duration,loop,size);
  }
 }
 static void Gif(string path,List<byte[]> frames,int duration,bool loop,int size) {
  using(var w=new BinaryWriter(File.Create(path))) {
   w.Write(System.Text.Encoding.ASCII.GetBytes("GIF89a")); w.Write((ushort)(size*4));w.Write((ushort)(size*4));w.Write((byte)0xF3);w.Write((byte)0);w.Write((byte)0);
   foreach(var c in Pal){w.Write(c.R);w.Write(c.G);w.Write(c.B);}
   for(int i=Pal.Length;i<16;i++)w.Write(new byte[]{0,0,0});
   if(loop){w.Write(new byte[]{0x21,0xFF,11});w.Write(System.Text.Encoding.ASCII.GetBytes("NETSCAPE2.0"));w.Write(new byte[]{3,1,0,0,0});}
   foreach(var frame in frames) {
    w.Write(new byte[]{0x21,0xF9,4,9});w.Write((ushort)(duration/10));w.Write(new byte[]{0,0,0x2C});w.Write((ushort)0);w.Write((ushort)0);w.Write((ushort)(size*4));w.Write((ushort)(size*4));w.Write((byte)0);w.Write((byte)4);
    // Clear before each literal keeps GIF LZW codes at five bits.
    var data=new List<byte>();int bits=0,used=0;
    for(int y=0;y<size*4;y++)for(int x=0;x<size*4;x++) {bits|=(16 | (frame[(y/4)*size+x/4]<<5))<<used;used+=10;while(used>=8){data.Add((byte)(bits&255));bits>>=8;used-=8;}}
    bits|=17<<used;used+=5;while(used>0){data.Add((byte)(bits&255));bits>>=8;used-=8;}
    for(int p=0;p<data.Count;p+=255){int n=Math.Min(255,data.Count-p);w.Write((byte)n);w.Write(data.GetRange(p,n).ToArray());}w.Write((byte)0);
   }
   w.Write((byte)0x3B);
  }
 }
}
'@
$manifestPath = (Resolve-Path -LiteralPath $Manifest).Path
$work = Split-Path -Parent $manifestPath
$pet = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
$root = Split-Path -Parent $PSScriptRoot
$out = Join-Path $root ('pets/' + $pet.id)
New-Item -ItemType Directory -Force (Join-Path $out 'preview') | Out-Null
[SpritePack]::Pal = @([System.Drawing.Color]::Transparent) + @($pet.palette | ForEach-Object { [System.Drawing.ColorTranslator]::FromHtml($_) })
if ([SpritePack]::Pal.Count -gt 16) { throw 'At most 15 opaque colors plus transparency are supported.' }
$config = Get-Content (Join-Path $root 'pets/nyx/nyx.json') -Raw | ConvertFrom-Json
$config.id = $pet.id
$config.name = $pet.name
$config.type = $pet.type
$config.frame_size = @($pet.size,$pet.size)
$config.anchor = @(($pet.size/2),($pet.size-1))
$config.palette = $pet.palette
foreach($state in $config.states.PSObject.Properties) {
 $name = $state.Name
 $s = $state.Value
 $s.file = $pet.id + '_' + $name + '.png'
 $height = if($name -eq 'sleep'){[int]($pet.size * 0.55)}else{$pet.size-3}
 if($pet.PSObject.Properties.Name -contains 'heights' -and $pet.heights.PSObject.Properties.Name -contains $name){$height=$pet.heights.$name}
 try { [SpritePack]::Convert((Join-Path $work $pet.sources.$name),(Join-Path $out $s.file),$s.frames,$height,$s.duration_ms,$s.loop,$pet.size) }
 catch { throw ($name + ': ' + $_.Exception.Message) }
}
[IO.File]::WriteAllText((Join-Path $out ($pet.id+'.json')),($config | ConvertTo-Json -Depth 8),(New-Object Text.UTF8Encoding $false))
$panel = 64 + 8*$pet.size*2
$rowHeight = $pet.size*2+4
$sheet = New-Object System.Drawing.Bitmap(($panel*2),($rowHeight*10))
$g = [System.Drawing.Graphics]::FromImage($sheet)
$g.Clear([System.Drawing.Color]::FromArgb(225,225,232))
$dark = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(24,24,32))
$g.FillRectangle($dark,$panel,0,$panel,($rowHeight*10))
$g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
$g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::Half
$font = New-Object System.Drawing.Font('Arial',9)
$row=0
foreach($state in $config.states.PSObject.Properties) {
 $im=[System.Drawing.Image]::FromFile((Join-Path $out $state.Value.file))
 foreach($left in @(0,$panel)) {
  $brush=if($left -eq 0){[System.Drawing.Brushes]::Black}else{[System.Drawing.Brushes]::White}
  $g.DrawString($state.Name,$font,$brush,$left,($row*$rowHeight))
  $dest=New-Object System.Drawing.Rectangle(($left+64),($row*$rowHeight),($im.Width*2),($pet.size*2))
  $g.DrawImage($im,$dest,0,0,$im.Width,$pet.size,[System.Drawing.GraphicsUnit]::Pixel)
 }
 $im.Dispose()
 $row++
}
$sheet.Save((Join-Path $work 'review.png'),[System.Drawing.Imaging.ImageFormat]::Png)
$font.Dispose(); $dark.Dispose(); $g.Dispose(); $sheet.Dispose()
Write-Output ('Exported '+$pet.name+' to '+$out)
