# calib-practice-white-2026-10-27.ps1
# C 断言改版标定：在 nav_tower_fail.png（wxshot 无 -Raw，1138x708 设计坐标）上
# 定位「练习模式说明框」白色大字块的精确边界，为 wxnav-tower C 断言选区域+定阈值。
# 只读图，不碰游戏窗口。
Add-Type -AssemblyName System.Drawing
$img = [System.Drawing.Bitmap]::FromFile("C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\运行截图\nav_tower_fail.png")
"img=$($img.Width)x$($img.Height)"

function Test-White([System.Drawing.Color]$c) { return ($c.R -ge 220 -and $c.G -ge 220 -and $c.B -ge 220) }

# 行画像：x 340-700, y 140-300，每 10px 一带
Write-Host "--- row bands (x340-700, y140-300, step10) ---"
for ($y = 140; $y -lt 300; $y += 10) {
    $n = 0
    for ($yy = $y; $yy -lt $y + 10; $yy++) {
        for ($x = 340; $x -lt 700; $x++) { if (Test-White $img.GetPixel($x, $yy)) { $n++ } }
    }
    Write-Host ("y{0,3}-{1,3}: {2}" -f $y, ($y + 9), $n)
}
# 列画像：x 340-700，每 20px 一带（全 y140-300 范围）
Write-Host "--- col bands (y140-300, x340-700, step20) ---"
for ($x = 340; $x -lt 700; $x += 20) {
    $n = 0
    for ($xx = $x; $xx -lt $x + 20; $xx++) {
        for ($y = 140; $y -lt 300; $y++) { if (Test-White $img.GetPixel($xx, $y)) { $n++ } }
    }
    Write-Host ("x{0,3}-{1,3}: {2}" -f $x, ($x + 19), $n)
}
$img.Dispose()
