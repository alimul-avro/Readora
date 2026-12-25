# Generates vector-rendered, anti-aliased Concept A — Lumina Fold brand assets
# for Flutter (assets/branding/), Windows (app_icon.ico), and Android
# (mipmap-* + adaptive icon foreground/background).
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$root = Resolve-Path (Join-Path $PSScriptRoot '..')
$brandDir = Join-Path $root 'assets\branding'
New-Item -ItemType Directory -Force -Path $brandDir | Out-Null

function New-RoundedRectPath([float]$x, [float]$y, [float]$w, [float]$h, [float]$r) {
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $d = $r * 2
    $path.AddArc($x, $y, $d, $d, 180, 90)
    $path.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
    $path.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90)
    $path.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
    $path.CloseFigure()
    return $path
}

function Draw-LuminaFoldMark([System.Drawing.Graphics]$g, [float]$size, [string]$variant) {
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
    $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $g.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic

    $pad = if ($variant -eq 'adaptive_fg') { [float]($size * 0.24) } elseif ($variant -eq 'mark_only') { [float]($size * 0.08) } else { [float]($size * 0.04) }

    # Optional squircle tile background for full app icon variants
    if ($variant -eq 'light_tile' -or $variant -eq 'dark_tile') {
        $tileSpan = [float]($size - ($pad * 2.0))
        $tileRect = New-Object System.Drawing.RectangleF($pad, $pad, $tileSpan, $tileSpan)
        $tileRadius = [float]($tileSpan * 0.225)
        $tilePath = New-RoundedRectPath $tileRect.X $tileRect.Y $tileRect.Width $tileRect.Height $tileRadius
        if ($variant -eq 'dark_tile') {
            $bgBrush = New-Object System.Drawing.Drawing2D.LinearGradientBrush(
                $tileRect,
                [System.Drawing.Color]::FromArgb(255, 22, 30, 44),
                [System.Drawing.Color]::FromArgb(255, 9, 13, 20),
                90.0
            )
            $rimColor = [System.Drawing.Color]::FromArgb(72, 255, 255, 255)
        } else {
            $bgBrush = New-Object System.Drawing.Drawing2D.LinearGradientBrush(
                $tileRect,
                [System.Drawing.Color]::FromArgb(255, 255, 255, 255),
                [System.Drawing.Color]::FromArgb(255, 234, 240, 250),
                90.0
            )
            $rimColor = [System.Drawing.Color]::FromArgb(210, 255, 255, 255)
        }
        $g.FillPath($bgBrush, $tilePath)
        $rimPen = New-Object System.Drawing.Pen($rimColor, [Math]::Max(1.0, $size * 0.008))
        $g.DrawPath($rimPen, $tilePath)
        $bgBrush.Dispose(); $rimPen.Dispose(); $tilePath.Dispose()
    }

    # Coordinate frame inside [0..1] mapped to the mark region
    $mPad = if ($variant -eq 'adaptive_fg') { [float]($size * 0.27) } elseif ($variant -eq 'mark_only') { [float]($size * 0.10) } else { [float]($size * 0.21) }
    $mw = [float]($size - ($mPad * 2.0))
    $mh = $mw
    $ox = $mPad
    $oy = $mPad

    function P([float]$nx, [float]$ny) {
        [float]$px = $ox + ($nx * $mw)
        [float]$py = $oy + ($ny * $mh)
        return New-Object System.Drawing.PointF($px, $py)
    }

    # 1. Coral-crimson bookmark ribbon notch emerging cleanly at bottom of stem
    $ribPath = New-Object System.Drawing.Drawing2D.GraphicsPath
    [System.Drawing.PointF[]]$ribPts = @(
        (P 0.21 0.72),
        (P 0.37 0.72),
        (P 0.37 0.96),
        (P 0.29 0.89),
        (P 0.21 0.96)
    )
    $ribPath.AddPolygon($ribPts)
    $ribBrush = New-Object System.Drawing.Drawing2D.LinearGradientBrush(
        (P 0.21 0.72), (P 0.37 0.96),
        [System.Drawing.Color]::FromArgb(255, 255, 69, 58),
        [System.Drawing.Color]::FromArgb(255, 215, 38, 30)
    )
    $g.FillPath($ribBrush, $ribPath)
    $ribBrush.Dispose(); $ribPath.Dispose()

    # 2. Primary sapphire "R" body (stem + smooth rounded upper bowl, clean corner radii)
    $rPath = New-Object System.Drawing.Drawing2D.GraphicsPath
    $cr = [float]($mw * 0.055)
    $cd = [float]($cr * 2.0)
    $leftX = [float]($ox + 0.14 * $mw)
    $topY = [float]($oy + 0.07 * $mh)
    $botY = [float]($oy + 0.82 * $mh)
    $stemR = [float]($ox + 0.44 * $mw)
    $rPath.AddArc($leftX, $botY - $cd, $cd, $cd, 90, 90)
    $rPath.AddArc($leftX, $topY, $cd, $cd, 180, 90)
    $bowlRect = New-Object System.Drawing.RectangleF(
        ([float]($ox + 0.28 * $mw)), $topY,
        ([float](0.58 * $mw)), ([float](0.50 * $mh))
    )
    $rPath.AddArc($bowlRect, 270, 180)
    $rPath.AddLine((P 0.44 0.57), (P 0.44 0.79))
    $rPath.AddArc($stemR - $cd, $botY - $cd, $cd, $cd, 0, 90)
    $rPath.CloseFigure()

    $sapphireBrush = New-Object System.Drawing.Drawing2D.LinearGradientBrush(
        (P 0.14 0.07), (P 0.84 0.82),
        [System.Drawing.Color]::FromArgb(255, 45, 118, 246),
        [System.Drawing.Color]::FromArgb(255, 24, 62, 168)
    )
    $g.FillPath($sapphireBrush, $rPath)
    $sapphireBrush.Dispose(); $rPath.Dispose()

    # 3. Translucent optical glass folded-page diagonal leg (flush with R base)
    $foldPath = New-Object System.Drawing.Drawing2D.GraphicsPath
    [System.Drawing.PointF[]]$foldPts = @(
        (P 0.44 0.34),
        (P 0.88 0.82),
        (P 0.54 0.82),
        (P 0.44 0.71)
    )
    $foldPath.AddPolygon($foldPts)
    $foldBrush = New-Object System.Drawing.Drawing2D.LinearGradientBrush(
        (P 0.44 0.34), (P 0.88 0.82),
        [System.Drawing.Color]::FromArgb(232, 232, 245, 255),
        [System.Drawing.Color]::FromArgb(208, 138, 194, 252)
    )
    $g.FillPath($foldBrush, $foldPath)
    $foldBorder = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(185, 255, 255, 255), [float][Math]::Max(1.0, $mw * 0.012))
    $foldBorder.LineJoin = [System.Drawing.Drawing2D.LineJoin]::Round
    $g.DrawPath($foldBorder, $foldPath)
    $foldBrush.Dispose(); $foldBorder.Dispose(); $foldPath.Dispose()

    # 4. Crisp subtle crease shadow where glass wing meets the sapphire spine
    $creasePen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(50, 12, 28, 84), [float][Math]::Max(1.0, $mw * 0.010))
    $g.DrawLine($creasePen, (P 0.44 0.34), (P 0.44 0.71))
    $creasePen.Dispose()
}

function Save-Png([string]$path, [int]$size, [string]$variant) {
    $bmp = New-Object System.Drawing.Bitmap($size, $size, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.Clear([System.Drawing.Color]::Transparent)
    Draw-LuminaFoldMark $g ([float]$size) $variant
    $g.Dispose()
    $dir = Split-Path $path -Parent
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
}

function Save-MultiResIco([string]$icoPath, [int[]]$sizes) {
    $pngBlobs = @()
    foreach ($sz in $sizes) {
        $bmp = New-Object System.Drawing.Bitmap($sz, $sz, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
        $g = [System.Drawing.Graphics]::FromImage($bmp)
        $g.Clear([System.Drawing.Color]::Transparent)
        Draw-LuminaFoldMark $g ([float]$sz) 'dark_tile'
        $g.Dispose()
        $ms = New-Object System.IO.MemoryStream
        $bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
        $pngBlobs += ,($ms.ToArray())
        $ms.Dispose(); $bmp.Dispose()
    }
    $fs = [System.IO.File]::Open($icoPath, [System.IO.FileMode]::Create)
    $bw = New-Object System.IO.BinaryWriter($fs)
    # ICONDIR header
    $bw.Write([UInt16]0)
    $bw.Write([UInt16]1)
    $bw.Write([UInt16]$sizes.Length)
    $offset = 6 + (16 * $sizes.Length)
    for ($i = 0; $i -lt $sizes.Length; $i++) {
        $s = $sizes[$i]
        $b = $pngBlobs[$i]
        $dimByte = 0
        if ($s -lt 256) { $dimByte = $s }
        $bw.Write([Byte]$dimByte)
        $bw.Write([Byte]$dimByte)
        $bw.Write([Byte]0)
        $bw.Write([Byte]0)
        $bw.Write([UInt16]1)
        $bw.Write([UInt16]32)
        $bw.Write([UInt32]$b.Length)
        $bw.Write([UInt32]$offset)
        $offset += $b.Length
    }
    foreach ($b in $pngBlobs) { $bw.Write($b) }
    $bw.Close(); $fs.Close()
}

# 1. Flutter brand assets
Save-Png (Join-Path $brandDir 'app-icon.png') 1024 'light_tile'
Save-Png (Join-Path $brandDir 'app-icon-dark.png') 1024 'dark_tile'
Save-Png (Join-Path $brandDir 'logo-mark.png') 512 'mark_only'
foreach ($sz in @(512, 256, 128, 96, 64, 48)) {
    Save-Png (Join-Path $brandDir "app-icon-$sz.png") $sz 'light_tile'
}

# 2. Windows multi-resolution executable icon (black tile, matching the Android dark launcher icon)
Save-MultiResIco (Join-Path $root 'windows\runner\resources\app_icon.ico') @(16, 32, 48, 64, 128, 256)

# 3. Android launcher & adaptive icons
$androidRes = Join-Path $root 'android\app\src\main\res'
$densities = @{
    'mipmap-mdpi'    = @(48, 108)
    'mipmap-hdpi'    = @(72, 162)
    'mipmap-xhdpi'   = @(96, 216)
    'mipmap-xxhdpi'  = @(144, 324)
    'mipmap-xxxhdpi' = @(192, 432)
}
foreach ($entry in $densities.GetEnumerator()) {
    $d = Join-Path $androidRes $entry.Key
    Save-Png (Join-Path $d 'ic_launcher.png') $entry.Value[0] 'light_tile'
    Save-Png (Join-Path $d 'ic_launcher_foreground.png') $entry.Value[1] 'adaptive_fg'
}

# Adaptive icon XML (Android 8+ / API 26+)
$anydpi = Join-Path $androidRes 'mipmap-anydpi-v26'
New-Item -ItemType Directory -Force -Path $anydpi | Out-Null
@'
<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/brand_background" />
    <foreground android:drawable="@mipmap/ic_launcher_foreground" />
</adaptive-icon>
'@ | Set-Content -Path (Join-Path $anydpi 'ic_launcher.xml') -Encoding UTF8

Write-Host "Generated Concept A (Lumina Fold) brand assets across Flutter, Windows, and Android."
