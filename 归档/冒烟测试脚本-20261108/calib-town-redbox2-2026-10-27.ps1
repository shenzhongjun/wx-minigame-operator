$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$bmp = New-Object System.Drawing.Bitmap 'C:/Users/zhouyijie/.workbuddy/clipboard-images/clipboard-2026-10-27T14-50-33-375Z-b4ecb019.jpg'
"W img: $($bmp.Width)x$($bmp.Height)"
# 扫红框（纯红像素，同 calib-charsel-redbox 先例；限定左上象限避免红包/红椅干扰）
$minX = $bmp.Width; $minY = $bmp.Height; $maxX = 0; $maxY = 0; $cnt = 0
for ($y = 0; $y -lt 280; $y += 1) {
    for ($x = 0; $x -lt 320; $x += 1) {
        $c = $bmp.GetPixel($x, $y)
        if ($c.R -ge 180 -and $c.G -le 90 -and $c.B -le 90) {
            $cnt++
            if ($x -lt $minX) { $minX = $x }
            if ($x -gt $maxX) { $maxX = $x }
            if ($y -lt $minY) { $minY = $y }
            if ($y -gt $maxY) { $maxY = $y }
        }
    }
}
"red px: $cnt  bbox: ($minX,$minY)-($maxX,$maxY)"
# 标题栏高度探测：从顶部往下找第一行「非白/非灰」的游戏深色内容
$tb = 0
for ($y = 5; $y -lt 120; $y++) {
    $c = $bmp.GetPixel(600, $y)
    if ($c.R -lt 100 -and $c.G -lt 100 -and $c.B -lt 100) { $tb = $y; break }
}
"titlebar bottom ~y=$tb (first dark row at x=600)"
$bmp.Dispose()
