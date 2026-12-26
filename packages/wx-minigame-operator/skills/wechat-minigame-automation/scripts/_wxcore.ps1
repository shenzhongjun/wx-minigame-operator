# _wxcore.ps1 — 同进程模块库（模块化试点，2026-10-31）
# 契约：输出三档 0/2/其它 + 函数**只返回对象、不输出裸字符串**（裸字符串会污染返回值，环境坑 §2）；
#       文本格式化与退出码由薄壳脚本负责。
# 依赖：调用方必须先 dot-source _wxcommon.ps1（几何换算/像素缓冲/匹配函数都在那里）。
# 已迁入：Invoke-WxProbe（原 wxprobe.ps1 主体）、Invoke-WxPopup（原 wxpopup.ps1 主体）
# 未迁入：wxocr / wxclick / wxcharsel —— 仍走子进程，下一批处理。
# ⚠️ 迁移原则：区域常量、阈值、判定顺序、输出文案**一律零改动**，只把 exit 改成 return 对象。

# ================= 结果对象构造 =================
function New-WxProbeResult {
    param(
        [int]$ExitCode = 0, [string]$Err = "", [string]$Client = "",
        [string]$State = "UNKNOWN", [string]$Page = "", [string]$Note = "",
        [int]$Gold = 0, [int]$Stam = 0, [int]$Settle = 0, [int]$Side = 0,
        [double]$DistOn = 0, [double]$DistOff = 0, [double]$DistGear = -1,
        [int]$TownTop = -1, [int]$TownBot = -1
    )
    [pscustomobject]@{
        ExitCode = $ExitCode; Err = $Err; Client = $Client; State = $State; Page = $Page; Note = $Note
        Gold = $Gold; Stam = $Stam; Settle = $Settle; Side = $Side; DistOn = $DistOn; DistOff = $DistOff; DistGear = $DistGear
        # 2026-11-10：旧的 Power/Welfare/Shop/TownVotes（像素投票）已废弃删除，改为主城身份区 OCR 命中数
        #   TownTop=顶部四按钮命中数（-1=未评估）  TownBot=底部四按钮命中数（-1=未评估，顶部已满票时短路）
        TownTop = $TownTop; TownBot = $TownBot
    }
}

function New-WxPopupResult {
    param(
        [int]$ExitCode = 0, [string]$Err = "", [string]$Popup = "POPUP_UNKNOWN",
        [string]$Kind = "", [int]$Pack = 0, [int]$GoldBtn = 0, [string]$OcrRaw = "",
        [int]$CloseX = 0, [int]$CloseY = 0, [int]$UncheckX = 0, [int]$UncheckY = 0
    )
    [pscustomobject]@{
        ExitCode = $ExitCode; Err = $Err; Popup = $Popup; Kind = $Kind; Pack = $Pack
        GoldBtn = $GoldBtn; OcrRaw = $OcrRaw
        CloseX = $CloseX; CloseY = $CloseY; UncheckX = $UncheckX; UncheckY = $UncheckY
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
# town 探针专用：只隔列采样（x+=2，y 逐行）。阈值=全分辨率标定值÷2。
function Get-WxPxCountX2([int]$x0, [int]$y0, [int]$x1, [int]$y1, [int]$pred) {
    $buf = $script:PxBuf; $st = $script:PxStride; $bp = $script:PxBpp; $n = 0
    for ($y = $y0; $y -le $y1; $y++) {
        $row = $y * $st
        for ($x = $x0; $x -le $x1; $x += 2) {
            $i = $row + ($x * $bp)
            $b = $buf[$i]; $g = $buf[$i + 1]; $r = $buf[$i + 2]
            if ($pred -eq 4) { if ($r -ge 100 -and $r -le 235 -and $g -lt 80 -and $b -lt 80 -and ($r - $g) -gt 60) { $n++ } }
            else { if ($r -ge 170 -and $g -ge 120 -and $b -le 140 -and ($r - $b) -ge 60) { $n++ } }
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
#   主城 3 张：顶部 4/4、底部 4/4；公会页 2 张、签到面板、挂机弹窗、塔页、图鉴页、副本页、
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

# ================= 状态探针 =================
# IN : 游戏窗口在前台（或 -Img 传入完整客户区截图），画面状态未知
# OUT: State 为 GOLD_DIALOG / SETTLE_PAGE / AUTO_ON / AUTO_OFF / STAMINA_POP /
#      TOWN_PAGE / OCCLUDED / UNKNOWN 之一，且各区域像素计数一并返回
#      （TOWER_PAGE 已于 2026-12-19 退役：毁灭之塔不再刷，该状态只剩「接住紫场景误报」的副作用）
# ⚠️ 2026-11-10 起 TOWN_PAGE 由 Test-WxTownPage（OCR 身份区）判，旧的
#    「战力条+福利暗金+商城金」像素投票已删除——它在公会页五尺寸全部误报 TOWN_PAGE。
function Invoke-WxProbe {
    param([int]$Pid2 = 0, [switch]$Debug, [string]$Img = "", [switch]$Quick)

    $clientStr = ""
    if ($Img -ne "") {
        if (-not (Test-Path $Img)) { return (New-WxProbeResult -ExitCode 4 -Err "image not found: $Img") }
        $bmp = New-Object System.Drawing.Bitmap $Img
        $iw = $bmp.Width; $ih = $bmp.Height
        if (-not (Test-WxMinClientW $iw)) {
            $bmp.Dispose()
            return (New-WxProbeResult -ExitCode 4 -Err "image ${iw}x${ih} 过小（宽须>=$($WX_MIN_CLIENT_W)），-Img 需传完整客户端区截图")
        }
        if ($bmp.Width -ne $WX_DESIGN_W -or $bmp.Height -ne $WX_DESIGN_H) {
            $norm = Resize-WxBitmapNearest $bmp $WX_DESIGN_W $WX_DESIGN_H
            if (-not [object]::ReferenceEquals($norm, $bmp)) { $bmp.Dispose() }
            $bmp = $norm
        }
    } else {
        $h = Find-GameWindow -Pid2 $Pid2
        if ($h -eq [IntPtr]::Zero) { return (New-WxProbeResult -ExitCode 1 -Err "window not found (pid=$Pid2)") }
        if (-not (Confirm-WxForeground $h 'probe')) { return (New-WxProbeResult -ExitCode 7 -Err "game not foreground，探测拒绝（防假数据）") }
        $geo = Get-ClientGeometry $h
        if (-not (Test-WxMinClientW $geo.W)) { return (New-WxProbeResult -ExitCode 7 -Err "window too small ($($geo.W)x$($geo.H) < ${WX_MIN_CLIENT_W} width)，探测拒读") }
        $clientStr = "client=$($geo.W)x$($geo.H) origin=$($geo.OX),$($geo.OY) scale=$([math]::Round($geo.S,4))"
        $bmp = Get-DesignBitmap $geo
        # 遮挡守卫（事件4/15）：网格采样色彩多样性，整屏纯色=最小化/遮挡/锁屏
        $distinct = @{}
        for ($yy = 0; $yy -lt $bmp.Height; $yy += 40) {
            for ($xx = 0; $xx -lt $bmp.Width; $xx += 40) {
                $distinct[$bmp.GetPixel($xx, $yy).ToArgb()] = $true
            }
        }
        if ($distinct.Count -le 2) {
            $bmp.Dispose()
            return (New-WxProbeResult -ExitCode 0 -Client $clientStr -State "OCCLUDED" -Note "flat screenshot (最小化/遮挡/锁屏)，画面不可信，先 wxrestore")
        }
    }

    # --- 区域定义（设计坐标 1138x708；抓图已归一化到设计尺寸）---
    $RX0 = 440; $RY0 = 470; $RX1 = 800; $RY1 = 560      # 金色主按钮区
    $SX0 = 420; $SY0 = 380; $SX1 = 760; $SY1 = 540      # 体力弹窗绿色文字区
    $BX = 900; $BY0 = 225; $BH = 220                     # 结算暗红按钮扫描带
    $NX0 = 30; $NY0 = 130; $NX1 = 160; $NY1 = 520       # 左侧分类栏白字区（仅诊断字段 Side 用，不参与 PAGE 判定）

    Init-PxBuf $bmp

    $nGold = Get-WxPxCount $RX0 $RY0 $RX1 $RY1 1
    $nStam = Get-WxPxCount $SX0 $SY0 $SX1 $SY1 2
    # 结算暗红块（三点采样取二）
    $nSettle = 0
    for ($y = $BY0; $y -lt ($BY0 + $BH); $y += 3) {
        $hit = 0
        foreach ($dx in @(-25, 0, 25)) {
            $i = ($y * $script:PxStride) + (($BX + $dx) * $script:PxBpp)
            $b = $script:PxBuf[$i]; $g = $script:PxBuf[$i + 1]; $r = $script:PxBuf[$i + 2]
            if ($r -gt 100 -and ($r - $b) -gt 50 -and $g -gt 22 -and $g -lt 78) { $hit++ }
        }
        if ($hit -ge 2) { $nSettle++ }
    }

    if ($Quick) {
        $bmp.Dispose()
        $qstate = "UNKNOWN"
        if ($nGold -ge 450) { $qstate = "GOLD_DIALOG" }
        elseif ($nSettle -ge 10) { $qstate = "SETTLE_PAGE" }
        elseif ($nStam -ge 60) { $qstate = "STAMINA_POP" }
        return (New-WxProbeResult -ExitCode 0 -Client $clientStr -State $qstate -Gold $nGold -Stam $nStam -Settle $nSettle)
    }

    $nSide = Get-WxPxCount $NX0 $NY0 $NX1 $NY1 3

    # ═══ 左上角按钮模板匹配（AUTO_ON / AUTO_OFF 判定的唯一来源）═══
    # $战斗按钮可见 ≈「当前是不是战斗类画面」：齿轮+自动战斗只出现在战斗/副本界面，
    #   主城/世界地图/选角页都没有。纯函数内局部变量，不进返回对象、无外部消费。
    #
    # 【2026-11-08 20:0x 用户定版：不区分 S=1，一律走 r=2 容差匹配】
    #   旧实现是双轨：S=1 走精确 Jaccard（阈值 0.60 / 两态差 ≥0.10），缩放时再叠一层容差兜底，
    #   等于"得刚好开在设计尺寸才省心"。用户要求合成一把算。理由成立：
    #     ① 精确 Jaccard 要求像素逐格重合，白掩码只占区域 15~20%，人为平移 1px 实测 0.000→0.520
    #        —— 它天生脆，S=1 只是碰巧没错位，不代表更可靠；
    #     ② 双轨要维护两套阈值、两套两态判据，缩放时"精确跑一遍再容差跑一遍"，纯浪费；
    #     ③ 统一后只有一个尺度、一个阈值，出问题只有一处要看。
    #
    # 标定数据（2026-11-08 20:4x 定版，离线 11 张 + 实机五尺寸；阈值取值见下方 $thrG/$thrB）
    #   正样本：1138 战斗/结算 gear=0.000、on/off 0.000~0.008；
    #          11-06 三张旧 UI gear=0.106~0.108、on=0.199~0.202、off=0.234~0.237
    #          —— 它们在精确 Jaccard 下判 UNKNOWN，r=2 反而认出来了，这是统一容差的额外收益
    #   负样本：主城/死亡弹窗/关卡详情 1.000；选角页 0.800~0.830；齿轮后画面 0.852~0.970；
    #          实时主城（白色头像+绿徽章，最像的负样本）gear 0.261~0.522、on 0.256~0.322
    # 开/关怎么分：**取更像的那一态**，不设"两态差"门槛（理由见函数末段判定处的注释）。
    #
    # 性能：先算齿轮（单态、结构最稳、战斗画面必有），齿轮 ≥0.50 直接认定非战斗画面，
    #   跳过两次按钮比对。负样本绝大多数走这条短路（主城齿轮 0.47~0.52 实测即此）。
    $tpl = Import-WxBtnTemplates
    $bw = $WX_BTN_X1 - $WX_BTN_X0 + 1; $bh = $WX_BTN_Y1 - $WX_BTN_Y0 + 1
    $gw = $WX_GEAR_X1 - $WX_GEAR_X0 + 1; $gh = $WX_GEAR_Y1 - $WX_GEAR_Y0 + 1
    $live = Get-WxBmpMask $bmp $WX_BTN_X0 $WX_BTN_Y0 $bw $bh
    $liveGear = Get-WxBmpMask $bmp $WX_GEAR_X0 $WX_GEAR_Y0 $gw $gh

    # 两道阈值（2026-11-08 20:4x 定版，都是标定值）：
    #   $thrG=0.20 齿轮门：正样本 0.000~0.108、负样本（实时主城白色头像+绿徽章）0.261~0.319。
    #     起初两处都写 0.25，实测主城齿轮会在 0.26 上下抖（wxautostate 单独量到 0.261，
    #     离 0.25 只差 0.011）——太薄，收到 0.20 后正样本留 0.09、负样本留 0.06。
    #   $thrB=0.25 按钮阈值：正样本 0.000~0.202（11-06 旧 UI 最差）、负样本（主城）0.256~0.313。
    $thrG = 0.20; $thrB = 0.25; $TOL_R = 2
    $dGear = [math]::Round((Get-WxTolDist $liveGear $tpl.Gear $gw $gh $TOL_R), 3)
    if ($dGear -le 0.50) {
        $dOn = [math]::Round((Get-WxTolDist $live $tpl.On $bw $bh $TOL_R), 3)
        $dOff = [math]::Round((Get-WxTolDist $live $tpl.Off $bw $bh $TOL_R), 3)
    } else {
        # 齿轮都不像 ⇒ 不可能是战斗画面，按钮两态直接置 1.0（省两次容差比对）
        $dOn = 1.0; $dOff = 1.0
    }
    $齿轮可见 = ($dGear -le $thrG)
    # 「是不是战斗类画面」= **齿轮命中 且 按钮命中**（两个都要，2026-11-08 20:4x 定的 AND）。
    #   为什么不放松成"任一命中"：容差尺度上主城画面（白色头像+绿徽章正好压在齿轮位、
    #   头像下的白字压在按钮位）三者实测 gear 0.261~0.319 / on 0.256~0.282 / off 0.288~0.313，
    #   全都紧贴阈值；任何单点误判都会把主城读成 AUTO_ON，脚本就会去点不存在的按钮。
    #   AND 之后误判要同时满足两条，实际余量翻倍。
    # ⚠ 代价：齿轮或按钮任一被遮挡/模板损坏，就判不出战斗画面（不再靠另一个救）。
    #   这与档案既定口径一致（「只要是战斗画面，必然有齿轮 + 自动战斗两个按钮」），
    #   且两处模板都是单源，出问题先查模板是否被 UI 改版淘汰。
    $战斗按钮可见 = ($齿轮可见 -and ([math]::Min($dOn, $dOff) -le $thrB))

    # ═══ 位置兜底层已删除（2026-11-08 21:0x 用户令）═══
    # 原实现：常量位置没认到时在 ±12px 内搜 49×2 次最像位置，入口门槛用「底部血条像素 ≥20」。
    # 删除原因三条：
    #   ① 血条当判定条件是**明令禁止**的（主档「血条像素当判定条件」已全删，自动战斗与血量零关系）——
    #      本层入口正是靠血条区分「战斗画面但位置偏了」和「主城」，没有血条就没有可靠门槛；
    #   ② 那个门槛本身也不可靠：容差 r=2 之后主城齿轮 0.261~0.522，而真偏移 4px 的战斗画面齿轮也在 0.5 上下，
    #      两者重叠，任何单靠齿轮的阈值都分不开；
    #   ③ 它每秒轮询都会跑一次（98 次掩码取样），是把探针从 0.3s 拖到 2s+ 的唯一大头。
    # 现在靠什么兜位置：容差 r=2 本身（能吃 2px）+ 最小客户区宽 1000（缩放 0.879~1.23，错位 ≤1px）。
    # 11-06 那三张当年判 UNKNOWN 的图（曾归因为「位置偏 4px」）在 r=2 下已正确识别，说明当年的偏移是缩放采样误差。
    # ⚠ 真出现「UI 改版整体平移」时不再自动救：会报 UNKNOWN，需重裁模板后重标定（这是对的做法，别再加回搜索）。
    $bmp.Dispose()
    # 判据尺度：统一容差 F1（齿轮门 $thrG=0.20 / 按钮 $thrB=0.25），精确 Jaccard 已全线退役。
    # 开/关怎么分：**取更像的那一态**（谁小算谁），不再要求「两态差 ≥ N」。
    #   2026-11-08 20:1x 实测被这条坑过：容差尺度的两态距离天生挨得极近——
    #     1138 精图战斗开 on=0.000 / off=0.008（差 0.008）、11-06 旧图 on=0.199 / off=0.234（差 0.035）；
    #   定 0.01 的门会让「完美匹配那张」反而判不出（差 0.008 卡在门外），0.035 的却能过，纯属颠倒。
    #   两态模板本来就是同一个按钮（只差中间文字），容差一放宽就更像了，所以「差多少」不是有效信号，
    #   「谁更像」才是。风险已关：只有齿轮 dGear ≤ 0.50 才会算按钮，主城/选角页/弹窗全部走短路（dOn=dOff=1.0）。
    $state = "UNKNOWN"
    $townTop = -1; $townBot = -1
    # TOWER_PAGE 分支已于 2026-12-19 删除（用户定版：毁灭之塔不再刷）。
    #   它原本是「暗红块够多 + 金像素少」的兜底，冥渊紫场景里把战斗帧和结算页一并接成 TOWER_PAGE
    #   （实机稳定误报），是 wxgrind 每回合 exit 2 的直接原因。删掉后紫场景落到 UNKNOWN，
    #   进图/结算改由 OCR 判据（Invoke-WxSettleProbe）负责。
    if (-not $战斗按钮可见 -and $nGold -ge 450) { $state = "GOLD_DIALOG" }
    elseif ($nSettle -ge 10 -and $战斗按钮可见) { $state = "SETTLE_PAGE" }
    elseif ($战斗按钮可见 -and $dOn -le $thrB -and $dOn -le $dOff) { $state = "AUTO_ON" }
    elseif ($战斗按钮可见 -and $dOff -le $thrB -and $dOff -lt $dOn) { $state = "AUTO_OFF" }
    elseif ($nStam -ge 60) { $state = "STAMINA_POP" }
    # 主城判定放最后（2026-11-10 改为 OCR 身份区，旧的像素投票已删除）：
    # 只有前六个状态全不中才付 OCR 代价，且主城满票时短路掉底部那一次。
    if ($state -eq "UNKNOWN") {
        $vTown = Test-WxTownPage -Pid2 $Pid2 -Img $Img
        $townTop = $vTown.TopHits; $townBot = $vTown.BotHits
        # OCR 判不了 ≠ 不是主城（2026-11-11 补）：前台守卫拒绝、区域非法、窗口过小时，
        # 若仍返回 UNKNOWN，上层会把「判不了」当成「不是主城」，又变成一次假阴性（#40 同款病）。
        # 这里直接抛 exit 7，让调用方停机报错，不许猜。
        if ("$($vTown.Err)" -ne '') {
            return (New-WxProbeResult -ExitCode 7 -Client $clientStr -Err "主城判据 OCR 失败：$($vTown.Err)" -TownTop $townTop -TownBot $townBot)
        }
        if ($vTown.IsTown) { $state = "TOWN_PAGE" }
    }

    # PAGE 只报有把握的态，认不出的统一 UNKNOWN。
    # 2026-11-14 用户裁决：删掉 `CHARSEL`（左侧白像素 ≥400）与 `WORLD_MAP`（左侧白像素 <50 + 金 <50）两条兜底——
    #   它们数的是角色立绘/留白，与实际页面无关，已多次误导（副本页报 CHARSEL、战斗中报 WORLD_MAP）。
    #   页面身份一律用 OCR：`charsel`（选择角色）/ `pagetitle`（页面名称带）/ `server`（区服）。
    $page = switch -regex ($state) {
        "SETTLE_PAGE|AUTO_ON|AUTO_OFF" { if ($nSettle -ge 10) { "SETTLE" } else { "BATTLE" } }
        "TOWN_PAGE" { "TOWN" }
        default { "UNKNOWN" }
    }

    return (New-WxProbeResult -ExitCode 0 -Client $clientStr -State $state -Page $page `
            -Gold $nGold -Stam $nStam -Settle $nSettle -Side $nSide -DistOn $dOn -DistOff $dOff -DistGear $dGear `
            -TownTop $townTop -TownBot $townBot)
}

# ================= 结算页 OCR 判据（2026-12-17 固化）=================
# IN : 游戏窗口在前台（或 -Img 传完整客户区截图）
# OUT: { State; Quick; Raw; Class; Err }，State ∈ GOLD_DIALOG / STAMINA_POP / SETTLE_PAGE / AUTO_ON / AUTO_OFF / UNKNOWN / ERR
#
# 为什么要有它（2026-12-16 暗之魔域实机）：
#   冥渊紫场景里 probe 的战斗按钮模板不匹配（齿轮/按钮都判不可见），于是：
#     · 战斗帧 / 结算页 → 丢「战斗按钮可见」，探针认不出
#       （旧版由 TOWER_PAGE 兜底接走、稳定误报；该状态 2026-12-19 已删，现表现为 UNKNOWN）
#   结果 wxgrind 的进图判据（只认 AUTO_ON/AUTO_OFF）永远不成立，连刷两回合各 exit 2。
#   改法不是重标模板（要重裁+重标定+全量回归），而是旁路一条 OCR 判据：读结算按钮文字。
#
# 判据顺序（顺序即优先级，别调换）：
#   1) Quick 探针 GOLD_DIALOG：金框压屏时文字必读不出，先让调用方的守卫处理死亡/挂机/顶号
#   2) Quick 探针 STAMINA_POP：保留原「体力/门票」三连确认 + Resolve-WxStaminaStop 分流，红线不下沉
#   3) settlebtn OCR 命中（「再来一次」/「返回城镇」）→ SETTLE_PAGE
#   4) autobtn OCR（取消自动=ON / 自动战斗=OFF）→ AUTO_ON / AUTO_OFF
#   5) 其余 UNKNOWN
#   ⚠ 明确不采信 Quick 的 SETTLE_PAGE / AUTO_*：冥渊红紫场景 Quick 会误报 SETTLE_PAGE
#     （run-environment-pitfalls.md 已记），采信它等于把误报搬进新判据。
function Invoke-WxSettleProbe {
    param([int]$Pid2 = 0, [string]$Img = "", [switch]$Debug)
    $mk = {
        param($st, $q = "", $raw = "", $cls = "", $err = "")
        [pscustomobject]@{ State = $st; Quick = $q; Raw = $raw; Class = $cls; Err = $err }
    }
    # ---- 1/2) 先看一眼像素态（金弹窗/体力弹窗优先）----
    $q = $null
    if ($Img -ne "") { $q = Invoke-WxProbe -Img $Img -Quick }
    else { $q = Invoke-WxProbeHeal -Pid2 $Pid2 -Quick }
    if ($q.Err) { return (& $mk "ERR" "" "" "" $q.Err) }
    $qs = "$($q.State)"
    if ($qs -eq "GOLD_DIALOG") { return (& $mk "GOLD_DIALOG" $qs) }
    if ($qs -eq "STAMINA_POP") { return (& $mk "STAMINA_POP" $qs) }

    # ---- 3) 结算按钮文字带 ----
    $s = Invoke-WxOcr -Pid2 $Pid2 -Img $Img -Task settlebtn
    if ($s.Err) { return (& $mk "ERR" $qs "" "" "settlebtn OCR: $($s.Err)") }
    if ($s.Hit) {
        # 先排掉「资源道具说明页」：2026-12-16 实测体力弹窗压在结算页上时，「再来一次」仍在弹窗右侧可见，
        #   只看文字会判成结算页 → 点再来一次 → 弹窗再弹 → 空转到超时（丢 reason=TICKET/STAMINA 分流）。
        #   这里只在 HIT 时多花一次 OCR（每回合仅一次）；战斗帧 MISS 不付这个成本。
        $sk = Invoke-WxStaminaKind -Pid2 $Pid2 -Img $Img
        if ($sk.Kind -eq "TOOLTIP") { return (& $mk "STAMINA_POP" $qs "$($s.Raw)") }
        return (& $mk "SETTLE_PAGE" $qs "$($s.Raw)")
    }

    # ---- 4) 战斗帧：读左上角自动战斗按钮 ----
    $a = Invoke-WxOcr -Pid2 $Pid2 -Img $Img -Task autobtn
    if ($a.Err) { return (& $mk "ERR" $qs "$($s.Raw)" "" "autobtn OCR: $($a.Err)") }
    if ($a.Class -eq "ON") { return (& $mk "AUTO_ON" $qs "$($s.Raw)" "ON") }
    if ($a.Class -eq "OFF") { return (& $mk "AUTO_OFF" $qs "$($s.Raw)" "OFF") }
    return (& $mk "UNKNOWN" $qs "$($s.Raw)" "$($a.Class)")
}

# ================= 弹窗分类器 =================
# IN : 游戏窗口在前台（或 -Img），画面可能是任意场景
# OUT: Popup 为 POPUP_NONE / POPUP_PACK / POPUP_RELOGIN / POPUP_IDLE / POPUP_EXTEND / POPUP_REVIVE / POPUP_UNKNOWN
#      礼包类不在此处置（CloseX/UncheckX 一并返回，处置权在调用方）
function Invoke-WxPopup {
    param([int]$Pid2 = 0, [string]$Img = "", [switch]$Debug)

    $GOLDX0 = 600; $GOLDY0 = 488; $GOLDX1 = 780; $GOLDY1 = 532   # 金确定钮守卫带
    $BX0 = 350; $BY0 = 348; $BX1 = 800; $BY1 = 408               # 正文带

    if ($Img -ne "") {
        if (-not (Test-Path $Img)) { return (New-WxPopupResult -ExitCode 4 -Err "image not found: $Img") }
        $bmp = New-Object System.Drawing.Bitmap $Img
        $iw = $bmp.Width; $ih = $bmp.Height
        if (-not (Test-WxMinClientW $iw) -or $ih -lt 550) {
            $bmp.Dispose()
            return (New-WxPopupResult -ExitCode 4 -Err "image ${iw}x${ih} 过小（宽须>=$($WX_MIN_CLIENT_W)、高须>=550），-Img 需传完整客户端区截图")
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
        $geo = Get-ClientGeometry $h
        if (-not (Test-WxMinClientW $geo.W)) { return (New-WxPopupResult -ExitCode 7 -Err "window too small ($($geo.W)x$($geo.H) < ${WX_MIN_CLIENT_W} width)，弹窗分类拒读") }
        $bmp = Get-DesignBitmap $geo
    }

    Init-PxBuf $bmp

    # 礼包弹窗（表驱动 $WX_PACK_PROBES，必须先于金确定钮判：金钮区只擦 8px 窄边）
    foreach ($pk in $WX_PACK_PROBES) {
        $nPk = Count-PxBox $pk.X0 $pk.Y0 $pk.X1 $pk.Y1 5 2 1
        if ($nPk -lt $pk.MinHit) { continue }
        if ($pk.TagMin -gt 0) {
            $nTag = Count-PxBox $pk.TagX0 $pk.TagY0 $pk.TagX1 $pk.TagY1 3 1 1
            if ($nTag -lt $pk.TagMin) { continue }
        }
        $bmp.Dispose()
        return (New-WxPopupResult -ExitCode 0 -Popup "POPUP_PACK" -Kind $pk.Kind -Pack $nPk `
                -CloseX $pk.CloseX -CloseY $pk.CloseY -UncheckX $pk.UncheckX -UncheckY $pk.UncheckY)
    }

    $goldBtn = Count-PxBox $GOLDX0 $GOLDY0 $GOLDX1 $GOLDY1 1 2 2

    # OCR 正文带（有金钮才扫）。⚠️ 仍走 wxocr 子进程（本轮未函数化），落临时盘复用 -Img 避免二次抓屏竞态
    $raw = ""
    if ($goldBtn -ge 400) {
        $tmpPng = $Img
        if ($tmpPng -eq "") {
            $tmpPng = Join-Path $env:TEMP ("wrx_popup_" + [guid]::NewGuid().ToString('N') + ".png")
            $bmp.Save($tmpPng, [System.Drawing.Imaging.ImageFormat]::Png)
        }
        # 同进程 OCR（原为 wxocr.ps1 子进程）：引擎已缓存，这里只需 ~0.25s
        $ocr = Invoke-WxOcr -Img $tmpPng -X0 $BX0 -Y0 $BY0 -X1 $BX1 -Y1 $BY1
        if (-not $ocr.Err) { $raw = "$($ocr.Raw)" }
        if ($Img -eq "" -and (Test-Path $tmpPng)) { Remove-Item $tmpPng -Force }
    }
    $bmp.Dispose()

    $cls = "POPUP_UNKNOWN"
    if ($goldBtn -lt 400) { $cls = "POPUP_NONE" }
    elseif (Test-WxKwHit $raw '其他设备') { $cls = "POPUP_RELOGIN" }
    elseif ((Test-WxKwHit $raw '未操作') -or (Test-WxKwHit $raw '重新登录')) { $cls = "POPUP_IDLE" }
    elseif (Test-WxKwHit $raw '扩展券') { $cls = "POPUP_EXTEND" }
    # 复活弹窗判据（2026-11-01 修正）：原判据是关键词「羽毛」→ **永不命中**，6 张历史死亡截图
    #   （wx-verify\d26_*_death*.png）实测正文带稳定读出「确定复活吗？」，通篇没有「羽毛」二字，
    #   于是全部落到兜底 POPUP_UNKNOWN（安全停机，但脚本分不清"死了"和"未知弹窗"）。
    #   「羽毛」是复活消耗的道具名，写在按钮/图标区，不在正文带 (350,348)-(800,408) 内。
    #   现判据取「复活」2 字（按 v1.1.9 N 字规则=零容差）：6/6 样本 raw 均含连续「复活」，命中稳定。
    #   ⚠ 若将来出现只写「羽毛不足」而不含"复活"的变体弹窗，再按样本加 or 分支，禁止凭猜测加词。
    elseif (Test-WxKwHit $raw '复活') { $cls = "POPUP_REVIVE" }

    $exitCode = 0
    if ($cls -eq "POPUP_RELOGIN" -or $cls -eq "POPUP_UNKNOWN") { $exitCode = 3 }
    return (New-WxPopupResult -ExitCode $exitCode -Popup $cls -GoldBtn $goldBtn -OcrRaw $raw)
}

# ================= 金色画面二次复核（2026-12-26 新增，只读不点击）=================
# 为什么要有它：Invoke-WxProbe 的 GOLD_DIALOG 只表示「金像素计数≥450」，
#   金色卡片/角色翅膀光效/结算金框都能骗到它（回归样本「主城-金色提示框」金=555；
#   2026-12-24 主城翅膀光效导致 wxcharsel 守卫误停）。本函数在**不改像素首判**的前提下
#   做 OCR 复核，供 wxprobe 诊断输出与 wxcharsel 起点守卫复用；处置（点击/停机）仍归
#   调用方与 Invoke-WxGoldGuard，本函数绝不点击。
# IN : -Pid2 实时窗口 或 -Img 完整客户区截图（约束同 Invoke-WxPopup）
# OUT: 对象字段：
#   Verdict = FALSE_GOLD 像素假阳性：主城/选角 OCR 命中正常页面（即使原分类是 PACK/UNKNOWN），
#             或无页面身份但 POPUP_NONE（装饰金框/光效，如结算叠金框）
#           = POPUP      关键词铁证弹窗（IDLE/RELOGIN/EXTEND/REVIVE，最高优先），或页面未救回的 POPUP_PACK 真礼包
#           = UNKNOWN    金钮与正文都读不懂、页面身份兜底也未命中（保守停，防漏过涉钱真弹窗）
#   Cls=POPUP_* 原分类；Page=TOWN/CHARSEL/空；GoldBtn=金钮区像素；Raw=正文 OCR 原文；Err 非空=复核自身故障
function New-WxGoldReviewResult {
    param([string]$Verdict = "UNKNOWN", [string]$Cls = "POPUP_UNKNOWN", [string]$Page = "",
          [int]$GoldBtn = 0, [string]$Raw = "", [string]$Err = "")
    [pscustomobject]@{ Verdict = $Verdict; Cls = $Cls; Page = $Page; GoldBtn = $GoldBtn; Raw = $Raw; Err = $Err }
}
function Invoke-WxGoldReview {
    param([int]$Pid2 = 0, [string]$Img = "")

    $po = $null
    try { $po = Invoke-WxPopup -Pid2 $Pid2 -Img $Img } catch { $po = $null }
    if (-not $po -or "$($po.Err)" -ne "") {
        return (New-WxGoldReviewResult -Verdict "UNKNOWN" -Cls "POPUP_UNKNOWN" -Err "popup classify failed: $($po.Err)")
    }
    $cls = "$($po.Popup)"
    $goldBtn = 0; [int]::TryParse("$($po.GoldBtn)", [ref]$goldBtn) | Out-Null
    $raw = "$($po.OcrRaw)"

    # 1) 关键词铁证真弹窗最高优先：正文零容差读到 IDLE/RELOGIN/EXTEND/REVIVE。
    #    挂机/复活弹窗是居中的框，可能遮不住主城顶部身份区，绝不能被下面的页面兜底放行。
    if ($cls -in @("POPUP_IDLE", "POPUP_RELOGIN", "POPUP_EXTEND", "POPUP_REVIVE")) {
        return (New-WxGoldReviewResult -Verdict "POPUP" -Cls $cls -GoldBtn $goldBtn -Raw $raw)
    }

    # 2) 页面身份兜底（2026-12-26 六张回归图离线实测）：主城金色技能光效/左侧金任务条/右侧浮层
    #    会把 GOLD 像素判据甚至 POPUP_PACK 表驱动都骗成「弹窗」（20261220 两张主城帧，Town 满票 4）；
    #    而真模态弹窗（新手礼包/复活）遮住主城身份区，Town 命中=0。故 Town/charsel 命中即按假金放行，
    #    对 PACK/UNKNOWN/NONE 一视同仁（此时 Cls 原样保留在结果里供日志追溯）。
    $page = ""
    $town = $null
    try { $town = Test-WxTownPage -Pid2 $Pid2 -Img $Img } catch { $town = $null }
    if ($town -and $town.IsTown) { $page = "TOWN" }
    else {
        $ch = $null
        try { $ch = Invoke-WxOcr -Pid2 $Pid2 -Img $Img -Task charsel } catch { $ch = $null }
        if ($ch -and -not $ch.Err -and $ch.Hit) { $page = "CHARSEL" }
    }
    if ($page -ne "") {
        return (New-WxGoldReviewResult -Verdict "FALSE_GOLD" -Cls $cls -Page $page -GoldBtn $goldBtn -Raw $raw)
    }

    # 3) 无页面身份且金钮守卫带无货（<400，分类器未扫正文）：装饰金框/光效，如结算页叠金框。
    if ($cls -eq "POPUP_NONE") {
        return (New-WxGoldReviewResult -Verdict "FALSE_GOLD" -Cls $cls -GoldBtn $goldBtn -Raw $raw)
    }
    # 4) 页面没救回的 PACK = 真礼包弹窗（主城身份区已被遮住）；其余 UNKNOWN 保守停机（防漏涉钱弹窗）。
    if ($cls -eq "POPUP_PACK") {
        return (New-WxGoldReviewResult -Verdict "POPUP" -Cls $cls -GoldBtn $goldBtn -Raw $raw)
    }
    return (New-WxGoldReviewResult -Verdict "UNKNOWN" -Cls $cls -GoldBtn $goldBtn -Raw $raw)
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
    if ($o2.Err) { return [pscustomobject]@{ Hit = ($n1 -ge 2); Raw = "$($o.Raw)"; Err = "" } }
    $n2 = & $cnt "$($o2.Raw)"
    $raw = if ($o.Raw -ne "" -and $o2.Raw -ne "") { "$($o.Raw)|$($o2.Raw)" } else { "$($o.Raw)$($o2.Raw)" }
    return [pscustomobject]@{ Hit = (($n1 -ge 2) -or ($n2 -ge 2)); Raw = $raw; Err = "" }
}

# ============ 体力/门票弹窗语义复核（2026-11-08 新增，待办 #1）============
# IN : 调用方已判 STAMINA_POP（本函数只读不点，不改游戏状态）；窗口在前台或传 -Img
# OUT: Kind = TOOLTIP（资源道具说明，点空白关掉即可继续）/ STAMINA（真体力不足）/ TICKET（门票不足，该换图）
#      / UNKNOWN（读不出）/ ERR（抓图失败）；Raw 为 OCR 原文
# 为什么需要：Invoke-WxProbe 的 STAMINA_POP 是**纯像素判据**——「体力弹窗绿色文字区」≥60 像素即命中，
#   完全不看文案。而游戏里「体力 数量:N」与「冥渊邀请函 数量:N」两种弹窗**版式相同**（正文 + 三个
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
# ⚠ 不改 Invoke-WxProbe：那层要快（循环里每秒调一次），把 OCR 塞进去会拖慢整条链路。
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
        $geo = Get-ClientGeometry $h
        if (-not (Test-WxMinClientW $geo.W)) {
            return [pscustomobject]@{ Kind = "ERR"; Raw = ""; Err = "window too small ($($geo.W)x$($geo.H))" }
        }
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
    $pr = Invoke-WxProbeHeal -Pid2 $Pid2 -Quick
    if ($pr.Err) {
        return [pscustomobject]@{ Action = "STOP"; Reason = "ERR"; Raw = $sk.Raw; Err = "reprobe after dismiss failed: $($pr.Err)" }
    }
    $after = $pr.State
    if ($after -eq "STAMINA_POP") {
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
    charsel = @{ x0 = 0; y0 = 56; x1 = 200; y1 = 115; kind = 'kw'; kw = '选择角色' }
    # 旧 town 任务（读左上角「选角」二字，区 (140,150)-(270,205)）已于 2026-12-19 删除：
    #   窄区域零容错，实机反复读空（11-24、12-11、12-18、12-19 均有留痕），主城身份统一由
    #   Test-WxTownPage（顶部/底部各四按钮 OCR 命中≥2）+ 探针 TOWN_PAGE 负责。
    server = @{ x0 = 488; y0 = 447; x1 = 638; y1 = 492; kind = 'kw'; kw = '巨龙山脉'; minhit = 3 }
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
    #   F=6 实测读「冥渊邀请函」，F=8 会丢字读成「冥渊请函」，F=12 又能读全 → 判据用 2 字容错，见 judges.md。
    ticketpop = @{ x0 = 445; y0 = 145; x1 = 675; y1 = 205; kind = 'kw'; kw = '邀请函'; minhit = 2; f = 6 }
    # 「点击空白处关闭」提示带（2026-11-18 标定）：弹窗底部白色小字，出现即说明该弹窗可点空白关掉。
    #   文字带实测 (506,625)-(644,642)（7 字，宽 138 高 17），区域四边留边后取 (490,606)-(660,660)。
    #   **区域中心 (575,633) 就是关闭点**——点字上仍在弹窗内，即使命也照样关闭，故不必另标点击坐标。
    #   判定：7 字池命中 ≥3 即命中（用户 2026-11-18 定），容忍 OCR 丢字；整串读到也直接算命中。
    blankclose = @{ x0 = 490; y0 = 606; x1 = 660; y1 = 660; kind = 'kw'; kw = '点击空白处关闭'; minhit = 3; f = 6 }
    # 升星成功弹窗（2026-11-19 标定，洗宠物用）：星级标题与属性行**必须分两框**。
    #   合框实测把「火」读成「灰」（属性名首字是判定核心，不能被标题行光晕污染），故拆开。
    #   petstar：标题行「星级」，判据 minhit=1（用户定：星级二字命中任一字即可）。
    #   petattr：属性行「新 XX强化 0 > N」，判据 minhit=2 且 must='光'（用户定：≥2 字且必须含光）。
    #   F=8 实测：「光属性强化」稳定含光；偶发把「属」读成「届」，2 字容错可吸收。
    petstar = @{ x0 = 340; y0 = 290; x1 = 500; y1 = 345; kind = 'kw'; kw = '星级'; minhit = 1; f = 8 }
    petattr = @{ x0 = 330; y0 = 330; x1 = 600; y1 = 400; kind = 'kw'; kw = '光属性强化'; minhit = 2; must = '光'; f = 8 }
    # 「返还材料」确认框（2026-11-19 标定，洗宠物重置链）：标题普通字体，F=8 稳定读出。
    # 用途：点「重置」后确认弹窗真的出来了再点确认键，防误点主界面。
    # 同弹窗的「恭喜获得」是描边艺术字，六档放大全读不出——不要为它建任务，
    #   用「blankclose 命中 且 petstar 不命中」认它（见 judges.md）。
    petresetpop = @{ x0 = 430; y0 = 125; x1 = 720; y1 = 180; kind = 'kw'; kw = '返还材料'; minhit = 2; f = 8 }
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
    # 主城顶栏体力数字（2026-12-20 用当日凌晨 169 张 1138×708 实机截图标定，wxstamnum.ps1 专用）：
    #   读顶部体力条右侧的「当前/上限」，区域 (322,94)-(398,124)，固定 F=8 单框。
    #   关键反例 d20-001-start.png 真值 160/100（溢出体力合法，调用方禁止加 Cur≤Max 校验）：
    #   只有 F8 读对；F6/F10 读成「气60/100」、F12 读成「、60/100」（三位被截成两位）。
    #   故本任务【禁止】配 boxes 多倍数兜底/投票——多框反而会把 160 错读成 60。
    #   27 张主城帧离线：26 张可被正则 (\d{1,3})/(\d{2,3}) 抽数（噪声前缀可吸收，如「气00/100」→0）；
    #   唯一失败 d20-049-c1town.png（「每日体力消耗阶段」黄面板+高级魂魄包浮窗遮挡，raw 只剩「[/100]」漏分子）。
    #   离线同图 OCR 结果恒定，重读无意义；实时路径由 wxstamnum 重新抓帧重读（默认再试 2 次）。
    #   适用范围：仅主城且顶栏无遮挡；体力弹窗、选角页、战斗、结算页此区没有数字，读空属正常。
    topbarstam = @{ x0 = 322; y0 = 94; x1 = 398; y1 = 124; kind = 'raw'; f = 8 }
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
        $geo = Get-ClientGeometry $hwnd
        if (-not (Test-WxMinClientW $geo.W)) {
            return (New-WxOcrResult -ExitCode 7 -Err "window too small ($($geo.W)x$($geo.H) < ${WX_MIN_CLIENT_W} width)，OCR 拒读" -Task $Task -Kind $Kind)
        }
        $bmp = Get-DesignBitmap $geo
    }

    if ($X1 -ge $bmp.Width -or $Y1 -ge $bmp.Height -or $X0 -lt 0 -or $Y0 -lt 0 -or $X0 -gt $X1 -or $Y0 -gt $Y1) {
        $bmp.Dispose()
        return (New-WxOcrResult -ExitCode 4 -Err "OCR 区域非法 ($X0,$Y0)-($X1,$Y1)" -Task $Task -Kind $Kind)
    }

    $bw = $X1 - $X0 + 1; $bh = $Y1 - $Y0 + 1
    $gs = New-Object System.Drawing.Bitmap $bw, $bh
    for ($y = 0; $y -lt $bh; $y++) {
        for ($x = 0; $x -lt $bw; $x++) {
            $c = $bmp.GetPixel($X0 + $x, $Y0 + $y)
            if ($NoInvert) { $gray = [int](0.299 * $c.R + 0.587 * $c.G + 0.114 * $c.B) }
            else { $gray = 245 - [int](0.299 * $c.R + 0.587 * $c.G + 0.114 * $c.B) }
            if ($gray -lt 0) { $gray = 0 }
            if ($gray -gt 255) { $gray = 255 }
            $gs.SetPixel($x, $y, [System.Drawing.Color]::FromArgb($gray, $gray, $gray))
        }
    }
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
        if (Test-WxKwHit $text '取消自动') { $cls = "ON" }
        elseif (Test-WxKwHit $text '自动战斗') { $cls = "OFF" }
    } elseif ($Kind -eq 'kw') {
        $kw = $TaskDef.kw
        $minhit = 0; if ($TaskDef -and $TaskDef.Contains('minhit')) { $minhit = $TaskDef.minhit }
        $pool = $kw
        $kw2 = ''
        if ($TaskDef -and $TaskDef.Contains('kw2')) { $kw2 = $TaskDef.kw2; $pool = "$kw$kw2" }
        $hit = $text.Contains($kw) -or ($kw2 -ne '' -and $text.Contains($kw2))
        if (-not $hit) { $hit = Test-WxKwHit $text $pool $minhit }
        # must（2026-11-19）：任务可声明「必须出现的字」，字符池容错命中后还要过这一关。
        # 用途：属性名 2 字容错可能不含关键首字（如「性强化」），洗宠物必须确认是「光」。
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
    $geo = Get-ClientGeometry $h
    if (-not (Test-WxMinClientW $geo.W)) {
        return (New-WxClickResult -ExitCode 7 -Err "window too small ($($geo.W)x$($geo.H) < ${WX_MIN_CLIENT_W} width)，拒绝点击" -Log @("DONE"))
    }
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

# ================= 探针自愈（P5b，2026-11-01 从 wxgrind 私有实现固化）=================
# 原 wxgrind.Invoke-ProbeHeal。口径见 2026-11-01 用户定版（D1），2026-12-08 补运行尺寸口径：
#   **不自动 wxresize** —— 运行只按设计尺寸 1138x708；窗口没调好属开工前的事，自愈不负责改窗口。
#   自动拉窗口属越权，且每次多付 1.3s+；旧承诺「宽≥1000 任意尺寸都能用」已作废。
# ERR 后只原地重探一次，覆盖前台抖动/偶发异常；仍 ERR 则原样返回交调用方停机。
function Invoke-WxProbeHeal {
    param([int]$Pid2 = 0, [switch]$Quick)
    $r = Invoke-WxProbe -Pid2 $Pid2 -Quick:$Quick
    if (-not $r.Err) { return $r }
    # ⚠ 提示一律 Write-Host：裸字符串会被 $x = Func 吸收进返回值（2026-11-01 冒烟实证）
    Write-Host "HEAL: probe ERR -> reprobe once (no resize)"
    Start-Sleep -Milliseconds 1000
    $r = Invoke-WxProbe -Pid2 $Pid2 -Quick:$Quick
    if ($r.Err) { Write-Host "HEAL: reprobe still ERR -> give up (交调用方停机)" }
    return $r
}