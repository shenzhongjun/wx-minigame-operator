# _wxcore.ps1 — 同进程模块库（模块化试点，2026-10-31）
# 契约：输出三档 0/2/其它 + 函数**只返回对象、不输出裸字符串**（裸字符串会污染返回值，环境坑 §2）；
#       文本格式化与退出码由薄壳脚本负责。
# 依赖：调用方必须先 dot-source _wxcommon.ps1（几何换算/像素缓冲/匹配函数都在那里）。
# 判定入口（2026-12-27 收束）：认画面 = Invoke-WxScreenJudge（唯一只读判定）；
#   弹窗文字分类 = Invoke-WxPopup（wxpopup 薄壳单用）；动作在 _wxflow.ps1（Invoke-WxPopupGuard / Wait-WxState）。
# 约定：模块函数只返回对象、不输出裸字符串；文本格式化与退出码由薄壳脚本负责。

# ================= 画面判定区域 / 阈值（judge 与 Invoke-WxPopup 共用，只此一份）=================
$script:WxGoldProbeBox = @(440, 470, 800, 560)   # 金框：仅诊断字段 Gold，不参与判定
$script:WxGoldBtnBox   = @(600, 488, 780, 532)   # 金确定钮守卫带：≥400 才算「疑似弹窗，去读正文」
$script:WxPopupBodyBox = @(350, 348, 800, 408)   # 弹窗正文带
$script:WxStamBox      = @(420, 380, 760, 540)   # 体力/门票弹窗绿字区
$script:WxGoldBtnThr   = 400
$script:WxStamThr      = 60

# ================= 结果对象构造 =================
function New-WxJudgeResult {
    param(
        [string]$Kind = "UNKNOWN", [string]$Value = "", [int]$Gold = 0, [int]$GoldBtn = 0,
        [int]$Stam = 0, [string]$Raw = "", [string]$Err = "", [int]$ExitCode = 0
    )
    [pscustomobject]@{
        Kind = $Kind; Value = $Value; Gold = $Gold; GoldBtn = $GoldBtn; Stam = $Stam
        Raw = $Raw; Err = $Err; ExitCode = $ExitCode
    }
}

function New-WxPopupResult {
    param(
        [int]$ExitCode = 0, [string]$Err = "", [string]$Popup = "POPUP_UNKNOWN",
        [int]$GoldBtn = 0, [string]$OcrRaw = ""
    )
    [pscustomobject]@{
        ExitCode = $ExitCode; Err = $Err; Popup = $Popup
        GoldBtn = $GoldBtn; OcrRaw = $OcrRaw
    }
}

# ================= probe 私有像素计数（原 wxprobe.ps1 内联函数，逻辑零改动）=================
# 谓词整数 id：1=金按钮 2=绿字 3=白字 4=暗红战力 5=town金色 6=hp混合
function Get-WxPxCount([int]$x0, [int]$y0, [int]$x1, [int]$y1, [int]$pred) {
    $buf = $script:PxBuf; $st = $script:PxStride; $bp = $script:PxBpp; $n = 0
    for ($y = $y0; $y -le $y1; $y += 2) {
        $row = $y * $st
        for ($x = $x0; $x -le $x1; $x += 2) {
            $i = $row + ($x * $bp)
            $b = $buf[$i]; $g = $buf[$i + 1]; $r = $buf[$i + 2]
            if ($pred -eq 1) { if ($r -gt 200 -and $g -gt 140 -and $b -lt 110 -and ($r - $b) -gt 90) { $n++ } }
            elseif ($pred -eq 2) { if ($g -gt 170 -and ($g - $r) -gt 50 -and ($g - $b) -gt 50) { $n++ } }
            elseif ($pred -eq 3) { if ($r -gt 215 -and $g -gt 215 -and $b -gt 215) { $n++ } }
            elseif ($pred -eq 4) { if ($r -ge 100 -and $r -le 235 -and $g -lt 80 -and $b -lt 80 -and ($r - $g) -gt 60) { $n++ } }
            elseif ($pred -eq 5) { if ($r -ge 170 -and $g -ge 120 -and $b -le 140 -and ($r - $b) -ge 60) { $n++ } }
            else { if ((($g -gt 140 -and ($g - $r) -gt 40 -and ($g - $b) -gt 40)) -or ($r -gt 170 -and ($r - $g) -gt 60)) { $n++ } }
        }
    }
    return $n
}
# ================= 主城身份判定（2026-11-10 用户定版 · 唯一实现）=================
# 判据：顶部四按钮命中 ≥2  **或**  底部四按钮命中 ≥2。两路都是**肯定式**：
#   「看到了主城独有的东西」才算主城；OCR 读空/读错一律记 0 命中 → 判「不是主城」。
#   （反例教训：曾用「标题不含公会」当主城判据，OCR 读空也成立，导致公会页被误判成主城。）
#
# 框都放大留了余量（用户 2026-11-10 要求）：
#   顶部 (660,100)-(1040,175)：右沿到 1040 容「交易行」整串（实测该按钮比另三个低约 12px，
#     所以 y 下沿放到 175）；左沿 660 从「福利」留白起手；上沿 100 避开小地图与头像。
#   底部 (735,628)-(1137,702)：盖住「角色/强化/冒险/背包」四个标签，x 左沿 735 留白、
#     右沿到客户区右缘 1137；y 上沿 628 给行检测留白、下沿 702 不切画布底。
#   F=16（与 pagetitle 同档）：F=14 在缩放 1.1 下会把「交易行」读丢。
#
# 实测分离度（离线 15 类样本，2026-11-10）：
#   主城 3 张：顶部 4/4、底部 4/4；公会页 2 张、签到面板、挂机弹窗、图鉴页、副本页、
#   深渊选图、关卡页、结算、战斗 —— 两路**全部 0 命中**。
#   唯一例外：选角页两路都满票（与主城同景、底部工具栏本来就在），已知局限，与旧探针一致。
#
# 为什么废弃旧判据（townVotes = 战力条暗红 + 福利暗金 + 商城金 ≥2）：
#   公会页顶栏的货币金标命中「福利/商城」、红色公会旗帜命中「战力条」→ 五尺寸全部误报 TOWN_PAGE。
$script:WxTownTopBox = @(660, 100, 1040, 175)
$script:WxTownTopKws = @('福利', '活动', '商城', '交易行')
$script:WxTownBotBox = @(735, 628, 1137, 702)
$script:WxTownBotKws = @('角色', '强化', '冒险', '背包')
$script:WxTownMinHits = 2

# 关键字命中数（逐词各算一票，用 Test-WxKwHit 的字符级容错）
function Get-WxKwHits([string]$text, [string[]]$kws) {
    $n = 0
    foreach ($k in $kws) { if (Test-WxKwHit $text $k) { $n++ } }
    return $n
}

# IN : 游戏窗口在前台（或 -Img 传完整客户区截图）
# OUT: IsTown / Top(raw+hits) / Bot(raw+hits) / Err
#      顶部已满票时短路，不再跑底部 OCR（Bot 记 '(skipped)'、BotHits=-1），实机主城因此只付一次 OCR。
#
# ⚠️ 每个带**按倍数序列试，命中≥2 即停**（2026-11-10 晚补，发布前审查发现）：
#   单一 F=16 在 S=1.0（1138×708）与 S≈1.25（1420×871）顶部带**整块读空**（实测 hits=0），
#   于是主城被判成非主城、公会链 A 段直接 exit 2。根因是 OCR 对「框尺寸×倍数」敏感（与 pagetitle 同病）。
#   实测四个尺寸（1000/1138/1400/1420）：F=8 顶部恒 ≥2 命中，F=12 除 1400 外命中，F=16 两处读空。
#   故顺序取 8 → 12 → 16，正常主城只跑一次 OCR（F=8），异常时才多试。
$script:WxTownFs = @(8, 12, 16)

function Get-WxBandBest([int]$Pid2, [string]$Img, [int[]]$Box, [string[]]$Kws) {
    $best = @{ Raw = ''; Hits = 0; F = 0; Err = '' }
    foreach ($f in $script:WxTownFs) {
        $o = Invoke-WxOcr -Pid2 $Pid2 -Img $Img -X0 $Box[0] -Y0 $Box[1] -X1 $Box[2] -Y1 $Box[3] -F $f
        # 出错 ≠ 读空（2026-11-11 补）：前台守卫拒绝 / 区域非法 / 窗口过小都走 Err。
        # 原来会把 Err 当 hits=0 继续试 F=12/16，白烧约 3 秒，最后把真错误降级成「不是主城」。
        # 现在立刻返回带 Err 的结果，交由调用方判「判不了」，不许伪装成「不是」。
        if ("$($o.Err)" -ne '') { return @{ Raw = ''; Hits = 0; F = $f; Err = "$($o.Err)" } }
        $raw = "$($o.Raw)"
        $hits = Get-WxKwHits $raw $Kws
        if ($best.Raw -eq '' -or $hits -gt $best.Hits) { $best = @{ Raw = $raw; Hits = $hits; F = $f; Err = '' } }
        if ($hits -ge $script:WxTownMinHits) { return $best }
    }
    return $best
}

function Test-WxTownPage {
    param([int]$Pid2 = 0, [string]$Img = "")

    $top = Get-WxBandBest $Pid2 $Img $script:WxTownTopBox $script:WxTownTopKws
    if ($top.Hits -ge $script:WxTownMinHits) {
        return @{ IsTown = $true; Top = $top.Raw; TopHits = $top.Hits; Bot = '(skipped)'; BotHits = -1; Err = $top.Err }
    }

    $bot = Get-WxBandBest $Pid2 $Img $script:WxTownBotBox $script:WxTownBotKws
    $err = if ($top.Err -ne '') { $top.Err } else { $bot.Err }
    return @{
        IsTown  = ($bot.Hits -ge $script:WxTownMinHits)
        Top     = $top.Raw; TopHits = $top.Hits
        Bot     = $bot.Raw; BotHits = $bot.Hits
        Err     = $err
    }
}

# ================= 统一画面判定（2026-12-27 收束：唯一只读判定入口）=================
# 回答一个问题：这一帧画面是什么？只读，不点击、不修改任何状态。
# IN : -Pid2 实时窗口（须在前台）或 -Img 完整客户区截图（自动归一化到 1138x708）
# OUT: 对象 { Kind; Value; Gold; GoldBtn; Stam; Raw; Err; ExitCode }
#   Kind=PAGE     Value=TOWN / CHARSEL / SETTLE / BATTLE_ON / BATTLE_OFF     （正常页面）
#   Kind=POPUP    Value=IDLE / REVIVE / RELOGIN / UNKNOWN                     （真弹窗；UNKNOWN=有金钮但读不出字、又不是正常页面 → 保守停）
#   Kind=RESOURCE Value=STAMINA_POP                                           （体力/门票说明像素粗判命中，交 Resolve-WxStaminaStop 裁定）
#   Kind=UNKNOWN  Value=UNKNOWN / OCCLUDED                                    （认不出 / 截图纯色）
#   Kind=ERR      看 Err（窗口/前台/尺寸/OCR 故障）
# 判定顺序（便宜的门槛在前，命中铁证即返回）：
#   0) 截一帧 → 算 3 个便宜像素数：金钮带(600,488)-(780,532)、绿字区(420,380)-(760,540)、金框(仅诊断字段，不参与判定)
#   1) 绿字区 ≥60 → RESOURCE（体力/门票/说明弹窗，保持原有最高优先级）
#   2) 结算按钮文字 settlebtn OCR 命中「再来一次/返回城镇」→ 先排资源说明页(TOOLTIP→RESOURCE) → PAGE:SETTLE
#   3) 金钮带 ≥400 → 读弹窗正文(350,348)-(800,408)：其他设备→RELOGIN；未操作/重新登录→IDLE；复活→REVIVE
#      有金钮但读不出已知关键词 → 记「疑似弹窗」，不马上下结论（可能是金色装饰，继续认页面）
#   4) 认正常页面：autobtn OCR → BATTLE_ON/BATTLE_OFF；charsel OCR → CHARSEL；Test-WxTownPage → TOWN
#   5) 都没认出来：疑似弹窗 → POPUP:UNKNOWN（停手）；否则 UNKNOWN（继续等）
# 为什么这样排：金色是斗神火焰/连击金字/金翅膀的常见色，金像素只能当「值不值得读一次弹窗正文」的门；
#   结算文字与页面身份必须排在像素金前面（2026-12-27 C7 圣殿：结算页叠金色连击，Quick 金像素误报 GOLD_DIALOG）。
function Invoke-WxScreenJudge {
    param([int]$Pid2 = 0, [string]$Img = "")

    # ---- 0) 取图 ----
    if ($Img -ne "") {
        if (-not (Test-Path -LiteralPath $Img)) { return (New-WxJudgeResult -Kind "ERR" -Err "image not found: $Img" -ExitCode 4) }
        $imgBmp = New-Object System.Drawing.Bitmap $Img
        if ($imgBmp.Width -lt 200 -or $imgBmp.Height -lt 150) {
            $badW = $imgBmp.Width; $badH = $imgBmp.Height; $imgBmp.Dispose()
            return (New-WxJudgeResult -Kind "ERR" -Err "image ${badW}x${badH} 过小，-Img 需传完整客户区截图" -ExitCode 4)
        }
        if ($imgBmp.Width -ne $WX_DESIGN_W -or $imgBmp.Height -ne $WX_DESIGN_H) {
            $normBmp = Resize-WxBitmapNearest $imgBmp $WX_DESIGN_W $WX_DESIGN_H
            if (-not [object]::ReferenceEquals($normBmp, $imgBmp)) { $imgBmp.Dispose() }
            $imgBmp = $normBmp
        }
    } else {
        $winH = Find-GameWindow -Pid2 $Pid2
        if ($winH -eq [IntPtr]::Zero) { return (New-WxJudgeResult -Kind "ERR" -Err "window not found (pid=$Pid2)" -ExitCode 1) }
        if (-not (Confirm-WxForeground $winH 'judge')) { return (New-WxJudgeResult -Kind "ERR" -Err "game not foreground，判定拒绝（防抓遮挡物）" -ExitCode 7) }
        if (-not (Assert-WxDesignSize -Pid2 $Pid2)) { return (New-WxJudgeResult -Kind "ERR" -Err "窗口无法对齐到设计尺寸 1138x708，判定拒读" -ExitCode 7) }
        $geo = Get-ClientGeometry $winH
        $imgBmp = Get-DesignBitmap $geo
        # 遮挡守卫：网格采样整屏纯色 = 最小化/遮挡/锁屏
        $distinct = @{}
        for ($gy = 0; $gy -lt $imgBmp.Height; $gy += 40) {
            for ($gx = 0; $gx -lt $imgBmp.Width; $gx += 40) { $distinct[$imgBmp.GetPixel($gx, $gy).ToArgb()] = $true }
        }
        if ($distinct.Count -le 2) {
            $imgBmp.Dispose()
            return (New-WxJudgeResult -Kind "UNKNOWN" -Value "OCCLUDED")
        }
    }

    # ---- 1) 便宜的像素数 ----
    Init-PxBuf $imgBmp
    $gp = $script:WxGoldProbeBox; $gbx = $script:WxGoldBtnBox; $sbx = $script:WxStamBox
    $goldN = Get-WxPxCount $gp[0] $gp[1] $gp[2] $gp[3] 1
    $stamN = Get-WxPxCount $sbx[0] $sbx[1] $sbx[2] $sbx[3] 2
    $goldBtnN = Count-PxBox $gbx[0] $gbx[1] $gbx[2] $gbx[3] 1 2 2
    $imgBmp.Dispose()

    $mk = { param($k, $v = "", $raw = "", $err = "", $ec = 0)
        [pscustomobject]@{ Kind = $k; Value = $v; Gold = $goldN; GoldBtn = $goldBtnN; Stam = $stamN; Raw = $raw; Err = $err; ExitCode = $ec }
    }

    if ($stamN -ge $script:WxStamThr) { return (& $mk "RESOURCE" "STAMINA_POP") }

    # ---- 2) 结算文字（语义判据优先于像素金）----
    $settleOcr = Invoke-WxOcr -Pid2 $Pid2 -Img $Img -Task settlebtn
    if ($settleOcr.Err) { return (& $mk "ERR" "" "" "settlebtn OCR: $($settleOcr.Err)" 9) }
    if ($settleOcr.Hit) {
        # 先排「资源道具说明页」：弹窗压在结算页上时「再来一次」仍在右侧可见
        $stamKind = Invoke-WxStaminaKind -Pid2 $Pid2 -Img $Img
        if ($stamKind.Kind -eq "TOOLTIP") { return (& $mk "RESOURCE" "STAMINA_POP" "$($settleOcr.Raw)") }
        return (& $mk "PAGE" "SETTLE" "$($settleOcr.Raw)")
    }

    # ---- 3) 弹窗铁证（金钮带 ≥400 才读正文带）----
    $suspect = $false
    $popRaw = ""
    if ($goldBtnN -ge $script:WxGoldBtnThr) {
        $pbx = $script:WxPopupBodyBox
        $popOcr = Invoke-WxOcr -Pid2 $Pid2 -Img $Img -X0 $pbx[0] -Y0 $pbx[1] -X1 $pbx[2] -Y1 $pbx[3]
        if ($popOcr.Err) { return (& $mk "ERR" "" "" "popup OCR: $($popOcr.Err)" 9) }
        $popRaw = "$($popOcr.Raw)"
        $popCls = Get-WxPopupClass -GoldBtn $goldBtnN -Raw $popRaw
        if ($popCls -eq "POPUP_RELOGIN") { return (& $mk "POPUP" "RELOGIN" $popRaw) }
        if ($popCls -eq "POPUP_IDLE") { return (& $mk "POPUP" "IDLE" $popRaw) }
        if ($popCls -eq "POPUP_REVIVE") { return (& $mk "POPUP" "REVIVE" $popRaw) }
        $suspect = $true
    }

    # ---- 4) 认正常页面（先便宜的 OCR）----
    $autoOcr = Invoke-WxOcr -Pid2 $Pid2 -Img $Img -Task autobtn
    if ($autoOcr.Err) { return (& $mk "ERR" "" "" "autobtn OCR: $($autoOcr.Err)" 9) }
    if ($autoOcr.Class -eq "ON") { return (& $mk "PAGE" "BATTLE_ON" "$($autoOcr.Raw)") }
    if ($autoOcr.Class -eq "OFF") { return (& $mk "PAGE" "BATTLE_OFF" "$($autoOcr.Raw)") }

    $charOcr = Invoke-WxOcr -Pid2 $Pid2 -Img $Img -Task charsel
    if ($charOcr.Err) { return (& $mk "ERR" "" "" "charsel OCR: $($charOcr.Err)" 9) }
    if ($charOcr.Hit) { return (& $mk "PAGE" "CHARSEL" "$($charOcr.Raw)") }

    $townInfo = Test-WxTownPage -Pid2 $Pid2 -Img $Img
    if ("$($townInfo.Err)" -ne '') { return (& $mk "ERR" "" "" "town OCR: $($townInfo.Err)" 9) }
    if ($townInfo.IsTown) { return (& $mk "PAGE" "TOWN" "$($townInfo.Top)|$($townInfo.Bot)") }

    # ---- 5) 都没认出来 ----
    if ($suspect) { return (& $mk "POPUP" "UNKNOWN" $popRaw) }
    return (& $mk "UNKNOWN" "UNKNOWN" "$($settleOcr.Raw)")
}

# ================= 弹窗文字分类（judge 第 3 步的帮手；wxpopup 薄壳也可单用）=================
# IN : 游戏窗口在前台（或 -Img），画面可能是任意场景
# OUT: Popup 为 POPUP_NONE / POPUP_RELOGIN / POPUP_IDLE / POPUP_REVIVE / POPUP_UNKNOWN
# 说明：只回答「有没有带金确定钮的弹窗、正文写的是哪类」；是不是正常页面由 Invoke-WxScreenJudge 兜底。
function Get-WxPopupClass {
    param([int]$GoldBtn = 0, [string]$Raw = "")
    if ($GoldBtn -lt $script:WxGoldBtnThr) { return "POPUP_NONE" }
    if (Test-WxKwHit $Raw '其他设备') { return "POPUP_RELOGIN" }
    if ((Test-WxKwHit $Raw '未操作') -or (Test-WxKwHit $Raw '重新登录')) { return "POPUP_IDLE" }
    # 复活弹窗：正文带读到「确定复活吗？」（没有「羽毛」二字；6/6 样本含连续「复活」）
    if (Test-WxKwHit $Raw '复活') { return "POPUP_REVIVE" }
    return "POPUP_UNKNOWN"
}

function Invoke-WxPopup {
    param([int]$Pid2 = 0, [string]$Img = "", [switch]$Debug)

    if ($Img -ne "") {
        if (-not (Test-Path -LiteralPath $Img)) { return (New-WxPopupResult -ExitCode 4 -Err "image not found: $Img") }
        $bmp = New-Object System.Drawing.Bitmap $Img
        if ($bmp.Width -lt 200 -or $bmp.Height -lt 150) {
            $badW = $bmp.Width; $badH = $bmp.Height; $bmp.Dispose()
            return (New-WxPopupResult -ExitCode 4 -Err "image ${badW}x${badH} 过小，-Img 需传完整客户区截图")
        }
        if ($bmp.Width -ne $WX_DESIGN_W -or $bmp.Height -ne $WX_DESIGN_H) {
            $norm = Resize-WxBitmapNearest $bmp $WX_DESIGN_W $WX_DESIGN_H
            if (-not [object]::ReferenceEquals($norm, $bmp)) { $bmp.Dispose() }
            $bmp = $norm
        }
    } else {
        $h = Find-GameWindow -Pid2 $Pid2
        if ($h -eq [IntPtr]::Zero) { return (New-WxPopupResult -ExitCode 1 -Err "window not found (pid=$Pid2)") }
        if (-not (Confirm-WxForeground $h 'popup')) { return (New-WxPopupResult -ExitCode 7 -Err "game not foreground（拉回重试后仍不在前台），弹窗分类拒绝（防抓遮挡物）") }
        if (-not (Assert-WxDesignSize -Pid2 $Pid2)) { return (New-WxPopupResult -ExitCode 7 -Err "窗口无法对齐到设计尺寸 1138x708，弹窗分类拒读") }
        $geo = Get-ClientGeometry $h
        $bmp = Get-DesignBitmap $geo
    }

    Init-PxBuf $bmp
    $gbx = $script:WxGoldBtnBox
    $goldBtn = Count-PxBox $gbx[0] $gbx[1] $gbx[2] $gbx[3] 1 2 2

    # OCR 正文带（有金钮才扫）；实时抓图落临时盘复用 -Img，避免二次抓屏竞态
    $raw = ""
    if ($goldBtn -ge $script:WxGoldBtnThr) {
        $pbx = $script:WxPopupBodyBox
        $tmpPng = $Img
        if ($tmpPng -eq "") {
            $tmpPng = Join-Path $env:TEMP ("wrx_popup_" + [guid]::NewGuid().ToString('N') + ".png")
            $bmp.Save($tmpPng, [System.Drawing.Imaging.ImageFormat]::Png)
        }
        # 同进程 OCR（引擎已缓存，约 0.25s）
        $ocr = Invoke-WxOcr -Img $tmpPng -X0 $pbx[0] -Y0 $pbx[1] -X1 $pbx[2] -Y1 $pbx[3]
        if (-not $ocr.Err) { $raw = "$($ocr.Raw)" }
        if ($Img -eq "" -and (Test-Path $tmpPng)) { Remove-Item $tmpPng -Force }
    }
    $bmp.Dispose()

    $cls = Get-WxPopupClass -GoldBtn $goldBtn -Raw $raw
    $exitCode = 0
    if ($cls -eq "POPUP_RELOGIN" -or $cls -eq "POPUP_UNKNOWN") { $exitCode = 3 }
    return (New-WxPopupResult -ExitCode $exitCode -Popup $cls -GoldBtn $goldBtn -OcrRaw $raw)
}

# ============ 冥渊邀请函弹窗身份判定（2026-11-15 标定）============
# IN : 窗口在前台（或 -Img 传完整客户区截图），画面任意
# OUT: Hit=标题行读到「邀请函」/ Raw=识别原文 / Err=抓图或 OCR 失败
# 为什么单独一个判据：这个弹窗**没有金色确定钮**，wxpopup 的金钮门控判不出它；
#   而它与「体力 数量:N」说明页版式完全一样，只有标题不同，所以只能读标题行。
# 判据只回答一件事：**标题是不是邀请函**。不读数量、不读红字、不判够不够
#   （用户 2026-11-14 定版：只要这个弹窗出现就是门票不够 → 换图；红字「材料不足」是瞬时的，
#    全服公告横幅还会压在「数量」行上，所以标题行是唯一稳定信号）。
# 两档倍数：F=6 主档，F=12 补齐档。四档窗口实测（2026-11-15）：
#   1000×624 F=6 只读到 4/5 字、F=12 读全；1138×708 F=6 读全；
#   1252×779 F=6 读 4 字；1400×871 F=6 只剩 2 字、F=8/10/12/16 都读全。
#   所以规则是「F=6 读到 ≥3 字就收，否则补跑 F=12 取更全的那份」，不按尺寸写死倍数。
function Test-WxTicketPopup {
    param([int]$Pid2 = 0, [string]$Img = "")

    $t = $script:WxOcrTasks.ticketpop
    $kw = '邀请函'
    $cnt = {
        param($s)
        if (-not $s) { return 0 }
        $n = 0
        foreach ($ch in $kw.ToCharArray()) { if ($s.Contains($ch)) { $n++ } }
        return $n
    }

    $o = Invoke-WxOcr -Pid2 $Pid2 -Img $Img -Task ticketpop
    if ($o.Err) { return [pscustomobject]@{ Hit = $false; Raw = ""; Err = "$($o.Err)" } }
    $n1 = & $cnt "$($o.Raw)"
    if ($n1 -ge 3) { return [pscustomobject]@{ Hit = $true; Raw = "$($o.Raw)"; Err = "" } }

    $o2 = Invoke-WxOcr -Pid2 $Pid2 -Img $Img -X0 $t.x0 -Y0 $t.y0 -X1 $t.x1 -Y1 $t.y1 -F 12
    if ($o2.Err) { return [pscustomobject]@{ Hit = ($n1 -ge 1); Raw = "$($o.Raw)"; Err = "" } }
    $n2 = & $cnt "$($o2.Raw)"
    $raw = if ($o.Raw -ne "" -and $o2.Raw -ne "") { "$($o.Raw)|$($o2.Raw)" } else { "$($o.Raw)$($o2.Raw)" }
    return [pscustomobject]@{ Hit = (($n1 -ge 1) -or ($n2 -ge 1)); Raw = $raw; Err = "" }
}

# ============ 体力/门票弹窗语义复核（2026-11-08 新增，待办 #1）============
# IN : 调用方已判 STAMINA_POP（本函数只读不点，不改游戏状态）；窗口在前台或传 -Img
# OUT: Kind = TOOLTIP（资源道具说明，点空白关掉即可继续）/ STAMINA（真体力不足）/ TICKET（门票不足，该换图）
#      / UNKNOWN（读不出）/ ERR（抓图失败）；Raw 为 OCR 原文
# 为什么需要：体力/门票弹窗的像素粗判（绿字区 ≥60）在 Invoke-WxScreenJudge 里，这里是语义复核。
#   而游戏里「体力 数量:N」与「冥渊邀请函 数量:N」两种弹窗**版式相同**（正文 + 三个
#   「前往」按钮），像素判据必然同命中 → 门票不足被误当成「体力刷完」，整轮提前收工。
#   实证：11-06 角色1 报停时实读 19/100、角色2 68/100（本该换图继续）；11-08 五角色 5/5 全中，
#   全靠用户特批「每次报停回主城实读体力」人工兜底。
# 做法：**只在像素已判 STAMINA_POP 时**才做一次 OCR 复核（低频路径，不影响每秒轮询的性能），
#   正文带 (380,300)-(800,560) 三档判别（**先判门票，门票关键词更特异**）：
#     含「入场材料」/「邀请函」                → TICKET   门票不足，**该换图不是收工**
#     含「体力」                              → STAMINA  真体力不足，收工
#     都不含                                  → UNKNOWN  读不出（特效遮挡/OCR 失败），调用方保守停机
# 标定样本（4 张，2026-11-08 离线全对，均在 测试图片集\运行截图\）：
#   弹窗-体力数量1真耗尽-20261106-1015.png        → 含「体力」
#   弹窗-角色3-体力数量0真耗尽-20261107.png       → 含「体力」
#   弹窗-冥渊邀请函数量11误判假刷完-20261106-0842.png → 含「入场材料」
#   剧情关卡页-紫色特效误判体力弹窗-20261106-0825.png → 都无（像素误报负样本）
# ⚠ 这段 OCR 只在像素粗判命中（RESOURCE）之后才调用，不进每秒轮询的主判据。
# ⚠ 2026-11-08 14:00 现场更正（重要，推翻了 11-08 上午的判断）：
#   把 3 张「体力/门票弹窗」样本逐张看图核对后发现——**它们根本不是「不足」提示，而是资源道具说明页**
#   （标题「体力 数量:1」「冥渊邀请函 数量:11」+「基础信息 / 获取途径 / 三行前往」）。
#   也就是说：像素判据 STAMINA_POP 命中的其实是「点到资源数字后弹出的道具说明」，
#   只要有人/脚本碰到体力或邀请函数字就会弹，跟「体力刷没刷完」毫无关系。
#   ⇒ 正确处置不是停机、也不是换图，而是**点空白关掉它然后继续刷**（2026-11-08 14:00 实机验证：
#     在关卡详情页点 (1060,680) 空白处，提示立即关闭，探针回到 UNKNOWN）。
#   ⇒ 故新增 TOOLTIP 档，判据取「前往」出现 ≥3 次（获取途径每行一个）或含「基础信息/获取途径」。
#   ⇒ 但它**既是"点到图标的说明"，也是游戏说"不够"的唯一方式**：2026-11-08 14:2x 用户指出
#     「门票最低要 20 个才能进图」，当时页面门票 16/20、说明里数量 11，全是非零值却真进不去。
#     ⇒ 光看这个弹窗分不出"手滑"和"真不够"，只能靠"关了会不会再弹"来分（见 Resolve-WxStaminaStop）。
function Invoke-WxStaminaKind {
    param([int]$Pid2 = 0, [string]$Img = "")

    $tmp = $Img
    $own = $false
    if ($tmp -eq "") {
        $h = Find-GameWindow -Pid2 $Pid2
        if ($h -eq [IntPtr]::Zero) { return [pscustomobject]@{ Kind = "ERR"; Raw = ""; Err = "window not found (pid=$Pid2)" } }
        if (-not (Assert-WxDesignSize -Pid2 $Pid2)) {
            return [pscustomobject]@{ Kind = "ERR"; Raw = ""; Err = "窗口无法对齐到设计尺寸 1138x708" }
        }
        $geo = Get-ClientGeometry $h
        $bmp = Get-DesignBitmap $geo
        $tmp = Join-Path $env:TEMP ("wrx_stam_" + [guid]::NewGuid().ToString('N') + ".png")
        $bmp.Save($tmp, [System.Drawing.Imaging.ImageFormat]::Png)
        $bmp.Dispose()
        $own = $true
    }

    # OCR 区域（2026-11-08 14:00 起扩到 y0=170）：**必须带标题和「数量：N」那一行**。
    #   原来只抓 300~560（正文带），读不到数量，于是「数量:11 点到图标」和「数量:0 真不足」看起来一模一样，
    #   只能统统当成不足停机。扩到 170 后四张样本全部读得出数量（实测 raw）：
    #     体力数量1真耗尽  → 「体力数过：1 基础信息…」   （1，属正常：还剩 1 点，关掉继续刷）
    #     冥渊邀请函数量11 → 「数量：11 基础信息…」      （11，明显是点到图标弹的说明）
    #     角色3体力数量0   → 「数量：0 基础信息…」      （0，这才是真不足）
    #     2026-11-08 现场  → 「冥渊還请函（角色绑定）数量：11 基础信息…」
    $ocr = Invoke-WxOcr -Img $tmp -X0 380 -Y0 170 -X1 800 -Y1 560
    if ($own -and (Test-Path $tmp)) { Remove-Item $tmp -Force }
    if ($ocr.Err) { return [pscustomobject]@{ Kind = "ERR"; Raw = ""; Err = "$($ocr.Err)" } }

    $raw = "$($ocr.Raw)"
    $kind = "UNKNOWN"
    # ① 先取数量。OCR 常把「数量」读成「数过」「数重」，故用「数+最多2字+冒号+数字」的松匹配。
    #    读不出数字就返回 -1（下游按 UNKNOWN 保守停机，绝不猜）。
    $num = -1
    $mNum = [regex]::Match($raw, '数.{0,2}[:：]\s*(\d+)')
    if ($mNum.Success) { $num = [int]$mNum.Groups[1].Value }
    # ② 判「是不是资源道具说明页」：获取途径每行一个「前往」，≥3 个基本可以定；OCR 模糊时
    #    「基础信息」「获取途径」常被读成「豺料获径」，故只作兜底、不当唯一依据。
    $goCount = ([regex]::Matches($raw, '前往')).Count
    $isTooltip = ($goCount -ge 3 -or $raw.Contains('基础信息') -or $raw.Contains('获取途径'))
    # ③ 分档（2026-11-08 14:20 用户纠正后定版）：
    #    ⚠ 「数量：N」是**你手里有多少**，不是够不够——2026-11-08 14:2x 用户明确指出
    #      「门票最低要 20 个才能进图」，而当时页面写着门票 16/20、弹出说明写数量 11/16，
    #      全都不为 0 但确实进不去。所以**数量不能当"够不够"的判据**，只留作诊断信息。
    #    ⇒ 道具说明页统一报 TOOLTIP，由 Resolve-WxStaminaStop 用「关了还弹不弹」来判断真伪：
    #      手滑点到图标弹的，关掉就没了；真不够时点开始战斗/再来一次它还会弹回来。
    #    非道具说明（战斗特效/剧情页误报）→ 保持原判据：门票→TICKET，含「体力」→STAMINA，其余 UNKNOWN。
    #   ⚠ 不许用单字「冥渊」当关键词：剧情关卡页标题「冥渊入口」会命中（误报负样本实测撞过）。
    #    ⚠ 关键词必须走 Test-WxKwHit（N 字容错），不能用 .Contains：OCR 稳定把「邀请函」读成
    #      「還请函」、把「入场材料」读成「豺料」，硬匹配永远不中（2026-11-08 14:2x 实测踩到）。
    if ($isTooltip) { $kind = "TOOLTIP" }
    elseif ((Test-WxKwHit $raw '邀请函') -or (Test-WxKwHit $raw '入场材料')) { $kind = "TICKET" }
    elseif (Test-WxKwHit $raw '体力') { $kind = "STAMINA" }
    return [pscustomobject]@{ Kind = $kind; Raw = $raw; Num = $num; Err = "" }
}

# ============ 停机前的最终裁定：道具说明 → 关掉继续；其余 → 停机（2026-11-08，待办 #1）============
# 为什么单独一层：调用方（wxgrind 两处、状态机）只想知道「继续还是停、停的理由」，不想各写一份关闭逻辑。
#   OUT: Action = CONTINUE（提示已关闭，回去继续等结算/继续轮询）| STOP（该停）
#        Reason = TOOLTIP | STAMINA | TICKET | UNKNOWN | ERR | TOOLTIP_UNCLOSED；Raw/Err 透传 OCR 结果
# 关闭方式：点弹窗外空白 (1060,680)（2026-11-08 14:00 关卡详情页实机验证有效）。
#   关完必须**复探**：万一那是个真弹窗关不掉，或者点空白点出了别的东西，就老实按 STOP 报出去，
#   绝不假设「点了就等于关掉了」。
# ⚠ 「数量：N」是**手里有多少**，不是够不够——2026-11-08 14:2x 用户明确纠正（门票要 ≥20 才能进图，
#   当时 16/20 一样进不去，说明里还写着数量 11）。所以数量只作诊断，绝不拿来判"够不够"。
#   ⇒ 唯一可靠的分辨办法就是 -Attempt：同一处**连续第 2 次**弹同一个说明，说明关掉又弹回来、是真进不去，
#     这时按文案判定缺的是邀请函（TICKET）还是体力（STAMINA）停机，不再无限关下去。
function Resolve-WxStaminaStop {
    param([int]$Pid2 = 0, [int]$DismissX = 1060, [int]$DismissY = 680, [int]$Attempt = 1)

    $sk = Invoke-WxStaminaKind -Pid2 $Pid2
    if ($sk.Kind -eq "TOOLTIP" -and $Attempt -ge 2) {
        # 同上面：必须 N 字容错匹配，否则 OCR 把「邀请函」读成「還请函」就会误判成体力不足。
        $why = if ((Test-WxKwHit $sk.Raw '邀请函') -or (Test-WxKwHit $sk.Raw '入场材料')) { "TICKET" } else { "STAMINA" }
        return [pscustomobject]@{ Action = "STOP"; Reason = $why; Raw = $sk.Raw; Err = "tooltip popped again (attempt $Attempt) -> treat as shortage" }
    }
    if ($sk.Kind -ne "TOOLTIP") {
        return [pscustomobject]@{ Action = "STOP"; Reason = $sk.Kind; Raw = $sk.Raw; Err = $sk.Err }
    }

    # ═══ 关提示：点击 + 复探两步都要验，任何一步没验成都不许当"已关掉" ═══
    # 2026-11-08 代码审查 P0：原实现 `$null = Invoke-WxClick ...` 丢弃返回值、也不看复探 Err，
    #   只用「(复探) State ≠ STAMINA_POP」当关闭证据。后果：点击被前台/最小窗守卫拒掉（exit 7）、
    #   或复探本身失败（Err 时 State 可能是 UNKNOWN）——都会返回 CONTINUE「提示已关闭，继续刷」，
    #   停机理由建立在一件没真正发生的事上。本项目 v1.1.27 就立过「点击返回值必须看」的规矩。
    # 失败一律 Reason="ERR"（不新增 reason 值），由调用方按探针故障 exit 9 处理，不混进体力停机。
    $c = Invoke-WxClick -Steps ("{0}:{1}:900" -f $DismissX, $DismissY) -Pid2 $Pid2
    if ($null -eq $c -or $c.ExitCode -ne 0) {
        $e = if ($c) { "$($c.Err) (exit $($c.ExitCode))" } else { "click returned null" }
        return [pscustomobject]@{ Action = "STOP"; Reason = "ERR"; Raw = $sk.Raw; Err = "dismiss click failed: $e" }
    }
    $pr = Invoke-WxScreenJudge -Pid2 $Pid2
    if ($pr.Err) {
        return [pscustomobject]@{ Action = "STOP"; Reason = "ERR"; Raw = $sk.Raw; Err = "reprobe after dismiss failed: $($pr.Err)" }
    }
    if ($pr.Kind -eq "RESOURCE") {
        return [pscustomobject]@{ Action = "STOP"; Reason = "TOOLTIP_UNCLOSED"; Raw = $sk.Raw; Err = "still popup after dismiss click" }
    }
    return [pscustomobject]@{ Action = "CONTINUE"; Reason = "TOOLTIP"; Raw = $sk.Raw; Err = "" }
}

# ================= OCR（2026-10-31 迁入，带引擎缓存）=================
# 原理不变：设计坐标裁剪 → 灰度反相 → 双三次放大 F 倍 → Windows.Media.Ocr(zh-Hans)。
# ⚠️ 关键优化：OcrEngine 创建（加载 zh-Hans 模型）+ WinRT 程序集加载约 2~2.5s，原实现每次子进程
#    都重建 → 单次 wxocr 实测约 3s（注释里的「~250ms」只是识别本身）。改为进程内缓存引擎后，
#    只有第一次付这个成本，后续每次 <1s。这是重登链最大的单点优化。
$script:WxOcrEngine = $null
$script:WxOcrAsTask = $null
$script:WxOcrAvailable = $null

$script:WxOcrTasks = @{
    autobtn = @{ x0 = 175; y0 = 158; x1 = 275; y1 = 195; kind = 'auto'; f = 12 }
    charsel = @{ x0 = 0; y0 = 56; x1 = 200; y1 = 115; kind = 'kw'; kw = '选择角色'; minhit = 2 }
    # 旧 town 任务（读左上角「选角」二字，区 (140,150)-(270,205)）已于 2026-12-19 删除：
    #   窄区域零容错，实机反复读空（11-24、12-11、12-18、12-19 均有留痕），主城身份统一由
    #   Test-WxTownPage（顶部/底部各四按钮 OCR 命中≥2）+ 探针 TOWN_PAGE 负责。
    server = @{ x0 = 488; y0 = 447; x1 = 638; y1 = 492; kind = 'kw'; kw = '巨龙山脉'; minhit = 2 }
    # 页面名称区（2026-11-10 新增）：主城点进去的、带返回键的页面，返回键右侧必定显示该页面名称。
    # 三框 × 三倍数 **合并**（join）：OCR 对「框尺寸 × 放大倍数」极敏感，而且会给出"错的非空结果"——
    #   同一张公会页在 S=1.0 下 F=8 读成「厶厶」、F=6/F=12/F=16 才读成「公会」；副本页反过来
    #   F=3~6 全空、F≥8 才读得出。所以不做"读到就收工"，而是三路都跑、非空结果拼成 raw，
    #   调用方用「含不含关键字」判（含「公会」=公会页），任一路读对就算命中。
    # 三个倍数都是实测定版（S=窗口宽/1138）：
    #   F=6  1000/1138/1260/1400 四个尺寸全中（唯一全通的一档，故放第一）
    #   F=8  1000/1260/1400 中，1138 读成「厶厶」；F=12 1138/1400 中、1000 读成「厶」
    #   2268×1358（S=1.993）实测：F=6 读「厶」、F=8/12 读对——坏的那一档会随尺寸换位，
    #   说明是「归一化重采样的光栅差异 × 引擎行切分」的抖动，不是区域偏移。
    # 合并时丢弃长度 <minlen(2) 的段：单字「厶」是切分碎片，留着只会污染 raw。
    # 边界实测（2026-11-10 复核，纠正旧说法）：
    #   · y0=52 不是「必须」——标题上沿实测在设计 y≈76，y0 取 62 也能读到字；保留 52 是为了留白，
    #     代价是裁图顶部多出 3 行微信标题栏白边（反色后变成黑带）。曾怀疑黑带是「厶」的成因，
    #     实测把 y0 改 58/62 反而更不稳（F=6 仍读错或读空），故维持 52，别再拿它当调参旋钮。
    #   · 区域必须留白：收窄到 (62,62)-(340,118) 时公会页读空、副本页读成「副，」。
    # 只回文本不做 HIT 判定，调用方拿 Raw 自行比对（例：含「公会」=公会页）。
    # ⚠ 模态弹窗压屏时整页压暗，此区读空属预期，不能据此判「不是页面」。
    pagetitle = @{
        x0 = 45; y0 = 52; x1 = 400; y1 = 150; kind = 'raw'; f = 6; join = $true; minlen = 2
        boxes = @(@(45, 52, 400, 150, 6), @(45, 52, 400, 150, 8), @(45, 52, 400, 150, 12))
    }
    # 冥渊邀请函弹窗身份区（2026-11-15 标定）：只读卡片顶部的标题行「冥渊邀请函」。
    #   卡片实测边界 x≈408-760、y≈147-588（1138×708 设计坐标），标题文字 (515,171)-(613,190)；
    #   区域四边都留了余量（左沿 445 避开物品图标的白框，右沿 675 收在卡片内，上下各留 25px）。
    #   只取标题行不取「数量：N」行：全服公告横幅会压在数量行上，而标题行不被压。
    #   F=6 实测读「冥渊邀请函」，F=8 会丢字读成「冥渊请函」，F=12 又能读全 → 判据用容 2 字（minhit=1，邀/请/函 任中 1 字即过）。
    ticketpop = @{ x0 = 445; y0 = 145; x1 = 675; y1 = 205; kind = 'kw'; kw = '邀请函'; minhit = 1; f = 6 }
    # 「点击空白处关闭」提示带（2026-11-18 标定）：弹窗底部白色小字，出现即说明该弹窗可点空白关掉。
    #   文字带实测 (506,625)-(644,642)（7 字，宽 138 高 17），区域四边留边后取 (490,606)-(660,660)。
    #   **区域中心 (575,633) 就是关闭点**——点字上仍在弹窗内，即使命也照样关闭，故不必另标点击坐标。
    #   判定：7 字池命中 ≥3 即命中（用户 2026-11-18 定），容忍 OCR 丢字；整串读到也直接算命中。
    blankclose = @{ x0 = 490; y0 = 606; x1 = 660; y1 = 660; kind = 'kw'; kw = '点击空白处关闭'; minhit = 3; f = 6 }
    # 结算按钮文字带（2026-12-16 暗之魔域实机标定，2026-12-17 固化）：
    #   用途 = 探针认不出结算页时的 OCR 兜底判据（冥渊紫场景 probe 认不出结算，落 UNKNOWN）。
    #   区域 (800,236)-(1016,410)：纵向罩住「再来一次 y≈270 / 其它关卡 y≈333 / 返回城镇 y≈392」三栏按钮带；
    #     两栏版式（再来一次 y≈270、返回城镇 y≈334）同样落在带内，见 coords.md「结算页两种版式」。
    #   关键字池 = 再来一次 + 返回城镇：三栏只读最上或最下都能命中；minhit=3 允许掉 1 字
    #     （「再来一次」4 字，留容错给描边字/压横幅帧）。
    #   ⚠ 不配 retry：战斗期 MISS 是常态，重扫只会把轮询拖慢；配 boxes 做倍数兜底即可。
    settlebtn = @{
        x0 = 800; y0 = 236; x1 = 1016; y1 = 410; kind = 'kw'; kw = '再来一次'; kw2 = '返回城镇'; minhit = 3
        boxes = @(@(800, 236, 1016, 410, 8), @(800, 236, 1016, 410, 6), @(800, 236, 1016, 410, 10))
    }
    # 主城顶栏体力 topbarstam 已于 2027-01-02 按用户决定删除（主城漏读/误读未根治，只保留副本页读体力）。
    # 副本选择页顶部体力（2027-01-02 标定，样本 4 个取值：体力4.png=10/100，及实机图 37/100、0/100、30/100）：
    #   该页左侧有「日常副本/远古副本」等菜单，体力资源条在右上。
    #   原框 (628,85)-(691,106) 过紧：37/100 在 F8 对，但 30/100 在 F8 漏分子读成「/100」。
    #   改为在亮核框四边外扩 8px 取 (620,77)-(699,114)、固定 F=8：4 个取值全部正则抽出正确值
    #   （行尾偶带反引号如「30/100`」，在「数字/数字」正则匹配之外，不影响抽数）。
    #   适用范围：仅副本选择页且右上资源条无遮挡；主城、战斗、结算、弹窗压屏不适用。
    dungeonpagestam = @{ x0 = 620; y0 = 77; x1 = 699; y1 = 114; kind = 'raw'; f = 8 }
    # 深渊（冥渊）超时空页身份（2026-12-26 标定，同日借 2026-11-08 六卡标定图修正覆盖范围）：
    #   读左下描述区金色标题「超时空」（世界地图→冥渊后到达的「剧情关卡-超时空」页；
    #   同页左侧选中页签也有「超时空」，本框只取底部描述标题，不取页签）。
    #   用途：深渊链「世界地图→冥渊」到达确认——HIT 才继续后续点击，替代人工截图核对过渡（冥渊导航过渡可 >2.5s）。
    #   区域＝文字亮核 bbox(245,589)-(314,609) 四边留余量；F=8 离线+实时均干净读出。
    #   覆盖范围（实测修正）：开启冥渊【前】（右下蓝钮「开启冥渊」、冥渊入口-1~6 卡）与开启【后】
    #     （右下红「冥渊模式」、冥渊入口/炎/森/冰/暗六张魔域卡）是同一页壳，左下标题与描述两态完全相同，
    #     故本任务两态都 HIT，**不能区分是否已开启冥渊**；开启状态确认需另建右下按钮文字判据。
    #   弹窗压屏时此区读空属预期，先归 wxpopup 处置弹窗，不要据此乱点。
    chaostime = @{ x0 = 238; y0 = 584; x1 = 321; y1 = 614; kind = 'kw'; kw = '超时空'; minhit = 2; f = 8 }
    # 副本详情弹窗标题（2026-12-28 标定；远古副本三张卡：堕落圣殿 / 帝国试验场 / 暗精灵遗迹 共用同一标题带）：
    #   只读弹窗中上方标题那一行字（只回原文不判 HIT，调用方按期望的副本名比对——同 pagetitle 口径）。
    #   区域 (470,126)-(660,176) 罩住标题行并四边留白（用户 2026-12-28 定：用中上方副本名那几个字即可）。
    #   离线实测（F=8 单框）：堕落圣殿 18/18 读「堕落圣殿」；帝国试验场 11/11 读「帝国试验场」；
    #     暗精灵遗迹 1/1 读「暗精灵迹」（少 1 字；wxtemple 侧容错 2026-12-28 用户定「都容 2」→ 4 字 MinHit=2、5 字 MinHit=3；
    #     仅 c1_anjingling 一张老样本，待实机补样本）。
    #     负样本——远古副本列表页、结算/战斗/主城/福利页——读空或读不到任何副本名（三个名字全不命中）。
    #   用法：wxtemple.ps1 点卡后轮询本任务，把 raw 与 -Dungeon 对应的副本名做 Test-WxKwHit（容错字数见脚本表）。
    dungeontitle = @{ x0 = 470; y0 = 126; x1 = 660; y1 = 176; kind = 'raw'; f = 8 }
    # 小队突击弹窗标题（2026-12-28 标定；航路进图链的到弹窗确认）：
    #   只读弹窗中上方标题行原文「小队突击」（只回原文不判 HIT，调用方比对——同 pagetitle / dungeontitle 口径）。
    #   区域 (470,126)-(660,176) 与 dungeontitle 同一标题带：实机设计尺寸截图量得标题文字亮像素 bbox
    #     x=521..619、y=145..167（宽 98、高 22），四边留白后同框；F6/F8/F10 均原样读出「小队突击」，取 F8。
    #   ⚠ 别把框收得太紧：试过 (510,135)-(630,175) 反而读成乱码（贴边丢字），保持与 dungeontitle 一致的四边留白。
    #   样本：实机 1 张（2026-12-28 小队突击弹窗）；负样本（副本列表/副本页/远古副本三张详情弹窗）读空或读成其它
    #     弹窗标题，均不含「小队突击」2 字以上 → 不误命中。以后有实机样本可继续补验。
    #   用法：wxhanglu.ps1 点小队突击按钮后轮询本任务，把 raw 与「小队突击」做 Test-WxKwHit（容 2 字 → MinHit=2）。
    squadtitle = @{ x0 = 470; y0 = 126; x1 = 660; y1 = 176; kind = 'raw'; f = 8 }
}

function New-WxOcrResult {
    param([int]$ExitCode = 0, [string]$Err = "", [string]$Task = "", [string]$Kind = "raw",
        [bool]$Hit = $false, [string]$Raw = "", [string]$Class = "", [string]$DebugLine = "")
    [pscustomobject]@{ ExitCode = $ExitCode; Err = $Err; Task = $Task; Kind = $Kind; Hit = $Hit; Raw = $Raw; Class = $Class; DebugLine = $DebugLine }
}

function Initialize-WxOcrEngine {
    if ($null -ne $script:WxOcrAvailable) { return $script:WxOcrAvailable }
    Add-Type -AssemblyName System.Runtime.WindowsRuntime
    $null = [Windows.Storage.Streams.InMemoryRandomAccessStream, Windows.Storage.Streams, ContentType = WindowsRuntime]
    $null = [Windows.Storage.Streams.DataWriter, Windows.Storage.Streams, ContentType = WindowsRuntime]
    $null = [Windows.Graphics.Imaging.BitmapDecoder, Windows.Foundation, ContentType = WindowsRuntime]
    $null = [Windows.Globalization.Language, Windows.Foundation, ContentType = WindowsRuntime]
    $null = [Windows.Media.Ocr.OcrEngine, Windows.Foundation, ContentType = WindowsRuntime]
    $script:WxOcrAsTask = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
            $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
        })[0]
    $engine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromLanguage([Windows.Globalization.Language]::new('zh-Hans-CN'))
    if ($null -eq $engine) { $script:WxOcrAvailable = $false; return $false }
    $script:WxOcrEngine = $engine
    $script:WxOcrAvailable = $true
    return $true
}

function Invoke-WxOcrAwait($op, $type) {
    $t = $script:WxOcrAsTask.MakeGenericMethod($type).Invoke($null, @($op))
    $t.Wait(-1) | Out-Null
    return $t.Result
}

# 单次取图 + 识别（不做 retry，retry 由 Invoke-WxOcr 外层循环处理）
function Invoke-WxOcrOnce {
    param([int]$Pid2 = 0, [string]$Img = "", [string]$Task = "", [int]$X0 = 0, [int]$Y0 = 56,
        [int]$X1 = 200, [int]$Y1 = 115, [int]$F = 8, [switch]$NoInvert, [string]$Kind = "raw",
        $TaskDef = $null, [switch]$Debug)

    if ($Img -ne "") {
        if (-not (Test-Path $Img)) { return (New-WxOcrResult -ExitCode 4 -Err "image not found: $Img" -Task $Task -Kind $Kind) }
        $bmp = New-Object System.Drawing.Bitmap $Img
        if ($bmp.Width -lt 200 -or $bmp.Height -lt 150) {
            $bmp.Dispose()
            return (New-WxOcrResult -ExitCode 4 -Err "image $($bmp.Width)x$($bmp.Height) 过小，-Img 需传完整客户区截图" -Task $Task -Kind $Kind)
        }
        if ($bmp.Width -ne $WX_DESIGN_W -or $bmp.Height -ne $WX_DESIGN_H) {
            $norm = Resize-WxBitmapNearest $bmp $WX_DESIGN_W $WX_DESIGN_H
            if (-not [object]::ReferenceEquals($norm, $bmp)) { $bmp.Dispose() }
            $bmp = $norm
        }
    } else {
        $hwnd = Find-GameWindow -Pid2 $Pid2
        if ($hwnd -eq [IntPtr]::Zero) { return (New-WxOcrResult -ExitCode 1 -Err "window not found (pid=$Pid2)" -Task $Task -Kind $Kind) }
        # 前台守卫（2026-11-11 补）：CopyFromScreen 抓的是「屏幕那块区域」，窗口被盖住时抓到的是盖住它的东西——
        # 图合法、尺寸对、OCR 照跑，只会给出看起来正常的错答案（读成乱码=MISS，或撞上别的窗口文字=假阳性）。
        # 代价：在前台时多一次 GetForegroundWindow（微秒级）；不在前台时会主动拉回，与 probe/click 行为一致。
        if (-not (Confirm-WxForeground $hwnd 'OCR')) {
            return (New-WxOcrResult -ExitCode 7 -Err "game not foreground（拉回重试后仍不在前台），OCR 拒读（防抓遮挡物）" -Task $Task -Kind $Kind)
        }
        if (-not (Assert-WxDesignSize -Pid2 $Pid2)) {
            return (New-WxOcrResult -ExitCode 7 -Err "窗口无法对齐到设计尺寸 1138x708，OCR 拒读" -Task $Task -Kind $Kind)
        }
        $geo = Get-ClientGeometry $hwnd
        $bmp = Get-DesignBitmap $geo
    }

    if ($X1 -ge $bmp.Width -or $Y1 -ge $bmp.Height -or $X0 -lt 0 -or $Y0 -lt 0 -or $X0 -gt $X1 -or $Y0 -gt $Y1) {
        $bmp.Dispose()
        return (New-WxOcrResult -ExitCode 4 -Err "OCR 区域非法 ($X0,$Y0)-($X1,$Y1)" -Task $Task -Kind $Kind)
    }

    # 备图灰度反相交给内嵌 C# 一次性处理（编译结果在同进程只编一次）：纯 PowerShell 逐像素循环无论 GetPixel 还是数组下标都很慢。
    # 灰度公式、PowerShell [int] 的银行家舍入（MidpointRounding.ToEven）与 clamp 与原实现完全一致；输出 Format24bppRgb（无 alpha）。
    if (-not ('WxGrayscalePrep' -as [type])) {
        Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
public static class WxGrayscalePrep {
    public static Bitmap Convert(Bitmap src, int x0, int y0, int w, int h, bool noInvert) {
        int bpp = Image.GetPixelFormatSize(src.PixelFormat) / 8;
        Bitmap work = src;
        bool own = false;
        if (bpp < 24) {
            work = new Bitmap(src.Width, src.Height, PixelFormat.Format32bppArgb);
            using (Graphics g = Graphics.FromImage(work)) g.DrawImage(src, 0, 0, src.Width, src.Height);
            bpp = 32; own = true;
        }
        Rectangle rect = new Rectangle(0, 0, work.Width, work.Height);
        BitmapData sd = work.LockBits(rect, ImageLockMode.ReadOnly, work.PixelFormat);
        int ss = sd.Stride;
        byte[] sb = new byte[ss * work.Height];
        Marshal.Copy(sd.Scan0, sb, 0, sb.Length);
        work.UnlockBits(sd);
        if (own) work.Dispose();

        Bitmap dst = new Bitmap(w, h, PixelFormat.Format24bppRgb);
        BitmapData dd = dst.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.WriteOnly, dst.PixelFormat);
        int ds = dd.Stride;
        byte[] db = new byte[ds * h];
        for (int y = 0; y < h; y++) {
            int srow = (y0 + y) * ss + x0 * (bpp / 8);
            int drow = y * ds;
            for (int x = 0; x < w; x++) {
                int si = srow + x * (bpp / 8);
                int b = sb[si], g = sb[si + 1], r = sb[si + 2];
                int sum = (int)Math.Round(0.299 * r + 0.587 * g + 0.114 * b, MidpointRounding.ToEven);
                int gray = noInvert ? sum : 245 - sum;
                if (gray < 0) gray = 0;
                if (gray > 255) gray = 255;
                int di = drow + x * 3;
                db[di] = (byte)gray; db[di + 1] = (byte)gray; db[di + 2] = (byte)gray;
            }
        }
        Marshal.Copy(db, 0, dd.Scan0, db.Length);
        dst.UnlockBits(dd);
        return dst;
    }
}
'@
    }
    $bw = $X1 - $X0 + 1; $bh = $Y1 - $Y0 + 1
    $gs = [WxGrayscalePrep]::Convert($bmp, $X0, $Y0, $bw, $bh, [bool]$NoInvert)
    $bmp.Dispose()
    $big = New-Object System.Drawing.Bitmap ($bw * $F), ($bh * $F)
    $gr = [System.Drawing.Graphics]::FromImage($big)
    $gr.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $gr.DrawImage($gs, 0, 0, $big.Width, $big.Height)
    $gr.Dispose()
    $gs.Dispose()
    $ms = New-Object System.IO.MemoryStream
    $big.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
    $big.Dispose()
    $bytes = $ms.ToArray()
    $ms.Dispose()

    if (-not (Initialize-WxOcrEngine)) {
        return (New-WxOcrResult -ExitCode 0 -Task $Task -Kind "unavailable" -Raw "UNAVAILABLE")
    }

    $ras = [Windows.Storage.Streams.InMemoryRandomAccessStream]::new()
    $dw = [Windows.Storage.Streams.DataWriter]::new($ras)
    $dw.WriteBytes($bytes)
    Invoke-WxOcrAwait ($dw.StoreAsync()) ([uint32]) | Out-Null
    $dw.DetachStream() | Out-Null
    $ras.Seek(0)
    $decoder = Invoke-WxOcrAwait ([Windows.Graphics.Imaging.BitmapDecoder, Windows.Foundation, ContentType = WindowsRuntime]::CreateAsync($ras)) ([Windows.Graphics.Imaging.BitmapDecoder])
    $sb = Invoke-WxOcrAwait ($decoder.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap])
    $res = Invoke-WxOcrAwait ($script:WxOcrEngine.RecognizeAsync($sb)) ([Windows.Media.Ocr.OcrResult])
    $ras.Dispose()

    $text = ($res.Text -replace '\s+', '')
    $hit = $false; $cls = ""
    if ($Kind -eq 'auto') {
        $cls = "UNKNOWN"
        # 容 2 字（池命中≥2）+ 防互判：两词共享「自动」，ON 须另带「取/消」，OFF 须带「战/斗」且不含「取/消」
        $hasQuXiao = $text.Contains('取') -or $text.Contains('消')
        if ((Test-WxKwHit $text '取消自动' 2) -and $hasQuXiao) { $cls = "ON" }
        elseif ((Test-WxKwHit $text '自动战斗' 2) -and -not $hasQuXiao -and ($text.Contains('战') -or $text.Contains('斗'))) { $cls = "OFF" }
    } elseif ($Kind -eq 'kw') {
        $kw = $TaskDef.kw
        $minhit = 0; if ($TaskDef -and $TaskDef.Contains('minhit')) { $minhit = $TaskDef.minhit }
        $pool = $kw
        $kw2 = ''
        if ($TaskDef -and $TaskDef.Contains('kw2')) { $kw2 = $TaskDef.kw2; $pool = "$kw$kw2" }
        $hit = $text.Contains($kw) -or ($kw2 -ne '' -and $text.Contains($kw2))
        if (-not $hit) { $hit = Test-WxKwHit $text $pool $minhit }
        # must：任务可声明「必须出现的字」，字符池容错命中后还要过这一关，
        # 用于 2 字容错可能丢掉关键区分字的场合（关键字必须在原文出现）。
        if ($hit -and $TaskDef -and $TaskDef.Contains('must')) {
            if (-not $text.Contains([string]$TaskDef.must)) { $hit = $false }
        }
    }
    $dbg = ""
    if ($Debug) { $dbg = "debug: task=$Task region=($X0,$Y0)-($X1,$Y1) scale=$F lines=$($res.Lines.Count) invert=$(-not $NoInvert)" }
    return (New-WxOcrResult -ExitCode 0 -Task $Task -Kind $Kind -Hit $hit -Raw $text -Class $cls -DebugLine $dbg)
}

# IN : 画面任意（或 -Img 传完整客户区截图），不假设任何前置状态
# OUT: Hit=关键字是否命中（kind=kw）/ Class=ON|OFF|UNKNOWN（kind=auto）/ Raw=识别原文（kind=raw）
function Invoke-WxOcr {
    param([int]$Pid2 = 0, [string]$Img = "", [string]$Task = "", [int]$X0 = 0, [int]$Y0 = 56,
        [int]$X1 = 200, [int]$Y1 = 115, [int]$F = 8, [switch]$NoInvert, [switch]$Debug, [int]$RetryLeft = -1)

    $kind = 'raw'
    $t = $null
    if ($Task -ne "") {
        if (-not $script:WxOcrTasks.ContainsKey($Task)) {
            return (New-WxOcrResult -ExitCode 4 -Err "unknown task '$Task'（可用: $($script:WxOcrTasks.Keys -join ', ')）")
        }
        $t = $script:WxOcrTasks[$Task]
        $X0 = $t.x0; $Y0 = $t.y0; $X1 = $t.x1; $Y1 = $t.y1
        $kind = $t.kind
        if ($t.Contains('f')) { $F = $t.f }
    }

    # MISS 重扫：仅实时路径 + 任务配了 retry 才生效（-Img 离线同图恒定，重扫无意义）
    $attempts = 1
    if ($Img -eq "" -and $Task -ne "" -and $null -ne $t -and $t.Contains('retry')) {
        $retryN = if ($RetryLeft -ge 0) { $RetryLeft } else { [int]$t.retry }
        $attempts = $retryN + 1
    }

    # 多框回退（2026-11-10，pagetitle 用）：任务配了 boxes 就按顺序逐框试，读到非空文本即停。
    # 每个框可带自己的放大倍数（第 5 个元素），不带则用任务的 f。
    # 为什么要回退：OCR 对不同（框尺寸 × 放大倍数）组合敏感——同一张公会页，
    #   宽框 F=16 读空、F=8 读成「公会」；副本页反过来只有 F≥8 能读。主框命中就不跑备用框。
    $boxList = @()
    if ($null -ne $t -and $t.Contains('boxes')) {
        foreach ($bx in $t.boxes) {
            $bf = if ($bx.Count -ge 5) { [int]$bx[4] } else { $F }
            $boxList += , @([int]$bx[0], [int]$bx[1], [int]$bx[2], [int]$bx[3], $bf)
        }
    } else {
        $boxList += , @($X0, $Y0, $X1, $Y1, $F)
    }

    $last = $null
    $joined = @()
    # 合并模式的单段最短长度（2026-11-10 收紧）：单字结果（「厶」这类切分碎片）一律丢弃，
    # 否则会污染 raw，让调用方看到「读到东西了」的假象。页面名称最短也有 2 个字。
    $minSeg = 2
    if ($null -ne $t -and $t.Contains('minlen')) { $minSeg = [int]$t.minlen }
    foreach ($bx in $boxList) {
        $X0 = $bx[0]; $Y0 = $bx[1]; $X1 = $bx[2]; $Y1 = $bx[3]; $boxF = $bx[4]
        for ($a = 1; $a -le $attempts; $a++) {
            $current = Invoke-WxOcrOnce -Pid2 $Pid2 -Img $Img -Task $Task -X0 $X0 -Y0 $Y0 -X1 $X1 -Y1 $Y1 -F $boxF -NoInvert:$NoInvert -Kind $kind -TaskDef $t -Debug:$Debug
            if ($current.Err) { return $current }
            $last = $current
            if ($current.Hit) { return $current }
            if ($Task -eq "" -or $current.Kind -eq 'unavailable') { return $current }
            if ($a -lt $attempts) { Start-Sleep -Milliseconds 800 }
        }
        # 合并模式（join，pagetitle 用）：**不能见到非空就收工**——同一张公会页 F=8 会读成
        # 「厶厶」，这是"错的非空"，会把后面能读对的框挡掉。所以每框都跑，非空结果拼起来给调用方，
        # 调用方用「含不含关键字」判定，任一路读对就命中。
        if ($null -ne $t -and $t.Contains('join')) {
            $seg = "$($last.Raw)"
            if ($seg -ne "" -and $seg -ne "UNAVAILABLE" -and $seg.Length -ge $minSeg) { $joined += $seg }
            continue
        }
        # 普通模式（只回文本的任务，如 pagetitle 旧口径）：读到字就收工，不跑备用框
        if ($boxList.Count -gt 1 -and "$($last.Raw)" -ne "" -and "$($last.Raw)" -ne "UNAVAILABLE") { return $last }
    }
    if ($null -ne $t -and $t.Contains('join') -and $joined.Count -gt 0) {
        $last.Raw = ($joined -join '|')
        return $last
    }
    return $last
}

# ================= 点击器（2026-10-31 迁入）=================
# Steps 语法与语义零改动：x:y:delayMs 点击并等待 / w:ms 纯等待 / auto 委托 wxautoensure。
# 迁入收益：链路内每次点击省一次子进程启动（约 1.3s）；重登链全程 6 次点击。
function New-WxClickResult {
    param([int]$ExitCode = 0, [string]$Err = "", [string[]]$Log = @())
    [pscustomobject]@{ ExitCode = $ExitCode; Err = $Err; Log = $Log }
}

# IN : 游戏窗口存在（可被拉前台）
# OUT: Log 内逐条为实际点击落点；ExitCode 0=全部执行完，7=前台/最小窗守卫拒绝，3=auto 步骤失败，1=窗口未找到
# 节拍参数（2026-11-20 新增，默认值与历史写死值完全一致，老调用方行为零变化）：
#   -FocusWaitMs 每次调用拉前台后等待，默认 350；调用方确认已在最前时可传 0
#   -StepGapMs   每步落点前等待，默认 250；高速连点链路可传更小值
function Invoke-WxClick {
    param([string]$Steps = "", [int]$Pid2 = 0, [int]$FocusWaitMs = 350, [int]$StepGapMs = 250)

    $log = New-Object System.Collections.ArrayList
    $h = Find-GameWindow -Pid2 $Pid2
    if ($h -eq [IntPtr]::Zero) { return (New-WxClickResult -ExitCode 1 -Err "window not found (pid=$Pid2)") }
    [WXCommon]::SetForegroundWindow($h) | Out-Null
    if ($FocusWaitMs -gt 0) { Start-Sleep -Milliseconds $FocusWaitMs }
    if (-not (Confirm-WxForeground $h)) {
        return (New-WxClickResult -ExitCode 7 -Err "game not foreground (拉回重试后仍不在前台)，拒绝点击" -Log @("DONE"))
    }
    if (-not (Assert-WxDesignSize $Pid2)) {
        return (New-WxClickResult -ExitCode 7 -Err "窗口无法对齐到设计尺寸 1138x708，拒绝点击" -Log @("DONE"))
    }
    $geo = Get-ClientGeometry $h
    [void]$log.Add("client=$($geo.W)x$($geo.H) origin=$($geo.OX),$($geo.OY) scale=$([math]::Round($geo.S,4))")

    foreach ($step in $Steps.Split(";")) {
        if ($step.Trim() -eq "") { continue }
        if ($step.StartsWith("w:")) { Start-Sleep -Milliseconds ([int]$step.Substring(2)); continue }
        if ($step.Trim() -eq "auto" -or $step.Trim() -eq "autonow") {
            $ens = & (Join-Path $PSScriptRoot 'wxautoensure.ps1') -Pid2 $Pid2 2>&1
            foreach ($l in $ens) { [void]$log.Add("$l") }
            if (($ens -join "`n") -notmatch 'AUTO_ENSURED') {
                [void]$log.Add("AUTO_ENSURE_FAIL(delegated to wxautoensure)")
                [void]$log.Add("DONE")
                return (New-WxClickResult -ExitCode 3 -Log $log.ToArray())
            }
            continue
        }
        $parts = $step.Split(":")
        $x = [int]$parts[0]; $y = [int]$parts[1]
        $d = 250
        if ($parts.Length -gt 2) { $d = [int]$parts[2] }
        # 每步点击前重读几何：窗口在多次点击间可能被移动/改尺寸
        $g = Get-ClientGeometry $h
        $p = ConvertTo-ScreenPoint $g $x $y
        $ax = $p.X; $ay = $p.Y
        if ($StepGapMs -gt 0) { Start-Sleep -Milliseconds $StepGapMs }
        [WXCommon]::SetCursorPos($ax, $ay) | Out-Null
        Start-Sleep -Milliseconds 100
        [WXCommon]::mouse_event(0x0002, 0, 0, 0, [UIntPtr]::Zero)
        Start-Sleep -Milliseconds 70
        [WXCommon]::mouse_event(0x0004, 0, 0, 0, [UIntPtr]::Zero)
        [void]$log.Add("click=$x,$y -> $ax,$ay")
        if ($d -gt 0) { Start-Sleep -Milliseconds $d }
    }
    [void]$log.Add("DONE")
    return (New-WxClickResult -ExitCode 0 -Log $log.ToArray())
}

# ================= 结算「再来一次」按钮扫描（P4，2026-11-01 从 wxgrind 私有实现固化）=================
# 原 wxgrind.Find-RetryY / Resolve-RetryCoords（私有，依赖 $script:grindHwnd）。
# 拆两层：Find-WxRetryY 纯算法（不碰窗口、不管资源），Resolve-WxRetryCoords 负责取图+回退。
# 判据与常量**零改动**：扫描带 BX=915（三点采样 ±25），y 225..444，连续段 >=10px。
# 新增 -Img 支持：可对历史截图离线验扫描结果，不必实机。

function Find-WxRetryY {
    # IN : Bitmap，须已归一化到设计尺寸 1138x708（调用方负责 Dispose，本函数不释放）
    # OUT: 暗红按钮中心 y（设计坐标）；未找到返回 -1
    param([System.Drawing.Bitmap]$Bitmap)
    $bx = 915; $y0 = 225; $scanH = 220
    $hits = New-Object bool[] $scanH
    for ($i = 0; $i -lt $scanH; $i++) {
        $n = 0
        foreach ($dx in @(-25, 0, 25)) {
            $c = $Bitmap.GetPixel($bx + $dx, $y0 + $i)
            if ($c.R -gt 100 -and ($c.R - $c.B) -gt 50 -and $c.G -gt 22 -and $c.G -lt 78) { $n++ }
        }
        $hits[$i] = ($n -ge 2)
    }
    # 找连续命中段：允许 <=6px 断裂，段长 >=10px 才算按钮（过滤细小杂色）
    $i = 0
    while ($i -lt $scanH) {
        if (-not $hits[$i]) { $i++; continue }
        $s = $i; $e = $i; $gap = 0
        $j = $i + 1
        while ($j -lt $scanH) {
            if ($hits[$j]) { $e = $j; $gap = 0 }
            else { $gap++; if ($gap -gt 6) { break } }
            $j++
        }
        if (($e - $s + 1) -ge 10) { return ($y0 + $s + 20) }
        $i = $e + 1
    }
    return -1
}

function New-WxRetryCoordResult {
    param([int]$X = 936, [int]$Y = 269, [bool]$Auto = $false, [string]$Err = "")
    [pscustomobject]@{ X = $X; Y = $Y; Auto = $Auto; Err = $Err }
}

function Resolve-WxRetryCoords {
    # IN : -Img 离线图（隐含扫描）；或 -Pid2 + -EnableScan 实时抓图扫描
    # OUT: @{ X; Y; Auto }  —— Auto=$true 表示坐标来自自动扫描，否则是固定回退值
    # 注：不传 -EnableScan 且无 -Img 时直接返回固定坐标，不起抓图（保持原 wxgrind 默认行为，零漂移）
    param([int]$Pid2 = 0, [string]$Img = "", [switch]$EnableScan,
          [int]$FallbackX = 936, [int]$FallbackY = 269)
    if (-not $EnableScan -and $Img -eq "") { return (New-WxRetryCoordResult -X $FallbackX -Y $FallbackY) }
    $bmp = $null
    try {
        if ($Img -ne "") {
            if (-not (Test-Path $Img)) { return (New-WxRetryCoordResult -X $FallbackX -Y $FallbackY -Err "image not found: $Img") }
            $src = New-Object System.Drawing.Bitmap $Img
            if ($src.Width -ne $WX_DESIGN_W -or $src.Height -ne $WX_DESIGN_H) {
                $bmp = Resize-WxBitmapNearest $src $WX_DESIGN_W $WX_DESIGN_H
                if (-not [object]::ReferenceEquals($bmp, $src)) { $src.Dispose() }
            } else { $bmp = $src }
        } else {
            $h = Find-GameWindow -Pid2 $Pid2
            if ($h -eq [IntPtr]::Zero) { return (New-WxRetryCoordResult -X $FallbackX -Y $FallbackY -Err "window not found (pid=$Pid2)") }
            $geo = Get-ClientGeometry $h
            $bmp = Get-DesignBitmap $geo
        }
        $fy = Find-WxRetryY -Bitmap $bmp
        if ($fy -ge 0) { return (New-WxRetryCoordResult -X 915 -Y $fy -Auto $true) }
        return (New-WxRetryCoordResult -X $FallbackX -Y $FallbackY)
    } catch {
        return (New-WxRetryCoordResult -X $FallbackX -Y $FallbackY -Err "$_")
    } finally {
        if ($bmp) { $bmp.Dispose() }
    }
}
