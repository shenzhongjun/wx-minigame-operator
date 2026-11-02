# town4-judge-test.ps1 — town 页四条件判据离线测试（开发侧，2026-10-31）
# 条件1 选角OCR(wxocr town任务) / 条件2 战力条(暗红探针) / 条件3 福利(金色探针) / 条件4 商城(金色探针)
# 输入：整窗/画布截图（自动检测55px标题栏+画布垂直居中并归一化到设计1138x708）或已归一化图
# 用法：powershell -File town4-judge-test.ps1  （图片清单写死在 $imgs）
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$wxocr = 'C:\Users\zhouyijie\.workbuddy\plugins\marketplaces\my-experts\plugins\wx-minigame-operator\skills\wechat-minigame-automation\scripts\wxocr.ps1'
$outDir = 'C:\Users\zhouyijie\WorkBuddy\游戏\冒烟测试'

# 正样本（用户提供的4张主城图）+ 负样本（wx-verify 已归一化非主城图）
$imgs = @(
    @{ p='C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\运行截图\town判据测试-正1-雪地.jpg';  tag='正1雪地' }
    @{ p='C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\运行截图\town判据测试-正2-酒馆菜单.jpg'; tag='正2酒馆菜单' }
    @{ p='C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\运行截图\town判据测试-正3-雪地挂件.jpg'; tag='正3雪地挂件' }
    @{ p='C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\运行截图\town判据测试-正4-街道烟花.jpg'; tag='正4街道烟花' }
    @{ p='C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\运行截图\刷图-第1轮结算页-20261030-0117.png'; tag='负-结算两栏' }
    @{ p='C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\运行截图\刷图-第2轮关卡页3-20261030-0130.png'; tag='负-关卡详情' }
    @{ p='C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\运行截图\副本页网格采样-20261029-2358.png'; tag='负-副本页' }
    @{ p='C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\运行截图\刷图-第2轮失败-20261030-0136.png'; tag='负-战斗中' }
    @{ p='C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\运行截图\界面关闭测试-20261030-0002.png'; tag='负-副本页2' }
    @{ p='C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\运行截图\d26_c2_relogin10_charsel.png'; tag='负-选角页' }
)

# 探针区域与阈值（设计坐标，2026-10-31 二轮诊断定版）
$regPower  = @(230,132,370,172)   # 战力条暗红（正样本1300-1700，负0）阈值300
$regWelfare= @(658,60,735,155)    # 福利图标+文字带暗金（正~490）阈值100
$regShop   = @(848,80,895,115)    # 商城图标金（正~220）阈值60
$thrPower=300; $thrWelfare=100; $thrShop=60

function Get-Normalized([string]$path) {
    $src = New-Object System.Drawing.Bitmap $path
    if ($src.Width -eq 1138 -and $src.Height -eq 708) { return $src }
    $S = $src.Width / 1138.0
    # 检测顶部55px标题栏：上带内近白像素占比
    $bandH = [int][math]::Round(55 * $S)
    if ($bandH -lt 5) { $bandH = 5 }
    $whiteCnt = 0; $totCnt = 0
    for ($y = 2; $y -lt $bandH; $y += 4) {
        for ($x = 0; $x -lt $src.Width; $x += 8) {
            $c = $src.GetPixel($x, $y); $totCnt++
            if ($c.R -gt 200 -and $c.G -gt 200 -and $c.B -gt 200) { $whiteCnt++ }
        }
    }
    $hasChrome = ($totCnt -gt 0 -and ($whiteCnt / $totCnt) -gt 0.5)
    if ($hasChrome) {
        $gap = $src.Height - 55 - [int][math]::Round(653 * $S)
        if ($gap -lt 0) { $gap = 0 }
        $yBase = 55 + [int][math]::Round($gap / 2.0)
    } else {
        # 无标题栏：应为纯画布（长宽比≈1138:653）
        $ratio = $src.Height / $src.Width
        if ([math]::Abs($ratio - (653.0/1138.0)) -gt 0.03) { throw "无法识别的截图形态 ${$src.Width}x${$src.Height}（无标题栏且非画布比例）" }
        $yBase = 0
    }
    $dst = New-Object System.Drawing.Bitmap 1138, 708
    $g = [System.Drawing.Graphics]::FromImage($dst)
    $g.Clear([System.Drawing.Color]::White)
    $srcW = [int][math]::Round(1138 * $S); $srcH = [int][math]::Round(653 * $S)
    $dstRect = New-Object System.Drawing.Rectangle 0, 55, 1138, 653
    $g.DrawImage($src, $dstRect, 0, $yBase, $srcW, $srcH, [System.Drawing.GraphicsUnit]::Pixel)
    $g.Dispose(); $src.Dispose()
    return $dst
}

function Count-Pred($bmp, $reg, $pred) {
    $n = 0
    for ($y = $reg[1]; $y -le $reg[3]; $y++) {
        for ($x = $reg[0]; $x -le $reg[2]; $x++) {
            if (& $pred $bmp.GetPixel($x, $y)) { $n++ }
        }
    }
    return $n
}
$predGold    = { param($c) ($c.R -ge 170 -and $c.G -ge 120 -and $c.B -le 140 -and ($c.R - $c.B) -ge 60) }
$predDarkRed = { param($c) ($c.R -ge 100 -and $c.R -le 235 -and $c.G -lt 80 -and $c.B -lt 80 -and ($c.R - $c.G) -gt 60) }

"img | OCR_town | 战力条 | 福利 | 商城 | 三探针判定（战力≥$thrPower 福利≥$thrWelfare 商城≥$thrShop）"
foreach ($it in $imgs) {
    if (-not (Test-Path $it.p)) { "{0} | ERR 图片不存在: {1}" -f $it.tag, $it.p; continue }
    $bmp = Get-Normalized $it.p
    $normPath = Join-Path $outDir ('norm-' + $it.tag + '.png')
    $bmp.Save($normPath)
    $areaP = ($regPower[2]-$regPower[0]+1)*($regPower[3]-$regPower[1]+1)
    $areaW = ($regWelfare[2]-$regWelfare[0]+1)*($regWelfare[3]-$regWelfare[1]+1)
    $areaS = ($regShop[2]-$regShop[0]+1)*($regShop[3]-$regShop[1]+1)
    $cP = Count-Pred $bmp $regPower $predDarkRed
    $cW = Count-Pred $bmp $regWelfare $predGold
    $cS = Count-Pred $bmp $regShop $predGold
    $ocrOut = & $wxocr -Img $normPath -Task town 2>&1
    $bmp.Dispose()
    $vP = ($cP -ge $thrPower); $vW = ($cW -ge $thrWelfare); $vS = ($cS -ge $thrShop)
    $verdict = 'P{0} W{1} S{2}' -f $(if($vP){'✔'}else{'✘'}), $(if($vW){'✔'}else{'✘'}), $(if($vS){'✔'}else{'✘'})
    "{0} | {1} | {2} | {3} | {4} | {5}" -f $it.tag, ($ocrOut -join ' '), $cP, $cW, $cS, $verdict
}
