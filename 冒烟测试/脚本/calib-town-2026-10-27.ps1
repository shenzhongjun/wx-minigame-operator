param()
# calib-town-2026-10-27.ps1 - 一次性标定脚本：三背景主城大截图归一化 + 候选金色区统计
# 输入：clipboard-2026-10-27T03-33-15-*.jpg（1188x748 = 完整客户区，S≈1.044，chrome 顶部 0-57px，底部约9px富余）
# 输出：冒烟测试\calib-town-{1crowd,2snow,3tavern}.png（1138x708 标准设计坐标位图）
#       + 三张图与选角页/战斗页负样本在候选像素带的金色像素计数（对比定阈值用）
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$dir = 'C:\Users\zhouyijie\WorkBuddy\游戏\冒烟测试'
$verify = 'C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\运行截图'
$clip = 'C:\Users\zhouyijie\.workbuddy\clipboard-images'

$items = @(
    @{ src = "$clip\clipboard-2026-10-27T03-33-15-152Z-35d49300.jpg"; out = "$dir\标定-主城-人群.png" },
    @{ src = "$clip\clipboard-2026-10-27T03-33-15-155Z-47b56fff.jpg"; out = "$dir\标定-主城-雪地.png" },
    @{ src = "$clip\clipboard-2026-10-27T03-33-15-158Z-9146d4b7.jpg"; out = "$dir\标定-主城-酒馆.png" }
)

function Resize-Nearest([System.Drawing.Bitmap]$src, [int]$w, [int]$h) {
    $dst = New-Object System.Drawing.Bitmap $w, $h
    $gr = [System.Drawing.Graphics]::FromImage($dst)
    $gr.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
    $gr.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::Half
    $gr.DrawImage($src, (New-Object System.Drawing.Rectangle 0, 0, $w, $h))
    $gr.Dispose()
    return $dst
}

# 大图 -> 1138x708：canvas 区 (0,57)-(1188,739) 即 653xS 高，最近邻回 1138x653，贴回 y=55
foreach ($it in $items) {
    $src = New-Object System.Drawing.Bitmap $it.src
    $crop = $src.Clone((New-Object System.Drawing.Rectangle 0, 57, 1188, 682), $src.PixelFormat)
    $src.Dispose()
    $canvas = Resize-Nearest $crop 1138 653
    $crop.Dispose()
    $full = New-Object System.Drawing.Bitmap 1138, 708
    $g2 = [System.Drawing.Graphics]::FromImage($full)
    $g2.Clear([System.Drawing.Color]::White)
    $g2.DrawImage($canvas, 0, 55)
    $g2.Dispose()
    $canvas.Dispose()
    $full.Save($it.out, [System.Drawing.Imaging.ImageFormat]::Png)
    $full.Dispose()
    "saved: $($it.out)"
}

# 金色像素计数（与 wxprobe 同 predicate，步长2）
function Count-Gold([System.Drawing.Bitmap]$b, [int]$x0, [int]$y0, [int]$x1, [int]$y1) {
    $n = 0
    for ($y = $y0; $y -le $y1; $y += 2) { for ($x = $x0; $x -le $x1; $x += 2) {
        $c = $b.GetPixel($x, $y)
        if ($c.R -gt 200 -and $c.G -gt 140 -and $c.B -lt 110 -and ($c.R - $c.B) -gt 90) { $n++ }
    } }
    return $n
}

$samples = @(
    @{ name = 'town-1crowd';  path = "$dir\标定-主城-人群.png" },
    @{ name = 'town-2snow';   path = "$dir\标定-主城-雪地.png" },
    @{ name = 'town-3tavern'; path = "$dir\标定-主城-酒馆.png" },
    @{ name = 'charsel-a';    path = "$verify\d26_c2_final_charsel.png" },
    @{ name = 'charsel-b';    path = "$verify\s2_charselect.png" },
    @{ name = 'battle-a';     path = "$verify\d26_c1_run2_full.png" }
)
"image, goldTopRight(670,85-1005,225), goldOldCenter(440,470-800,560)"
foreach ($s in $samples) {
    if (-not (Test-Path $s.path)) { "$($s.name): MISSING $($s.path)"; continue }
    $b = New-Object System.Drawing.Bitmap $s.path
    $g1 = Count-Gold $b 670 85 1005 225
    $g2 = Count-Gold $b 440 470 800 560
    "$($s.name), $g1, $g2"
    $b.Dispose()
}
"DONE"
