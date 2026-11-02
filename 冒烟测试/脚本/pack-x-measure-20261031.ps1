# pack-x-measure-20261031.ps1 — 礼包误报诊断：测 红叉区/pack区 在 town 正负样本与真弹窗图上的读数
# 用途：为 NEWBIE_PACK 判据选择第二特征（红叉）提供数据。只读测量，零点击。
param()
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$files = @(
    @{ p = 'C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\运行截图\town判据测试-正1-雪地.jpg';      n = '正1雪地' },
    @{ p = 'C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\运行截图\town判据测试-正2-酒馆菜单.jpg';  n = '正2酒馆菜单' },
    @{ p = 'C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\运行截图\town判据测试-正3-雪地挂件.jpg';  n = '正3雪地挂件' },
    @{ p = 'C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\运行截图\town判据测试-正4-街道烟花.jpg';  n = '正4街道烟花' },
    @{ p = 'C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\运行截图\礼包弹窗-新手礼包-勇士启程.jpg'; n = '真礼包弹窗' }
)
$predGold = { param($c) $c.R -ge 170 -and $c.G -ge 120 -and $c.B -le 140 -and ($c.R - $c.B) -ge 60 }
$predRed  = { param($c) $c.R -ge 140 -and ($c.R - $c.G) -ge 60 -and ($c.R - $c.B) -ge 60 }
foreach ($f in $files) {
    $bmp = New-Object System.Drawing.Bitmap $f.p
    if ($bmp.Width -ne 1138 -or $bmp.Height -ne 708) {
        $nb = New-Object System.Drawing.Bitmap 1138, 708
        $g = [System.Drawing.Graphics]::FromImage($nb)
        $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
        $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::Half
        $g.DrawImage($bmp, 0, 0, 1138, 708); $g.Dispose(); $bmp.Dispose(); $bmp = $nb
    }
    # pack 区全分辨率计数（与 town4-probe 同法，便于对照标定值）
    $pack = 0
    for ($y = 520; $y -le 603; $y++) { for ($x = 529; $x -le 763; $x++) { if (& $predGold $bmp.GetPixel($x, $y)) { $pack++ } } }
    # 红叉区 (152,184)-(168,200) 全分辨率计数 + 中心原始色
    $red = 0
    for ($y = 184; $y -le 200; $y++) { for ($x = 152; $x -le 168; $x++) { if (& $predRed $bmp.GetPixel($x, $y)) { $red++ } } }
    $cc = $bmp.GetPixel(160, 192)
    "{0,-12} pack={1,-6} redX={2,-4} rgb(160,192)=({3},{4},{5})" -f $f.n, $pack, $red, $cc.R, $cc.G, $cc.B
    $bmp.Dispose()
}
