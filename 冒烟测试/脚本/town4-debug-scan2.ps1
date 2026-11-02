# town4-debug-scan2.ps1 — 图标包围盒+真实色值（开发侧 2026-10-31）
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$bmp = New-Object System.Drawing.Bitmap 'C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\运行截图\town判据测试-正1-雪地.jpg'
foreach ($zone in @(@('福利',640,740), @('商城',830,910))) {
    $name=$zone[0]; $x0=$zone[1]; $x1=$zone[2]
    $minX=9999;$maxX=-1;$minY=9999;$maxY=-1;$n=0
    $hist=@{}
    for ($y=50; $y -le 150; $y++) { for ($x=$x0; $x -le $x1; $x++) {
        $c=$bmp.GetPixel($x,$y)
        if ($c.R -gt 170 -and $c.G -gt 110 -and $c.B -lt 130 -and ($c.R - $c.B) -gt 60) {
            $n++
            if($x -lt $minX){$minX=$x}; if($x -gt $maxX){$maxX=$x}
            if($y -lt $minY){$minY=$y}; if($y -gt $maxY){$maxY=$y}
            $key=('R{0} G{1} B{2}' -f ([int][math]::Round($c.R/16)*16),([int][math]::Round($c.G/16)*16),([int][math]::Round($c.B/16)*16))
            if($hist.ContainsKey($key)){$hist[$key]++}else{$hist[$key]=1}
        }
    }}
    "$name 区: 金像素 $n, 包围盒 x $minX-$maxX, y $minY-$maxY"
    $hist.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 6 | ForEach-Object { "   {0} x{1}" -f $_.Key,$_.Value }
}
$bmp.Dispose()
