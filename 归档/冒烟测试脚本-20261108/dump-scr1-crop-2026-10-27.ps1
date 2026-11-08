# One-off (2026-10-27): dump wxocr's preprocessed crop for scr1 region to PNG for visual inspection.
Add-Type -AssemblyName System.Drawing
$pkg = "$env:USERPROFILE\.workbuddy\plugins\marketplaces\my-experts\plugins\wx-minigame-operator\skills\wechat-minigame-automation\scripts"
. (Join-Path $pkg '_wxcommon.ps1')
$h = Find-GameWindow -Pid2 0
if ($h -eq [IntPtr]::Zero) { "ERR: window not found"; exit 1 }
$geo = Get-ClientGeometry $h
$bmp = Get-DesignBitmap $geo
"design bmp=$($bmp.Width)x$($bmp.Height)"

function Dump-Crop([int]$x0, [int]$y0, [int]$x1, [int]$y1, [string]$tag, [bool]$invert) {
    $bw = $x1 - $x0 + 1; $bh = $y1 - $y0 + 1
    $gs = New-Object System.Drawing.Bitmap $bw, $bh
    for ($y = 0; $y -lt $bh; $y++) {
        for ($x = 0; $x -lt $bw; $x++) {
            $c = $bmp.GetPixel($x0 + $x, $y0 + $y)
            $gray = [int](0.299 * $c.R + 0.587 * $c.G + 0.114 * $c.B)
            if ($invert) { $gray = 245 - $gray }
            if ($gray -lt 0) { $gray = 0 }; if ($gray -gt 255) { $gray = 255 }
            $gs.SetPixel($x, $y, [System.Drawing.Color]::FromArgb($gray, $gray, $gray))
        }
    }
    $F = 8
    $big = New-Object System.Drawing.Bitmap ($bw * $F), ($bh * $F)
    $gr = [System.Drawing.Graphics]::FromImage($big)
    $gr.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $gr.DrawImage($gs, 0, 0, $big.Width, $big.Height)
    $gr.Dispose(); $gs.Dispose()
    $out = "C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\运行截图\dump-scr1-$tag.png"
    $big.Save($out, [System.Drawing.Imaging.ImageFormat]::Png)
    $big.Dispose()
    "saved $out"
}
Dump-Crop 40 140 210 175 "inv" $true
Dump-Crop 40 140 210 175 "raw" $false
Dump-Crop 40 130 240 200 "big-inv" $true
$bmp.Dispose()
"DONE"
