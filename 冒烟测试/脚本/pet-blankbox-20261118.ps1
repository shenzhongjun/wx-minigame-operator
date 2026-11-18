param(
    [string]$Img = 'c:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\标定图片\洗宠物-升星后-20261118.png',
    [int]$X0 = 380, [int]$Y0 = 560, [int]$X1 = 760, [int]$Y1 = 708,
    [int]$MinR = 160, [int]$MinG = 155, [int]$MinB = 145, [int]$MinCount = 4
)
# pet-blankbox-20261118.ps1 — 定位「点击空白处关闭」白色文字带包围盒（一次性诊断，开发侧）
# 用途：扫指定区域内的近白像素，求文字带 bbox 与中心，供 OCR 任务区域与点击坐标使用。
Add-Type -AssemblyName System.Drawing
$b = [System.Drawing.Bitmap]::FromFile($Img)
if ($Y1 -gt $b.Height - 1) { $Y1 = $b.Height - 1 }
if ($X1 -gt $b.Width - 1) { $X1 = $b.Width - 1 }
"image=$($b.Width)x$($b.Height)  scan=($X0,$Y0)-($X1,$Y1)"

# 逐行统计白像素数，找出文字带所在的行段
$rows = @()
for ($y = $Y0; $y -le $Y1; $y++) {
    $n = 0
    for ($x = $X0; $x -le $X1; $x++) {
        $c = $b.GetPixel($x, $y)
        if ($c.R -ge $MinR -and $c.G -ge $MinG -and $c.B -ge $MinB) { $n++ }
    }
    $rows += [pscustomobject]@{ Y = $y; N = $n }
}
$hot = $rows | Where-Object { $_.N -ge $MinCount }
if ($hot.Count -eq 0) { 'NO white band found'; $b.Dispose(); exit }

$minY = ($hot | Measure-Object -Property Y -Minimum).Minimum
$maxY = ($hot | Measure-Object -Property Y -Maximum).Maximum
$minX = 99999; $maxX = -1
for ($y = $minY; $y -le $maxY; $y++) {
    for ($x = $X0; $x -le $X1; $x++) {
        $c = $b.GetPixel($x, $y)
        if ($c.R -ge $MinR -and $c.G -ge $MinG -and $c.B -ge $MinB) {
            if ($x -lt $minX) { $minX = $x }
            if ($x -gt $maxX) { $maxX = $x }
        }
    }
}
"band bbox=($minX,$minY)-($maxX,$maxY) center=($([int](($minX+$maxX)/2)),$([int](($minY+$maxY)/2)))"
"text width=$($maxX-$minX) height=$($maxY-$minY)"
$b.Dispose()
