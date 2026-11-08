# calib-settle3col-gold-2026-10-28.ps1 - 离线扫已存归一化结算图（1138x708）金色文字行
# 目标：定位 其它关卡 / 返回城镇 两钮（暗底金字，暗红判据命不中）的精确设计坐标
Add-Type -AssemblyName System.Drawing
$png = 'C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\运行截图\结算三栏布局-20261028.png'
$bmp = New-Object System.Drawing.Bitmap($png)
Write-Host ("img=" + $bmp.Width + "x" + $bmp.Height)
$y0 = 200; $scanH = 280
$cnt = New-Object int[] $scanH
for ($i = 0; $i -lt $scanH; $i++) {
    $n = 0
    for ($x = 849; $x -le 971; $x++) {
        $c = $bmp.GetPixel($x, $y0 + $i)
        if ($c.R -gt 200 -and $c.G -gt 140 -and $c.B -lt 110 -and ($c.R - $c.B) -gt 90) { $n++ }
    }
    $cnt[$i] = $n
}
$bmp.Dispose()
$i = 0; $band = 0
while ($i -lt $scanH) {
    if ($cnt[$i] -lt 3) { $i++; continue }
    $s = $i; $e = $i; $gap = 0; $max = 0
    $j = $i
    while ($j -lt $scanH) {
        if ($cnt[$j] -ge 3) { $e = $j; if ($cnt[$j] -gt $max) { $max = $cnt[$j] }; $gap = 0 }
        else { $gap++; if ($gap -gt 6) { break } }
        $j++
    }
    $h = $e - $s + 1
    if ($h -ge 8) {
        $band++
        $mid = $y0 + [int](($s + $e) / 2)
        Write-Host ("band#{0} y={1}-{2} h={3} center={4} maxcnt={5}" -f $band, ($y0+$s), ($y0+$e), $h, $mid, $max)
    }
    $i = $e + 1
}
Write-Host ("SCAN_DONE bands=" + $band)
