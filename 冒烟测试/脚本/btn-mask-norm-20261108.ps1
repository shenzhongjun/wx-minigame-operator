param([int[]]$Thresholds = @(140, 170, 200))
# btn-mask-norm-20261108.ps1 — 模板匹配改用「区域归一化后黑白」再比
# 背景：模板与实拍是同一个按钮同一行字，但实拍被半透明底盘后的场景色压暗，
#   RGB>170 的绝对阈值把大量白像素判成非白 → Jaccard 掉到 0.9+（越小越像，0.6 才算命中）。
# 做法：灰度 → 区域内 min/max 拉伸到 0~255 → 再按阈值二值化。这样「亮不亮」不再影响形状比对。
# 判据不变，只换取掩码的算法；只读实验，不改源码。
Add-Type -AssemblyName System.Drawing
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$sc = Join-Path $root 'packages\wx-minigame-operator\skills\wechat-minigame-automation\scripts'
$assets = Join-Path $sc '..\assets'
$pic = Join-Path $root '测试图片集'
. (Join-Path $sc '_wxcommon.ps1')

$BX0 = 187; $BY0 = 138; $BW = 61; $BH = 46
$GX0 = 202; $GY0 = 69; $GW = 31; $GH = 31

function Get-MaskNorm([System.Drawing.Bitmap]$b, [int]$ox, [int]$oy, [int]$w, [int]$h, [int]$th) {
    $g = New-Object double[] ($w * $h)
    $mn = 255.0; $mx = 0.0
    for ($y = 0; $y -lt $h; $y++) { for ($x = 0; $x -lt $w; $x++) {
        $c = $b.GetPixel($ox + $x, $oy + $y)
        $v = 0.299 * $c.R + 0.587 * $c.G + 0.114 * $c.B
        $g[$y * $w + $x] = $v
        if ($v -lt $mn) { $mn = $v }
        if ($v -gt $mx) { $mx = $v }
    } }
    $span = $mx - $mn; if ($span -lt 1) { $span = 1 }
    $m = New-Object bool[] ($w * $h)
    for ($i = 0; $i -lt $g.Count; $i++) {
        $n = ($g[$i] - $mn) / $span * 255
        if ($n -gt $th) { $m[$i] = $true }
    }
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
    @{ n = '今天-练习模式-战斗'; p = Join-Path $env:TEMP 'wrx\p2.png' }
    @{ n = '今天-练习模式-结算'; p = Join-Path $env:TEMP 'wrx\q1.png' }
    @{ n = '11-01-战斗样本';     p = Join-Path $pic '回归图片\战斗画面样本-20261101-2325.png' }
    @{ n = '11-06-航路战斗';     p = Join-Path $pic '运行截图\航路-邦庄航路自动战斗中-20261106-0937.png' }
    @{ n = '11-06-深渊战斗';     p = Join-Path $pic '运行截图\深渊-角色5冥渊入口3战斗-20261106-0959.png' }
)

foreach ($th in $Thresholds) {
    $tOn = Get-MaskNorm ([System.Drawing.Bitmap]::new("$assets\btn_auto_on.png")) 0 0 $BW $BH $th
    $tOff = Get-MaskNorm ([System.Drawing.Bitmap]::new("$assets\btn_auto_off.png")) 0 0 $BW $BH $th
    $tG = Get-MaskNorm ([System.Drawing.Bitmap]::new("$assets\btn_gear.png")) 0 0 $GW $GH $th
    "--- 归一化阈值 $th ---"
    "{0,-20} {1,7} {2,7} {3,7}" -f '样本', 'auto开', 'auto关', '齿轮'
    foreach ($s in $samples) {
        if (-not (Test-Path $s.p)) { continue }
        $b = [System.Drawing.Bitmap]::new($s.p)
        $mOn = Get-MaskNorm $b $BX0 $BY0 $BW $BH $th
        $mG = Get-MaskNorm $b $GX0 $GY0 $GW $GH $th
        $b.Dispose()
        "{0,-20} {1,7} {2,7} {3,7}" -f $s.n, (Get-Diff $mOn $tOn), (Get-Diff $mOn $tOff), (Get-Diff $mG $tG)
    }
    ""
}
