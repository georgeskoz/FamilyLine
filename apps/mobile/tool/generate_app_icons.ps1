Add-Type -AssemblyName System.Drawing

$ErrorActionPreference = "Stop"

$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
if (-not (Test-Path (Join-Path $root "apps\mobile"))) {
  $root = "D:\Family Files\Family Files"
}

$sourceCandidates = @(
  "C:\Users\user\.cursor\projects\d-Family-Files-Family-Files\assets\c__Users_user_AppData_Roaming_Cursor_User_workspaceStorage_f8d4b16fab64b636fd51c2acfab01a0d_images_Gemini_Generated_Image_wc0cnswc0cnswc0c-3548931a-7c43-4005-86b7-1d292e968b0e.png",
  (Join-Path $root "apps\mobile\assets\images\app_icon.png")
)

$sourcePath = $sourceCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $sourcePath) {
  throw "Could not find the app icon source image."
}

$masterDir = Join-Path $root "apps\mobile\assets\images"
New-Item -ItemType Directory -Force -Path $masterDir | Out-Null
$masterPath = Join-Path $masterDir "app_icon.png"

function Get-ColorDistance([System.Drawing.Color]$a, [System.Drawing.Color]$b) {
  $dr = [int]$a.R - [int]$b.R
  $dg = [int]$a.G - [int]$b.G
  $db = [int]$a.B - [int]$b.B
  return [Math]::Sqrt(($dr * $dr) + ($dg * $dg) + ($db * $db))
}

function Get-ContentBounds([System.Drawing.Bitmap]$bitmap) {
  $pad = $bitmap.GetPixel(2, 2)
  $threshold = 28
  $minX = $bitmap.Width
  $minY = $bitmap.Height
  $maxX = -1
  $maxY = -1
  $step = [Math]::Max(1, [int][Math]::Floor($bitmap.Width / 400))
  for ($y = 0; $y -lt $bitmap.Height; $y += $step) {
    for ($x = 0; $x -lt $bitmap.Width; $x += $step) {
      if ((Get-ColorDistance $bitmap.GetPixel($x, $y) $pad) -gt $threshold) {
        if ($x -lt $minX) { $minX = $x }
        if ($y -lt $minY) { $minY = $y }
        if ($x -gt $maxX) { $maxX = $x }
        if ($y -gt $maxY) { $maxY = $y }
      }
    }
  }
  if ($maxX -lt 0) {
    return New-Object System.Drawing.Rectangle(0, 0, $bitmap.Width, $bitmap.Height)
  }
  $padOut = [Math]::Max(2, [int][Math]::Floor($bitmap.Width * 0.01))
  $minX = [Math]::Max(0, $minX - $padOut)
  $minY = [Math]::Max(0, $minY - $padOut)
  $maxX = [Math]::Min($bitmap.Width - 1, $maxX + $padOut)
  $maxY = [Math]::Min($bitmap.Height - 1, $maxY + $padOut)
  $side = [Math]::Max($maxX - $minX + 1, $maxY - $minY + 1)
  $cx = [int](($minX + $maxX) / 2)
  $cy = [int](($minY + $maxY) / 2)
  $left = [Math]::Max(0, $cx - [int][Math]::Floor($side / 2))
  $top = [Math]::Max(0, $cy - [int][Math]::Floor($side / 2))
  if ($left + $side -gt $bitmap.Width) { $left = $bitmap.Width - $side }
  if ($top + $side -gt $bitmap.Height) { $top = $bitmap.Height - $side }
  return New-Object System.Drawing.Rectangle($left, $top, $side, $side)
}

function New-OpaqueIcon([System.Drawing.Image]$source, [int]$size, [string]$path, [bool]$opaque) {
  $bmp = New-Object System.Drawing.Bitmap($size, $size)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality
  $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
  $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
  $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
  if ($opaque) {
    $g.Clear([System.Drawing.Color]::FromArgb(255, 90, 108, 122))
  } else {
    $g.Clear([System.Drawing.Color]::Transparent)
  }
  $g.DrawImage($source, 0, 0, $size, $size)
  $g.Dispose()

  $dir = Split-Path -Parent $path
  New-Item -ItemType Directory -Force -Path $dir | Out-Null
  if ($opaque) {
    $flat = $bmp.Clone(
      (New-Object System.Drawing.Rectangle(0, 0, $size, $size)),
      [System.Drawing.Imaging.PixelFormat]::Format24bppRgb
    )
    $bmp.Dispose()
    $flat.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
    $flat.Dispose()
  } else {
    $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
  }
}

$original = [System.Drawing.Bitmap]::FromFile($sourcePath)
try {
  $bounds = Get-ContentBounds $original
  $cropped = $original.Clone($bounds, $original.PixelFormat)
} finally {
  $original.Dispose()
}

Copy-Item -Force $sourcePath $masterPath

$iosDir = Join-Path $root "apps\mobile\ios\Runner\Assets.xcassets\AppIcon.appiconset"
$iosSizes = @{
  "Icon-App-20x20@1x.png" = 20
  "Icon-App-20x20@2x.png" = 40
  "Icon-App-20x20@3x.png" = 60
  "Icon-App-29x29@1x.png" = 29
  "Icon-App-29x29@2x.png" = 58
  "Icon-App-29x29@3x.png" = 87
  "Icon-App-40x40@1x.png" = 40
  "Icon-App-40x40@2x.png" = 80
  "Icon-App-40x40@3x.png" = 120
  "Icon-App-60x60@2x.png" = 120
  "Icon-App-60x60@3x.png" = 180
  "Icon-App-76x76@1x.png" = 76
  "Icon-App-76x76@2x.png" = 152
  "Icon-App-83.5x83.5@2x.png" = 167
  "Icon-App-1024x1024@1x.png" = 1024
}

foreach ($name in $iosSizes.Keys) {
  New-OpaqueIcon $cropped $iosSizes[$name] (Join-Path $iosDir $name) $true
  Write-Host "iOS $name ($($iosSizes[$name])x$($iosSizes[$name]))"
}

$androidRes = Join-Path $root "apps\mobile\android\app\src\main\res"
$androidLegacy = @{
  "mipmap-mdpi\ic_launcher.png" = 48
  "mipmap-hdpi\ic_launcher.png" = 72
  "mipmap-xhdpi\ic_launcher.png" = 96
  "mipmap-xxhdpi\ic_launcher.png" = 144
  "mipmap-xxxhdpi\ic_launcher.png" = 192
  "mipmap-mdpi\ic_launcher_round.png" = 48
  "mipmap-hdpi\ic_launcher_round.png" = 72
  "mipmap-xhdpi\ic_launcher_round.png" = 96
  "mipmap-xxhdpi\ic_launcher_round.png" = 144
  "mipmap-xxxhdpi\ic_launcher_round.png" = 192
  "mipmap-mdpi\ic_launcher_foreground.png" = 108
  "mipmap-hdpi\ic_launcher_foreground.png" = 162
  "mipmap-xhdpi\ic_launcher_foreground.png" = 216
  "mipmap-xxhdpi\ic_launcher_foreground.png" = 324
  "mipmap-xxxhdpi\ic_launcher_foreground.png" = 432
}

foreach ($rel in $androidLegacy.Keys) {
  New-OpaqueIcon $cropped $androidLegacy[$rel] (Join-Path $androidRes $rel) $true
  Write-Host "Android $rel ($($androidLegacy[$rel])x$($androidLegacy[$rel]))"
}

$cropped.Dispose()

$adaptiveDir = Join-Path $androidRes "mipmap-anydpi-v26"
New-Item -ItemType Directory -Force -Path $adaptiveDir | Out-Null
@'
<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background"/>
    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>
</adaptive-icon>
'@ | Set-Content -Encoding UTF8 (Join-Path $adaptiveDir "ic_launcher.xml")
Copy-Item -Force (Join-Path $adaptiveDir "ic_launcher.xml") (Join-Path $adaptiveDir "ic_launcher_round.xml")

$valuesDir = Join-Path $androidRes "values"
New-Item -ItemType Directory -Force -Path $valuesDir | Out-Null
$colorsPath = Join-Path $valuesDir "colors.xml"
@'
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="ic_launcher_background">#5A6C7A</color>
</resources>
'@ | Set-Content -Encoding UTF8 $colorsPath

$placeholder = Join-Path $androidRes "app_Icon"
if (Test-Path $placeholder) {
  Remove-Item -Force $placeholder
}

Write-Host "Wrote master icon to $masterPath"
Write-Host "Done."
