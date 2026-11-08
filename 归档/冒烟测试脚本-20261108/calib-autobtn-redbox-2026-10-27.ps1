# calib-autobtn-redbox-2026-10-27.ps1
# 自动战斗按钮标定（2026-10-27 深夜，用户提供两张常用窗口素材图）：
#   img1 = 未开启（按钮文字「自动战斗」）  img2 = 已开启（红框标注「取消自动」）
# 输出：两图实际尺寸、图2红框 bbox（图像素）→ 换算设计坐标（公式引 coords.md 权威表述：
#   client_y = 55 + (design_y-55)*S, S=min(W/1138,(H-55)/653)；反向 design_x=x/S, design_y=55+(y-55)/S）
#   → 对比 wxocr autobtn 任务区 (184,169)-(272,193) 是否仍准。
# 只读图，不碰游戏窗口。
Add-Type -AssemblyName System.Drawing
$img1 = [System.Drawing.Bitmap]::FromFile("C:\Users\zhouyijie\.workbuddy\clipboard-images\clipboard-2026-10-27T15-46-18-198Z-df7f7026.jpg")
$img2 = [System.Drawing.Bitmap]::FromFile("C:\Users\zhouyijie\.workbuddy\clipboard-images\clipboard-2026-10-27T15-46-18-200Z-666e1898.jpg")
"img1=$($img1.Width)x$($img1.Height)  img2=$($img2.Width)x$($img2.Height)"

# 几何一致性验证：假设素材图=客户区+55px标题栏，S 两方向应一致
function Get-S([int]$w, [int]$h) {
    $sx = $w / 1138.0; $sy = ($h - 55) / 653.0
    "S_x=$([math]::Round($sx,4)) S_y=$([math]::Round($sy,4)) diff=$([math]::Round([math]::Abs($sx-$sy),4))"
}
"img1: " + (Get-S $img1.Width $img1.Height)
"img2: " + (Get-S $img2.Width $img2.Height)

# 图2 红框 bbox：正红 R 高 G/B 低
$minX = 99999; $minY = 99999; $maxX = -1; $maxY = -1; $n = 0
for ($y = 0; $y -lt $img2.Height; $y++) { for ($x = 0; $x -lt $img2.Width; $x++) {
    $c = $img2.GetPixel($x, $y)
    if ($c.R -gt 170 -and $c.G -lt 90 -and $c.B -lt 90 -and ($c.R - $c.G) -gt 90) {
        $n++
        if ($x -lt $minX) { $minX = $x }; if ($x -gt $maxX) { $maxX = $x }
        if ($y -lt $minY) { $minY = $y }; if ($y -gt $maxY) { $maxY = $y }
    }
} }
"img2 red px=$n bbox=($minX,$minY)-($maxX,$maxY)"

# 换算设计坐标（img2；y>55 段 design_y=55+(y-55)/S，x design=x/S，S 取 x 向实测值）
$s = $img2.Width / 1138.0
$dx0 = [int]($minX / $s); $dx1 = [int]($maxX / $s)
$dy0 = [int](55 + ($minY - 55) / $s); $dy1 = [int](55 + ($maxY - 55) / $s)
"img2 redbox design=($dx0,$dy0)-($dx1,$dy1)  (autobtn task zone=(184,169)-(272,193))"

# 两图在红框 design 区内的白字像素计数（验证未开/已开两态文字都在位）
function Get-WhiteCount($bmp, [int]$x0, [int]$y0, [int]$x1, [int]$y1) {
    $n = 0
    for ($y = $y0; $y -le $y1; $y++) { for ($x = $x0; $x -le $x1; $x++) {
        $c = $bmp.GetPixel($x, $y)
        if ($c.R -ge 220 -and $c.G -ge 220 -and $c.B -ge 220) { $n++ }
    } }
    return $n
}
$wc1 = Get-WhiteCount $img1 $minX $minY $maxX $maxY
$wc2 = Get-WhiteCount $img2 $minX $minY $maxX $maxY
"white px in redbox: img1(OFF)=$wc1  img2(ON)=$wc2"

# 文字细分布（红框内下半部，每10px行带白像素）——确认文字行带
for ($y = $minY; $y -le $maxY; $y += 10) {
    $ye = [Math]::Min($y + 9, $maxY)
    $n1 = 0; $n2 = 0
    for ($yy = $y; $yy -le $ye; $yy++) { for ($x = $minX; $x -le $maxX; $x++) {
        $c1 = $img1.GetPixel($x, $yy); $c2 = $img2.GetPixel($x, $yy)
        if ($c1.R -ge 220 -and $c1.G -ge 220 -and $c1.B -ge 220) { $n1++ }
        if ($c2.R -ge 220 -and $c2.G -ge 220 -and $c2.B -ge 220) { $n2++ }
    } }
    Write-Host ("y{0,4}-{1,4}: OFF={2,4}  ON={3,4}" -f $y, $ye, $n1, $n2)
}
$img1.Dispose(); $img2.Dispose()
