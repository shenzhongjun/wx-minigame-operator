# One-off calibration (2026-10-27 13:52): locate user-drawn RED BOX around the
# "选角" button in user's screenshot; convert bbox center to design coords.
Add-Type -AssemblyName System.Drawing
$imgPath = 'C:\Users\zhouyijie\.workbuddy\clipboard-images\clipboard-2026-10-27T05-52-05-100Z-5c512514.jpg'
$bmp = New-Object System.Drawing.Bitmap $imgPath
"W img=$($bmp.Width)x$($bmp.Height)"

# live client geometry reference: client=1187x748 S=1.0431 (wxprobe 13:4x)
$S = 1.0431
$k = $bmp.Width / 1187.0
"k(img/client)=$([math]::Round($k,4))"

# scan window limited to button area (fractions of img), excludes HP red text etc.
$x0 = [int](0.12 * $bmp.Width);  $x1 = [int](0.26 * $bmp.Width)
$y0 = [int](0.19 * $bmp.Height); $y1 = [int](0.35 * $bmp.Height)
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
    $ccx = ($minX + $maxX) / 2.0 / $k     # center in client px
    $ccy = ($minY + $maxY) / 2.0 / $k
    "red box center client=($([math]::Round($ccx,1)),$([math]::Round($ccy,1)))"
    $lbTop = ((748.0 - 55.0 - 653.0 * $S) / 2.0)
    "lbTop=$([math]::Round($lbTop,1))"
    $dx = $ccx / $S
    $dy = 55.0 + ($ccy - 55.0 - $lbTop) / $S
    "BUTTON CENTER design=($([math]::Round($dx,1)),$([math]::Round($dy,1)))"
}
"DONE"
