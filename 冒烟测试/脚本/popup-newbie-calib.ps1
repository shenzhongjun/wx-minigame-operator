# popup-newbie-calib.ps1 — 新手礼包弹窗标定（红叉/购买钮/弹窗范围，开发侧 2026-10-31）
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
function Get-Normalized([string]$path) {
    $src = New-Object System.Drawing.Bitmap $path
    if ($src.Width -eq 1138 -and $src.Height -eq 708) { return $src }
    $S = $src.Width / 1138.0
    $bandH = [int][math]::Round(55 * $S); if ($bandH -lt 5) { $bandH = 5 }
    $whiteCnt = 0; $totCnt = 0
    for ($y = 2; $y -lt $bandH; $y += 4) { for ($x = 0; $x -lt $src.Width; $x += 8) {
        $c = $src.GetPixel($x, $y); $totCnt++
        if ($c.R -gt 200 -and $c.G -gt 200 -and $c.B -gt 200) { $whiteCnt++ }
    } }
    if ($totCnt -gt 0 -and ($whiteCnt / $totCnt) -gt 0.5) {
        $gap = $src.Height - 55 - [int][math]::Round(653 * $S); if ($gap -lt 0) { $gap = 0 }
        $yBase = 55 + [int][math]::Round($gap / 2.0)
    } else {
        $ratio = $src.Height / $src.Width
        if ([math]::Abs($ratio - (653.0/1138.0)) -gt 0.03) { throw "无法识别的截图形态 $($src.Width)x$($src.Height)" }
        $yBase = 0
    }
    $dst = New-Object System.Drawing.Bitmap 1138, 708
    $g = [System.Drawing.Graphics]::FromImage($dst)
    $g.Clear([System.Drawing.Color]::White)
    $srcW = [int][math]::Round(1138 * $S); $srcH = [int][math]::Round(653 * $S)
    $dstRect = New-Object System.Drawing.Rectangle 0, 55, 1138, 653
    $g.DrawImage($src, $dstRect, 0, $yBase, $srcW, $srcH, [System.Drawing.GraphicsUnit]::Pixel)
    $g.Dispose(); $src.Dispose()
    return $dst
}
$bmp = Get-Normalized 'C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\运行截图\礼包弹窗-新手礼包-勇士启程.jpg'
"归一化完成"
# 1) 左上角关闭红叉：搜索区 (110,120)-(280,300)，红/亮红像素聚类
$minX=9999;$maxX=-1;$minY=9999;$maxY=-1;$n=0
for ($y=120; $y -le 300; $y++) { for ($x=110; $x -le 280; $x++) {
    $c=$bmp.GetPixel($x,$y)
    if ($c.R -ge 150 -and $c.G -lt 90 -and $c.B -lt 90 -and ($c.R - $c.G) -gt 80) {
        $n++
        if($x -lt $minX){$minX=$x}; if($x -gt $maxX){$maxX=$x}
        if($y -lt $minY){$minY=$y}; if($y -gt $maxY){$maxY=$y}
    }
}}
"红叉: 像素 $n, bbox x $minX-$maxX, y $minY-$maxY, 中心 ($([int](($minX+$maxX)/2)),$([int](($minY+$maxY)/2)))"
# 2) ¥30 购买钮（金色，绿框区）：搜索 (450,520)-(800,680)
$gMinX=9999;$gMaxX=-1;$gMinY=9999;$gMaxY=-1;$gn=0
for ($y=520; $y -le 680; $y++) { for ($x=450; $x -le 800; $x++) {
    $c=$bmp.GetPixel($x,$y)
    if ($c.R -ge 200 -and $c.G -ge 150 -and $c.B -le 120 -and ($c.R - $c.B) -ge 80) {
        $gn++
        if($x -lt $gMinX){$gMinX=$x}; if($x -gt $gMaxX){$gMaxX=$x}
        if($y -lt $gMinY){$gMinY=$y}; if($y -gt $gMaxY){$gMaxY=$y}
    }
}}
"¥30钮: 金像素 $gn, bbox x $gMinX-$gMaxX, y $gMinY-$gMaxY, 中心 ($([int](($gMinX+$gMaxX)/2)),$([int](($gMinY+$gMaxY)/2)))"
# 3) 弹窗主体范围（火焰橙红像素行列分布，行/列计数≥30 视为弹窗内）
$colCnt = New-Object int[] 1138; $rowCnt = New-Object int[] 708
for ($y=56; $y -le 707; $y++) { for ($x=0; $x -le 1137; $x++) {
    $c=$bmp.GetPixel($x,$y)
    if ($c.R -ge 160 -and $c.G -ge 30 -and $c.G -le 130 -and $c.B -le 100) {
        $colCnt[$x]++; $rowCnt[$y]++
    }
}}
$pc=0; $pr=0
$cMinX=-1;$cMaxX=-1; for ($x=0; $x -le 1137; $x++) { if ($colCnt[$x] -ge 30) { if($cMinX -lt 0){$cMinX=$x}; $cMaxX=$x } }
$rMinY=-1;$rMaxY=-1; for ($y=56; $y -le 707; $y++) { if ($rowCnt[$y] -ge 30) { if($rMinY -lt 0){$rMinY=$y}; $rMaxY=$y } }
"弹窗主体（火焰色行列分布）: x $cMinX-$cMaxX, y $rMinY-$rMaxY"
$bmp.Dispose()
