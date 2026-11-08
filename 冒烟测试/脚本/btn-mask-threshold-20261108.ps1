param([int[]]$Thresholds = @(170, 190, 210, 230, 245))
# btn-mask-threshold-20261108.ps1 — 齿轮/自动战斗按钮模板匹配的「黑白阈值」离线对比
# 背景：2026-11-08 探针在练习模式战斗画面报 UNKNOWN（齿轮相似度 0.77、自动 0.92），
#   用户指出「齿轮和自动战斗都是有背景的，背景一换还能像吗」。
#   现判据 Get-WxBmpMask 是 RGB 各自 >170 才算白，半透明底盘会透出场景色，背景一亮就混进假白点。
# 本脚本只做实验：把「模板」和「实拍」都按灰度二值化，扫几档阈值，看哪档能把
#   开/关/齿轮三态分开（理想：目标态 <=0.35，其它态 >=0.55）。
# 只读、不改源码、不动游戏。
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$sc = Join-Path $root 'packages\wx-minigame-operator\skills\wechat-minigame-automation\scripts'
$assets = Join-Path $sc '..\assets'
$pic = Join-Path $root '测试图片集'
. (Join-Path $sc '_wxcommon.ps1')

$BX0 = 187; $BY0 = 138; $BX1 = 247; $BY1 = 183
$GX0 = 202; $GY0 = 69; $GX1 = 232; $GY1 = 99

function Get-Mask([System.Drawing.Bitmap]$b, [int]$ox, [int]$oy, [int]$w, [int]$h, [int]$th) {
    $m = New-Object bool[] ($w * $h)
    for ($y = 0; $y -lt $h; $y++) { for ($x = 0; $x -lt $w; $x++) {
        $c = $b.GetPixel($ox + $x, $oy + $y)
        $g = 0.299 * $c.R + 0.587 * $c.G + 0.114 * $c.B
        if ($g -gt $th) { $m[$y * $w + $x] = $true }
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
    return [math]::Round(1.0 - ($inter / $uni), 3)
}

$samples = @(
    @{ n = '今天-圣殿练习模式-战斗中'; p = Join-Path $env:TEMP 'wrx\p2.png' }
    @{ n = '今天-圣殿练习模式-结算';   p = Join-Path $env:TEMP 'wrx\q1.png' }
    @{ n = '11-01-战斗样本(曾完美匹配)'; p = Join-Path $pic '回归图片\战斗画面样本-20261101-2325.png' }
    @{ n = '11-06-航路自动战斗';        p = Join-Path $pic '运行截图\航路-邦庄航路自动战斗中-20261106-0937.png' }
    @{ n = '11-06-深渊入口3战斗';       p = Join-Path $pic '运行截图\深渊-角色5冥渊入口3战斗-20261106-0959.png' }
)

foreach ($th in $Thresholds) {
    $tOn = Get-Mask (New-Object System.Drawing.Bitmap "$assets\btn_auto_on.png") 0 0 ($BX1 - $BX0 + 1) ($BY1 - $BY0 + 1) $th
    $tOff = Get-Mask (New-Object System.Drawing.Bitmap "$assets\btn_auto_off.png") 0 0 ($BX1 - $BX0 + 1) ($BY1 - $BY0 + 1) $th
    $tGear = Get-Mask (New-Object System.Drawing.Bitmap "$assets\btn_gear.png") 0 0 ($GX1 - $GX0 + 1) ($GY1 - $GY0 + 1) $th
    "--- 阈值 $th ---"
    "{0,-28} {1,7} {2,7} {3,7}" -f '样本', 'auto开', 'auto关', '齿轮'
    foreach ($s in $samples) {
        if (-not (Test-Path $s.p)) { "{0,-28} (缺图)" -f $s.n; continue }
        $b = New-Object System.Drawing.Bitmap $s.p
        $mOn = Get-Mask $b $BX0 $BY0 ($BX1 - $BX0 + 1) ($BY1 - $BY0 + 1) $th
        $mGear = Get-Mask $b $GX0 $GY0 ($GX1 - $GX0 + 1) ($GY1 - $GY0 + 1) $th
        $b.Dispose()
        "{0,-28} {1,7} {2,7} {3,7}" -f $s.n, (Get-Diff $mOn $tOn), (Get-Diff $mOn $tOff), (Get-Diff $mGear $tGear)
    }
    ""
}
