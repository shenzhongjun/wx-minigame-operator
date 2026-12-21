param(
    [string]$TplDir = '',        # 模板目录（含 btn_auto_on.png / btn_auto_off.png）；空=用包里当前的
    [string]$TplOr = ''          # 文件名前缀，便于区分新旧模板
)
# btn-offset-survey-20261108.ps1 — 每张历史截图里「自动战斗按钮」相对模板的最佳匹配偏移
# 用途：用数据回答「按钮位置到底稳不稳定、什么时候开始漂」，而不是靠单张图下结论。
# 做法：以常量位置 (194,142) 为中心，在 ±14px 内每 2px 试一次，用「白像素掩码 Jaccard 差」找最像的位置；
#       同时打印常量位置下的 dist。dist 越小越像（<=0.60 才算命中）。
# 只读。
# 状态：进行中（常驻离线普查工具，2026-12-19 标注）
# 复用：反复使用（只读普查，可对历史截图反复运行，不点击、不写文件）
Add-Type -AssemblyName System.Drawing
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$pic = Join-Path $root '测试图片集'
if (-not $TplDir) { $TplDir = Join-Path $root 'packages\wx-minigame-operator\skills\wechat-minigame-automation\assets' }

$BX = 61; $BY = 47
$CX = 194; $CY = 142   # 当前常量左上角

function Get-Mask([System.Drawing.Bitmap]$b, [int]$ox, [int]$oy, [int]$w, [int]$h) {
    $m = New-Object bool[] ($w * $h)
    for ($y = 0; $y -lt $h; $y++) { for ($x = 0; $x -lt $w; $x++) {
        $c = $b.GetPixel($ox + $x, $oy + $y)
        if ($c.R -gt 170 -and $c.G -gt 170 -and $c.B -gt 170) { $m[$y * $w + $x] = $true }
    } }
    return ,$m
}
function Get-Diff($a, $b) {
    $inter = 0; $uni = 0
    for ($i = 0; $i -lt $a.Count; $i++) {
        if ($a[$i] -or $b[$i]) { $uni++ }
        if ($a[$i] -and $b[$i]) { $inter++ }
    }
    if ($uni -eq 0) { return 1.0 }
    return 1.0 - ($inter / $uni)
}

$tOn = Get-Mask ([System.Drawing.Bitmap]::new("$TplDir\btn_auto_on.png")) 0 0 $BX $BY
$tOff = Get-Mask ([System.Drawing.Bitmap]::new("$TplDir\btn_auto_off.png")) 0 0 $BX $BY

$files = @(
    (Join-Path $pic '回归图片\战斗画面样本-20261101-2325.png'),
    (Join-Path $pic '回归图片\截图-结算-20261028a.png'),
    (Join-Path $pic '回归图片\结算三栏布局-20261028.png'),
    (Join-Path $pic '运行截图\航路-邦庄航路自动战斗中-20261106-0937.png'),
    (Join-Path $pic '运行截图\深渊-角色5冥渊入口3战斗-20261106-0959.png'),
    (Join-Path $pic '运行截图\结算-点空白收起后三栏面板-20261106-0928.png'),
    (Join-Path $pic '回归图片\战斗画面-自动开-20261108.png'),
    (Join-Path $pic '回归图片\战斗画面-自动关-20261108.png'),
    (Join-Path $pic '回归图片\结算页-练习模式-20261108.png')
)

"模板 = $TplDir"
"{0,-40} {1,10} {2,14} {3,10}" -f '图片', '常量位dist', '最佳偏移', '最佳dist'
'{0,-40} {1,10} {2,14} {3,10}' -f ('-' * 36), ('-' * 8), ('-' * 12), ('-' * 8)
foreach ($f in $files) {
    if (-not (Test-Path $f)) { continue }
    $b = [System.Drawing.Bitmap]::new($f)
    $d0 = 9.0
    if (($CX + $BX) -lt $b.Width -and ($CY + $BY) -lt $b.Height) {
        $m0 = Get-Mask $b $CX $CY $BX $BY
        $d0 = [math]::Min((Get-Diff $m0 $tOn), (Get-Diff $m0 $tOff))
    }
    $best = 9.0; $bdx = 0; $bdy = 0
    foreach ($dy in -14, -12, -10, -8, -6, -4, -2, 0, 2, 4, 6, 8, 10, 12, 14) {
        $yy = $CY + $dy
        if ($yy -lt 0 -or ($yy + $BY) -ge $b.Height) { continue }
        foreach ($dx in -14, -12, -10, -8, -6, -4, -2, 0, 2, 4, 6, 8, 10, 12, 14) {
            $xx = $CX + $dx
            if ($xx -lt 0 -or ($xx + $BX) -ge $b.Width) { continue }
            $m = Get-Mask $b $xx $yy $BX $BY
            $d = [math]::Min((Get-Diff $m $tOn), (Get-Diff $m $tOff))
            if ($d -lt $best) { $best = $d; $bdx = $dx; $bdy = $dy }
        }
    }
    "{0,-40} {1,10} {2,14} {3,10}" -f (Split-Path -Leaf $f), [math]::Round($d0, 3), "($bdx,$bdy)", [math]::Round($best, 3)
    $b.Dispose()
}
