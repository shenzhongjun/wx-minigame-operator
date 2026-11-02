# popup-newbie-x.ps1 — 红叉精确标定（收紧搜索区，行分布看形状）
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
# 行分布：每行红像素数与该行红像素 x 范围（判定 X 形状与边界）
for ($y=165; $y -le 260; $y++) {
    $minX=-1;$maxX=-1;$n=0
    for ($x=125; $x -le 250; $x++) {
        $c=$bmp.GetPixel($x,$y)
        if ($c.R -ge 150 -and $c.G -lt 90 -and $c.B -lt 90 -and ($c.R - $c.G) -gt 80) {
            $n++
            if($minX -lt 0){$minX=$x}; $maxX=$x
        }
    }
    if ($n -gt 0) { "y=$y n=$n x $minX-$maxX" }
}
$bmp.Dispose()
