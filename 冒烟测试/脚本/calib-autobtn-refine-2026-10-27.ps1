# calib-autobtn-refine-2026-10-27.ps1
# 自动战斗按钮精标定（上轮 bbox 被战斗场景污染，本轮限制 x150-350 y80-230 邻域）：
#   1) 两图在邻域内的白字行/列画像（10px 带）
#   2) 裁剪按钮区存 PNG 供目验
#   3) 输出文字中心的设计坐标（官方模型：dx=x/S, dy=55+(y-55)/S, S=W/1138）
Add-Type -AssemblyName System.Drawing
$img1 = [System.Drawing.Bitmap]::FromFile("C:\Users\zhouyijie\.workbuddy\clipboard-images\clipboard-2026-10-27T15-46-18-198Z-df7f7026.jpg")
$img2 = [System.Drawing.Bitmap]::FromFile("C:\Users\zhouyijie\.workbuddy\clipboard-images\clipboard-2026-10-27T15-46-18-200Z-666e1898.jpg")
$X0 = 150; $X1 = 350; $Y0 = 80; $Y1 = 230
$s = $img1.Width / 1138.0

function Test-White([System.Drawing.Color]$c) { return ($c.R -ge 220 -and $c.G -ge 220 -and $c.B -ge 220) }

foreach ($pair in @(@("OFF(img1)", $img1), @("ON(img2)", $img2))) {
    $name = $pair[0]; $bmp = $pair[1]
    Write-Host "=== $name ==="
    Write-Host "-- rows (x150-350) --"
    for ($y = $Y0; $y -lt $Y1; $y += 10) {
        $n = 0
        for ($yy = $y; $yy -lt $y + 10; $yy++) { for ($x = $X0; $x -le $X1; $x++) { if (Test-White $bmp.GetPixel($x, $yy)) { $n++ } } }
        if ($n -gt 0) { Write-Host ("y{0,3}-{1,3}: {2,4}  (design {3,3}-{4,3})" -f $y, ($y+9), $n, [int](55+($y-55)/$s), [int](55+($y+9-55)/$s)) }
    }
    Write-Host "-- cols (y80-230) --"
    for ($x = $X0; $x -le $X1; $x += 10) {
        $n = 0
        for ($xx = $x; $xx -lt $x + 10; $xx++) { for ($y = $Y0; $y -le $Y1; $y++) { if (Test-White $bmp.GetPixel($xx, $y)) { $n++ } } }
        if ($n -gt 0) { Write-Host ("x{0,3}-{1,3}: {2,4}  (design {3,3})" -f $x, ($x+9), $n, [int]($x/$s)) }
    }
}

# 裁剪目验图
$crop1 = $img1.Clone([System.Drawing.Rectangle]::new($X0, $Y0, $X1-$X0, $Y1-$Y0), $img1.PixelFormat)
$crop2 = $img2.Clone([System.Drawing.Rectangle]::new($X0, $Y0, $X1-$X0, $Y1-$Y0), $img2.PixelFormat)
$crop1.Save("C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\运行截图\标定-自动按钮裁剪-关.png", [System.Drawing.Imaging.ImageFormat]::Png)
$crop2.Save("C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\运行截图\标定-自动按钮裁剪-开.png", [System.Drawing.Imaging.ImageFormat]::Png)
$crop1.Dispose(); $crop2.Dispose()
$img1.Dispose(); $img2.Dispose()
"crops saved: 标定-自动按钮裁剪-关.png / 标定-自动按钮裁剪-开.png (region img ($X0,$Y0)-($X1,$Y1))"
