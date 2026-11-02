# One-off calibration (2026-10-27 15:58): locate user-drawn RED BOX around
# card1 name+class info ("早睡早起身体好 / Lv.60 圣骑士") in user's screenshot;
# convert bbox to design coords (1138x708 language).
Add-Type -AssemblyName System.Drawing
$imgPath = 'C:\Users\zhouyijie\.workbuddy\clipboard-images\clipboard-2026-10-27T07-58-19-369Z-31d0d6aa.jpg'
$bmp = New-Object System.Drawing.Bitmap $imgPath
"W img=$($bmp.Width)x$($bmp.Height)"

# live client geometry reference: client=1187x748 S=1.0431 (wxcanvas 15:51)
$S = 1.0431
$k = $bmp.Width / 1187.0
"k(img/client)=$([math]::Round($k,4))"

# scan window limited to card1 header area (fractions of img), excludes the
# red pennant at card1 top-right corner (~x 0.21) and bottom red X button
$x0 = [int](0.02 * $bmp.Width);  $x1 = [int](0.205 * $bmp.Width)
$y0 = [int](0.15 * $bmp.Height); $y1 = [int](0.35 * $bmp.Height)
"scan window img=($x0,$y0)-($x1,$y1)"

$minX = $bmp.Width; $minY = $bmp.Height; $maxX = -1; $maxY = -1; $n = 0
for ($y = $y0; $y -le $y1; $y++) {
    for ($x = $x0; $x -le $x1; $x++) {
        $c = $bmp.GetPixel($x, $y)
        if ($c.R -gt 170 -and $c.G -lt 100 -and $c.B -lt 100) {
            $n++
            if ($x -lt $minX) { $minX = $x }
            if ($x -gt $maxX) { $maxX = $x }
            if ($y -lt $minY) { $minY = $y }
            if ($y -gt $maxY) { $maxY = $y }
        }
    }
}
"red n=$n bbox img=($minX,$minY)-($maxX,$maxY)"
$bmp.Dispose()

if ($n -gt 0) {
    $lbTop = ((748.0 - 55.0 - 653.0 * $S) / 2.0)
    "lbTop=$([math]::Round($lbTop,1))"
    $dx0 = $minX / $k / $S
    $dx1 = $maxX / $k / $S
    $dy0 = 55.0 + ($minY / $k - 55.0 - $lbTop) / $S
    $dy1 = 55.0 + ($maxY / $k - 55.0 - $lbTop) / $S
    "RED BOX design=($([math]::Round($dx0,1)),$([math]::Round($dy0,1)))-($([math]::Round($dx1,1)),$([math]::Round($dy1,1)))"
}
"DONE"
