# calib-settle-crop-2026-10-28.ps1 - 裁结算面板区放大存档（离线，用已存归一化图）v2
Add-Type -AssemblyName System.Drawing
$src = [System.Drawing.Bitmap]::FromFile('C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\运行截图\结算三栏布局-20261028.png')
$x0 = 810; $y0 = 150; $w = 200; $h = 300
$rect = New-Object System.Drawing.Rectangle -ArgumentList $x0, $y0, $w, $h
$crop = $src.Clone($rect, $src.PixelFormat)
$bw = $w * 3
$bh = $h * 3
$big = New-Object System.Drawing.Bitmap -ArgumentList $bw, $bh
$g = [System.Drawing.Graphics]::FromImage($big)
$g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
$g.DrawImage($crop, 0, 0, $bw, $bh)
$g.Dispose()
$big.Save('C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\运行截图\结算面板裁剪-20261028.png', [System.Drawing.Imaging.ImageFormat]::Png)
$big.Dispose(); $crop.Dispose(); $src.Dispose()
Write-Host 'saved=wx-verify\结算面板裁剪-20261028.png (origin x=810 y=150, 3x)'
