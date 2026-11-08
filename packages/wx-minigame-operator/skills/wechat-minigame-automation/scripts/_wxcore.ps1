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
        [double]$DistOn = 0, [double]$DistOff = 0, [double]$DistGear = -1, [int]$Hp = 0,
        [int]$Power = 0, [int]$Welfare = 0, [int]$Shop = 0, [int]$TownVotes = 0
    )
    [pscustomobject]@{
        ExitCode = $ExitCode; Err = $Err; Client = $Client; State = $State; Page = $Page; Note = $Note
        Gold = $Gold; Stam = $Stam; Settle = $Settle; Side = $Side; DistOn = $DistOn; DistOff = $DistOff; DistGear = $DistGear
        Hp = $Hp; Power = $Power; Welfare = $Welfare; Shop = $Shop; TownVotes = $TownVotes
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

# ================= 状态探针 =================
# IN : 游戏窗口在前台（或 -Img 传入完整客户区截图），画面状态未知
# OUT: State 为 GOLD_DIALOG / SETTLE_PAGE / TOWER_PAGE / AUTO_ON / AUTO_OFF / STAMINA_POP /
#      TOWN_PAGE / OCCLUDED / UNKNOWN 之一，且各区域像素计数一并返回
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
    $HX0 = 440; $HY0 = 655; $HX1 = 700; $HY1 = 680      # 底部血条区
    $NX0 = 30; $NY0 = 130; $NX1 = 160; $NY1 = 520       # 左侧分类栏白字区
    $TPX0 = 230; $TPY0 = 132; $TPX1 = 370; $TPY1 = 172  # town 战力条暗红
    $TWX0 = 658; $TWY0 = 60; $TWX1 = 735; $TWY1 = 155   # town 福利暗金
    $TSX0 = 848; $TSY0 = 80; $TSX1 = 895; $TSY1 = 115   # town 商城金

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

    $nHp = Get-WxPxCount $HX0 $HY0 $HX1 $HY1 6
    $nSide = Get-WxPxCount $NX0 $NY0 $NX1 $NY1 3
    $nPower = Get-WxPxCountX2 $TPX0 $TPY0 $TPX1 $TPY1 4
    $nTownW = Get-WxPxCountX2 $TWX0 $TWY0 $TWX1 $TWY1 5
    $nShop = Get-WxPxCountX2 $TSX0 $TSY0 $TSX1 $TSY1 5
    $townVotes = ($nPower -ge 150) + ($nTownW -ge 50) + ($nShop -ge 30)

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

    # ═══ 兜底：常量位置没认到、但齿轮"有点影"（0.25 < dGear ≤ 0.60）时，±12px 搜一次位置 ═══
    # 保留理由：写死位置上移/下移 4px 以上时 r=2 兜不住（只能吃 2px）。
    #   11-01 那张旧图实测偏移 (-8,-4)，就是这类。
    # ⚠ 门槛 0.60：主城实时 0.43 会进来，实测让它跑整套搜索要 +2s；所以再压一道血条门（下）。
    # ⚠ 搜到位置后用容差 r=2 复核（搜索本身用精确 Jaccard 只为快速定位，判定仍走容差尺度）。
    if (-not $战斗按钮可见 -and $dGear -le 0.60 -and $nHp -ge 20) {
        $bestGear = 9.0; $bestDx = 0; $bestDy = 0
        foreach ($dy in -12, -8, -4, 0, 4, 8, 12) {
            $gy = $WX_GEAR_Y0 + $dy
            if ($gy -lt 0) { continue }
            foreach ($dx in -12, -8, -4, 0, 4, 8, 12) {
                $gx = $WX_GEAR_X0 + $dx
                if ($gx -lt 0) { continue }
                $mG = Get-WxBmpMask $bmp $gx $gy $gw $gh
                $dg = (Get-WxJaccard $mG $tpl.Gear)
                if ($dg -lt $bestGear) { $bestGear = $dg; $bestDx = $dx; $bestDy = $dy }
            }
        }
        if ($bestGear -le 0.60) {
            $mGear2 = Get-WxBmpMask $bmp ($WX_GEAR_X0 + $bestDx) ($WX_GEAR_Y0 + $bestDy) $gw $gh
            $dGear = [math]::Round((Get-WxTolDist $mGear2 $tpl.Gear $gw $gh $TOL_R), 3)
            if ($dGear -le $thrG) {
                # 只认齿轮，**不在这里置「战斗类画面」**：这里若直接置 true，就绕过了上面的 AND 双门，
                #   还会让下游用"名义位置算出来的" $dOn/$dOff 去判 AUTO_ON（未经偏移复核，等于拿错位的值下结论）。
                # 2026-11-08 代码审查指出该矛盾。现在由下面的按钮复核来定稿：
                #   复核通过 → 战斗类画面成立 + dOn/dOff 用复核值；复核不通过 → 落 UNKNOWN（分不出开/关就不猜）。
                $齿轮可见 = $true
            }
            # 自动战斗按钮**单独搜**：它与齿轮的位移量并不相同（11-01 图齿轮 7px、按钮 7/4px），
            #   套齿轮的位移会差 3px。判据取两态更小的那个，且要 ≤ 阈值。
            $bestAuto = 9.0; $bestVOn = 9.0; $bestVOff = 9.0
            foreach ($dy in -12, -8, -4, 0, 4, 8, 12) {
                $by = $WX_BTN_Y0 + $dy
                if ($by -lt 0) { continue }
                foreach ($dx in -12, -8, -4, 0, 4, 8, 12) {
                    $bx = $WX_BTN_X0 + $dx
                    if ($bx -lt 0) { continue }
                    $mB = Get-WxBmpMask $bmp $bx $by $bw $bh
                    $vOn = (Get-WxJaccard $mB $tpl.On)
                    $vOff = (Get-WxJaccard $mB $tpl.Off)
                    $vMin = [math]::Min($vOn, $vOff)
                    if ($vMin -lt $bestAuto) { $bestAuto = $vMin; $bestVOn = $vOn; $bestVOff = $vOff; $bestBx = $bx; $bestBy = $by }
                }
            }
            if ($bestAuto -le 0.60) {
                $mB2 = Get-WxBmpMask $bmp $bestBx $bestBy $bw $bh
                $tOn = [math]::Round((Get-WxTolDist $mB2 $tpl.On $bw $bh $TOL_R), 3)
                $tOff = [math]::Round((Get-WxTolDist $mB2 $tpl.Off $bw $bh $TOL_R), 3)
                if ([math]::Min($tOn, $tOff) -le $thrB) {
                    $dOn = $tOn; $dOff = $tOff
                    $战斗按钮可见 = $true
                }
            }
        }
    }

    $bmp.Dispose()
    # 判据尺度：统一容差 F1（齿轮门 $thrG=0.20 / 按钮 $thrB=0.25），精确 Jaccard 已全线退役。
    # 开/关怎么分：**取更像的那一态**（谁小算谁），不再要求「两态差 ≥ N」。
    #   2026-11-08 20:1x 实测被这条坑过：容差尺度的两态距离天生挨得极近——
    #     1138 精图战斗开 on=0.000 / off=0.008（差 0.008）、11-06 旧图 on=0.199 / off=0.234（差 0.035）；
    #   定 0.01 的门会让「完美匹配那张」反而判不出（差 0.008 卡在门外），0.035 的却能过，纯属颠倒。
    #   两态模板本来就是同一个按钮（只差中间文字），容差一放宽就更像了，所以「差多少」不是有效信号，
    #   「谁更像」才是。风险已关：只有齿轮 dGear ≤ 0.50 才会算按钮，主城/选角页/弹窗全部走短路（dOn=dOff=1.0）。
    $state = "UNKNOWN"
    if (-not $战斗按钮可见 -and $nGold -ge 450) { $state = "GOLD_DIALOG" }
    elseif ($nSettle -ge 10 -and $战斗按钮可见) { $state = "SETTLE_PAGE" }
    elseif ($nSettle -ge 10 -and $nGold -lt 100) { $state = "TOWER_PAGE" }
    elseif ($战斗按钮可见 -and $dOn -le $thrB -and $dOn -le $dOff) { $state = "AUTO_ON" }
    elseif ($战斗按钮可见 -and $dOff -le $thrB -and $dOff -lt $dOn) { $state = "AUTO_OFF" }
    elseif ($nStam -ge 60) { $state = "STAMINA_POP" }
    elseif ($townVotes -ge 2) { $state = "TOWN_PAGE" }

    $page = switch -regex ($state) {
        "SETTLE_PAGE|AUTO_ON|AUTO_OFF" { if ($nSettle -ge 10) { "SETTLE" } else { "BATTLE" } }
        "TOWER_PAGE" { "TOWER" }
        "TOWN_PAGE" { "TOWN" }
        default {
            if ($nSide -ge 400) { "CHARSEL" }
            elseif (($nSide -lt 50) -and ($nGold -lt 50) -and ($nSettle -lt 5)) { "WORLD_MAP" }
            else { "UNKNOWN" }
        }
    }

    return (New-WxProbeResult -ExitCode 0 -Client $clientStr -State $state -Page $page `
            -Gold $nGold -Stam $nStam -Settle $nSettle -Side $nSide -DistOn $dOn -DistOff $dOff -DistGear $dGear `
            -Hp $nHp -Power $nPower -Welfare $nTownW -Shop $nShop -TownVotes $townVotes)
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

# ============ 体力/门票弹窗语义复核（2026-11-08 新增，待办 #4）============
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
#     在关卡详情页点 (1060,680) 空白处，提示立即关闭，探针回到 UNKNOWN/WORLD_MAP）。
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

# ============ 停机前的最终裁定：道具说明 → 关掉继续；其余 → 停机（2026-11-08，待办 #4）============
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
    scr1w = @{ x0 = 36; y0 = 130; x1 = 215; y1 = 204; kind = 'kw'; kw = '早睡早起身体好'; minhit = 3; kw2 = '圣骑士' }
    scr2w = @{ x0 = 36; y0 = 234; x1 = 215; y1 = 290; kind = 'kw'; kw = '豁达自在乐逍遥'; minhit = 3; kw2 = '重装机兵' }
    town = @{ x0 = 140; y0 = 150; x1 = 270; y1 = 205; kind = 'kw'; kw = '选角'; minhit = 2; retry = 2 }
    server = @{ x0 = 488; y0 = 447; x1 = 638; y1 = 492; kind = 'kw'; kw = '巨龙山脉'; minhit = 3 }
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

    $last = $null
    for ($a = 1; $a -le $attempts; $a++) {
        $current = Invoke-WxOcrOnce -Pid2 $Pid2 -Img $Img -Task $Task -X0 $X0 -Y0 $Y0 -X1 $X1 -Y1 $Y1 -F $F -NoInvert:$NoInvert -Kind $kind -TaskDef $t -Debug:$Debug
        if ($current.Err) { return $current }
        $last = $current
        if ($current.Hit) { return $current }
        if ($Task -eq "" -or $current.Kind -eq 'unavailable') { return $current }
        if ($a -lt $attempts) { Start-Sleep -Milliseconds 800 }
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
function Invoke-WxClick {
    param([string]$Steps = "", [int]$Pid2 = 0)

    $log = New-Object System.Collections.ArrayList
    $h = Find-GameWindow -Pid2 $Pid2
    if ($h -eq [IntPtr]::Zero) { return (New-WxClickResult -ExitCode 1 -Err "window not found (pid=$Pid2)") }
    [WXCommon]::SetForegroundWindow($h) | Out-Null
    Start-Sleep -Milliseconds 350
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
        Start-Sleep -Milliseconds 250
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
# 原 wxgrind.Invoke-ProbeHeal。口径见 2026-11-01 用户定版（D1）：
#   **不自动 wxresize** —— 几何层已把任意尺寸归一化到设计基准，只要客户区宽 >=1000（2026-11-08 由 800 抬高）任何窗口都能用；
#   wxresize 只能救「宽<1000」一种，而那恰是用户主动缩小的结果，自动拉回属越权且每次多付 1.3s+。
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