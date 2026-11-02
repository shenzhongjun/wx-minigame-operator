# One-off (2026-10-27): compare NearestNeighbor vs HighQualityBicubic design-normalization for OCR.
Add-Type -AssemblyName System.Drawing
$pkg = "$env:USERPROFILE\.workbuddy\plugins\marketplaces\my-experts\plugins\wx-minigame-operator\skills\wechat-minigame-automation\scripts"
. (Join-Path $pkg '_wxcommon.ps1')
$h = Find-GameWindow -Pid2 0
if ($h -eq [IntPtr]::Zero) { "ERR: window not found"; exit 1 }
$geo = Get-ClientGeometry $h
$S = $geo.S
$vw = [int][math]::Round($WX_DESIGN_W * $S)
$vh = [int][math]::Round(($WX_DESIGN_H - $geo.OFFY) * $S)
$cx = [int][math]::Round($geo.OFFX)
$src = New-Object System.Drawing.Bitmap $vw, $vh
$gr = [System.Drawing.Graphics]::FromImage($src)
$gr.CopyFromScreen($geo.OX + $cx, $geo.OY + $geo.OFFY, 0, 0, (New-Object System.Drawing.Size $vw, $vh))
$gr.Dispose()
"raw canvas=${vw}x${vh} S=$([math]::Round($S,4))"

function Make-Design([string]$mode) {
    $canvas = New-Object System.Drawing.Bitmap $WX_DESIGN_W, ($WX_DESIGN_H - $geo.OFFY)
    $g2 = [System.Drawing.Graphics]::FromImage($canvas)
    if ($mode -eq 'nearest') {
        $g2.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
        $g2.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::Half
    } else {
        $g2.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    }
    $g2.DrawImage($src, 0, 0, $WX_DESIGN_W, ($WX_DESIGN_H - $geo.OFFY))
    $g2.Dispose()
    $dst = New-Object System.Drawing.Bitmap $WX_DESIGN_W, $WX_DESIGN_H
    $g3 = [System.Drawing.Graphics]::FromImage($dst)
    $g3.Clear([System.Drawing.Color]::White)
    $g3.DrawImage($canvas, 0, $geo.OFFY)
    $g3.Dispose(); $canvas.Dispose()
    return $dst
}

function Dump-Crop($bmp, [string]$tag) {
    $x0 = 40; $y0 = 140; $x1 = 210; $y1 = 175
    $bw = $x1 - $x0 + 1; $bh = $y1 - $y0 + 1
    $gs = New-Object System.Drawing.Bitmap $bw, $bh
    for ($y = 0; $y -lt $bh; $y++) {
        for ($x = 0; $x -lt $bw; $x++) {
            $c = $bmp.GetPixel($x0 + $x, $y0 + $y)
            $gray = 245 - [int](0.299 * $c.R + 0.587 * $c.G + 0.114 * $c.B)
            if ($gray -lt 0) { $gray = 0 }; if ($gray -gt 255) { $gray = 255 }
            $gs.SetPixel($x, $y, [System.Drawing.Color]::FromArgb($gray, $gray, $gray))
        }
    }
    $F = 8
    $big = New-Object System.Drawing.Bitmap ($bw * $F), ($bh * $F)
    $gr2 = [System.Drawing.Graphics]::FromImage($big)
    $gr2.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $gr2.DrawImage($gs, 0, 0, $big.Width, $big.Height)
    $gr2.Dispose(); $gs.Dispose()
    $out = "C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\运行截图\dump-scr1-$tag.png"
    $big.Save($out, [System.Drawing.Imaging.ImageFormat]::Png)
    $big.Dispose()
    "saved $out"
}

$b1 = Make-Design 'nearest';  Dump-Crop $b1 'nearest'; $b1.Dispose()
$b2 = Make-Design 'bicubic';  Dump-Crop $b2 'bicubic'; $b2.Dispose()
$src.Dispose()
"DONE"
