# Generates the Android launcher icons and splash mark from the Cinder mark.
# Run from the app folder:  powershell -File tool\make_icons.ps1 -Source <mark.png>
param([Parameter(Mandatory)][string]$Source)
Add-Type -AssemblyName System.Drawing
$res = Join-Path $PSScriptRoot '..\android\app\src\main\res'
$ground = [System.Drawing.ColorTranslator]::FromHtml('#120A0A')
$mark = [System.Drawing.Image]::FromFile((Resolve-Path $Source))

function New-Canvas([int]$size) {
  $bmp = New-Object System.Drawing.Bitmap $size, $size
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.SmoothingMode = 'AntiAlias'; $g.InterpolationMode = 'HighQualityBicubic'
  $g.PixelOffsetMode = 'HighQuality'; $g.CompositingQuality = 'HighQuality'
  return @($bmp, $g)
}
function Draw-Mark($g, [int]$size, [double]$scale) {
  $s = $size * $scale; $o = ($size - $s) / 2
  $g.DrawImage($mark, [single]$o, [single]$o, [single]$s, [single]$s)
}
function Save-Png($bmp, $g, $path) {
  New-Item -ItemType Directory -Force (Split-Path $path) | Out-Null
  $g.Dispose(); $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
}
function Add-Glow($g, [int]$size) {
  $path = New-Object System.Drawing.Drawing2D.GraphicsPath
  $path.AddEllipse([single]($size*-0.1), [single]($size*0.35), [single]($size*1.2), [single]($size*0.9))
  $br = New-Object System.Drawing.Drawing2D.PathGradientBrush $path
  $br.CenterColor = [System.Drawing.Color]::FromArgb(70, 255, 106, 43)
  $br.SurroundColors = @([System.Drawing.Color]::FromArgb(0, 255, 106, 43))
  $g.FillPath($br, $path)
}

$legacy = @{ mdpi = 48; hdpi = 72; xhdpi = 96; xxhdpi = 144; xxxhdpi = 192 }
foreach ($d in $legacy.Keys) {
  $n = $legacy[$d]
  foreach ($round in $false, $true) {
    $bmp, $g = New-Canvas $n
    $r = if ($round) { $n } else { $n * 0.44 }
    $p = New-Object System.Drawing.Drawing2D.GraphicsPath
    $p.AddArc(0, 0, $r, $r, 180, 90); $p.AddArc($n - $r, 0, $r, $r, 270, 90)
    $p.AddArc($n - $r, $n - $r, $r, $r, 0, 90); $p.AddArc(0, $n - $r, $r, $r, 90, 90)
    $p.CloseFigure()
    $g.SetClip($p); $g.Clear($ground); Add-Glow $g $n; Draw-Mark $g $n 1.18; $g.ResetClip()
    $name = if ($round) { 'ic_launcher_round.png' } else { 'ic_launcher.png' }
    Save-Png $bmp $g (Join-Path $res "mipmap-$d\$name")
  }
}
$adaptive = @{ mdpi = 108; hdpi = 162; xhdpi = 216; xxhdpi = 324; xxxhdpi = 432 }
foreach ($d in $adaptive.Keys) {
  $n = $adaptive[$d]
  $bmp, $g = New-Canvas $n
  Draw-Mark $g $n 0.98
  Save-Png $bmp $g (Join-Path $res "mipmap-$d\ic_launcher_foreground.png")
}
$bmp, $g = New-Canvas 512
Draw-Mark $g 512 1.0
Save-Png $bmp $g (Join-Path $res 'drawable-nodpi\splash_mark.png')
$mark.Dispose()
'icons written'
