param()
# btn-bbox-survey-20261108.ps1 — 多张历史截图批量量「齿轮 / 自动战斗按钮」白像素包围盒
# 用途：给「按钮位置是否漂移、什么时候开始漂」提供硬数据，别靠单张图下结论。
# 做法：每张图在两块大范围里找白像素（R,G,B 均 >170）包围盒；白像素太少视为"该按钮不在画面里"。
# 只读。
Add-Type -AssemblyName System.Drawing
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$pic = Join-Path $root '测试图片集'

# 扫描大范围（比常量宽很多，保证漂移了也能框到）
$GSCAN = @(180, 50, 280, 140)   # 齿轮带
$BSCAN = @(165, 118, 300, 210)  # 自动按钮带

function Measure-WhiteBox([System.Drawing.Bitmap]$b, [int[]]$box) {
    $mnx = 99999; $mny = 99999; $mxx = -1; $mxy = -1; $n = 0
    for ($y = $box[1]; $y -le $box[3]; $y++) {
        for ($x = $box[0]; $x -le $box[2]; $x++) {
            $c = $b.GetPixel($x, $y)
            if ($c.R -gt 170 -and $c.G -gt 170 -and $c.B -gt 170) {
                $n++
                if ($x -lt $mnx) { $mnx = $x }; if ($x -gt $mxx) { $mxx = $x }
                if ($y -lt $mny) { $mny = $y }; if ($y -gt $mxy) { $mxy = $y }
            }
        }
    }
    if ($n -lt 80) { return $null }
    return @{ X0 = $mnx; Y0 = $mny; X1 = $mxx; Y1 = $mxy; N = $n }
}

$files = @(
    (Join-Path $pic '回归图片\战斗画面样本-20261101-2325.png'),
    (Join-Path $pic '回归图片\截图-结算-20261028a.png'),
    (Join-Path $pic '回归图片\结算三栏布局-20261028.png'),
    (Join-Path $pic '回归图片\齿轮后画面-20261101-2358.png'),
    (Join-Path $pic '运行截图\航路-邦庄航路自动战斗中-20261106-0937.png'),
    (Join-Path $pic '运行截图\深渊-角色5冥渊入口3战斗-20261106-0959.png'),
    (Join-Path $pic '运行截图\结算-全屏战斗胜利页覆盖三栏-20261106-0927.png'),
    (Join-Path $pic '运行截图\结算-点空白收起后三栏面板-20261106-0928.png'),
    (Join-Path $pic '运行截图\战斗胜利.png'),
    (Join-Path $pic '回归图片\战斗画面-自动开-20261108.png'),
    (Join-Path $pic '回归图片\战斗画面-自动关-20261108.png'),
    (Join-Path $pic '回归图片\结算页-练习模式-20261108.png')
)

"{0,-44} {1,11} {2,16} {3,16}" -f '图片', '尺寸', '齿轮bbox', '自动按钮bbox'
'{0,-44} {1,11} {2,16} {3,16}' -f ('-' * 40), ('-' * 9), ('-' * 14), ('-' * 14)
foreach ($f in $files) {
    if (-not (Test-Path $f)) { "{0,-44} (缺图)" -f (Split-Path -Leaf $f); continue }
    $b = [System.Drawing.Bitmap]::new($f)
    $g = Measure-WhiteBox $b $GSCAN
    $a = Measure-WhiteBox $b $BSCAN
    $gz = if ($g) { "($($g.X0),$($g.Y0))-($($g.X1),$($g.Y1))" } else { '无' }
    $az = if ($a) { "($($a.X0),$($a.Y0))-($($a.X1),$($a.Y1))" } else { '无' }
    "{0,-44} {1,11} {2,16} {3,16}" -f (Split-Path -Leaf $f), "$($b.Width)x$($b.Height)", $gz, $az
    $b.Dispose()
}
