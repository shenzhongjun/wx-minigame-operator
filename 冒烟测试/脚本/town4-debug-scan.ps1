# town4-debug-scan.ps1 — 福利/商城图标颜色定位诊断（开发侧 2026-10-31）
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$src = New-Object System.Drawing.Bitmap 'C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\运行截图\town判据测试-正1-雪地.jpg'
# 用与主测试相同的归一化（正1是整窗图，需先归一化——直接复用主脚本已产出的归一化图）
$bmp = New-Object System.Drawing.Bitmap 'C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\运行截图\town判据测试-正1-雪地.jpg'
$src.Dispose()
"== 区域内颜色采样（福利区 685-745/78-128，商城区 840-900/78-128）=="
foreach ($reg in @(@('福利',685,745), @('商城',840,900))) {
    $name=$reg[0]; $x0=$reg[1]; $x1=$reg[2]
    $hist = @{}
    for ($y=78; $y -le 128; $y++) { for ($x=$x0; $x -le $x1; $x++) {
        $c=$bmp.GetPixel($x,$y)
        $key = ('{0:x2}{1:x2}{2:x2}' -f $c.R,$c.G,$c.B)
        if ($hist.ContainsKey($key)) { $hist[$key]++ } else { $hist[$key]=1 }
    }}
    $top = $hist.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 8
    "$name 区 top 颜色:"
    $top | ForEach-Object { "  #{0} x{1}" -f $_.Key, $_.Value }
}
"== 顶部条带 y60-140 宽松金扫描（每10列计数，谓词 R>170 G>110 B<130 R-B>60）=="
for ($x0=600; $x0 -lt 920; $x0+=10) {
    $n=0
    for ($y=60; $y -le 140; $y++) { for ($x=$x0; $x -lt $x0+10; $x++) {
        $c=$bmp.GetPixel($x,$y)
        if ($c.R -gt 170 -and $c.G -gt 110 -and $c.B -lt 130 -and ($c.R - $c.B) -gt 60) { $n++ }
    }}
    if ($n -gt 5) { "x $x0-$($x0+9): $n" }
}
$bmp.Dispose()
