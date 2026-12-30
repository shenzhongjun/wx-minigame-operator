# _wxflow.ps1 — 跨链路策略层（模块化 P3，2026-11-01）
# 定位：模块层（_wxcore）回答「画面是什么状态」，本层回答「拿到这个状态该怎么办」。
# 契约：同 _wxcore —— 函数**只返回对象、不输出裸字符串**。裸字符串会被 $x = Func 吸收进返回值，
#       且「数组 -eq 字符串」在 PS 里是过滤不是全等，会掩盖故障（2026-11-01 冒烟实证，见 run-environment-pitfalls §2）。
# 依赖：调用方必须先 dot-source _wxcommon.ps1 与 _wxcore.ps1（同 _wxcore 约定）。
# 迁移原则：坐标/分类顺序/判定阈值一律零改动，只把各链内联逻辑收敛成函数。

# ---- 弹窗「确定 / 立即复活」按钮（设计坐标 1138x708，同一面板槽位）----
$WX_POPUP_CONFIRM_X = 700
$WX_POPUP_CONFIRM_Y = 513

function New-WxGuardResult {
    param([string]$Verdict = "STOP", [string]$Cls = "UNKNOWN", [bool]$Dismissed = $false, [bool]$Revived = $false, [string]$Err = "")
    [pscustomobject]@{ Verdict = $Verdict; Cls = $Cls; Dismissed = $Dismissed; Revived = $Revived; Err = $Err }
}

# 弹窗处置（唯一动作出口；2026-12-27 收束改版）
# IN : $Judge = Invoke-WxScreenJudge 的结果对象（Kind=POPUP；本函数不重新分类、不探针）
# OUT: Verdict = OK      已点「确定」并（可选）复验未被踢 → 调用方继续
#              = NONE    点击未生效（前台被抢等暂时状态）→ 调用方清零继续等，下一轮重判
#              = REVIVE  已点「立即复活」（仅 -AllowRevive）→ 调用方**必须重开自动战斗**再继续
#              = LOGIN   点完复验为登录页 → 调用方按被踢处理（exit 7 交重登）
#              = STOP    红线（顶号/未知/未授权的复活）→ 调用方停机
# 规则：IDLE（挂机）自动点确定；REVIVE 只在 -AllowRevive 时点；
#       RELOGIN / UNKNOWN 一律 STOP（wxrelogin -AssumeGold 人工授权时才放行点击）。
function Invoke-WxPopupGuard {
    param(
        [Parameter(Mandatory = $true)]$Judge,
        [int]$Pid2 = 0,
        [switch]$AssumeGold,
        [switch]$VerifyLogin,
        [switch]$AllowRevive,
        [int]$SettleMs = 2000
    )
    $cls = ""
    if ($Judge -and "$($Judge.Kind)" -eq "POPUP") { $cls = "$($Judge.Value)" }
    if ($cls -eq "") { return (New-WxGuardResult -Verdict "STOP" -Cls "UNKNOWN" -Err "guard called without POPUP judge") }

    if ($cls -eq "REVIVE") {
        if (-not $AllowRevive) { return (New-WxGuardResult -Verdict "STOP" -Cls $cls) }
        $c = $null
        try { $c = Invoke-WxClick -Steps "$($WX_POPUP_CONFIRM_X):$($WX_POPUP_CONFIRM_Y):1200" -Pid2 $Pid2 } catch { $c = $null }
        if (-not $c -or $c.ExitCode -ne 0) {
            $d = if ($c) { "exit=$($c.ExitCode) $($c.Err)" } else { "click returned null" }
            return (New-WxGuardResult -Verdict "NONE" -Cls $cls -Err "revive click not effective: $d")
        }
        return (New-WxGuardResult -Verdict "REVIVE" -Cls $cls -Dismissed $true -Revived $true)
    }

    if ($cls -ne "IDLE" -and -not $AssumeGold) { return (New-WxGuardResult -Verdict "STOP" -Cls $cls) }

    $c = $null
    try { $c = Invoke-WxClick -Steps "$($WX_POPUP_CONFIRM_X):$($WX_POPUP_CONFIRM_Y):800" -Pid2 $Pid2 } catch { $c = $null }
    if (-not $c -or $c.ExitCode -ne 0) {
        $d = if ($c) { "exit=$($c.ExitCode) $($c.Err)" } else { "click returned null" }
        return (New-WxGuardResult -Verdict "NONE" -Cls $cls -Err "confirm click not effective: $d")
    }
    if (-not $VerifyLogin) { return (New-WxGuardResult -Verdict "OK" -Cls $cls -Dismissed $true) }
    Start-Sleep -Milliseconds $SettleMs
    $o = $null
    try { $o = Invoke-WxOcr -Pid2 $Pid2 -Task server } catch { $o = $null }
    if ($o -and -not $o.Err -and $o.Hit) { return (New-WxGuardResult -Verdict "LOGIN" -Cls $cls -Dismissed $true) }
    return (New-WxGuardResult -Verdict "OK" -Cls $cls -Dismissed $true)
}

# ================= 等状态状态机（唯一去抖/等待处；2026-12-27 收束改版）=================
# 轮询 Invoke-WxScreenJudge，直到到目标页 / 弹窗处置 / 体力交回 / 超时。
# 参数：-TargetPage "SETTLE"（等结算）或 "BATTLE"（等进图，BATTLE_ON/OFF 都算到）或具体页面值；-TimeoutSec 按真实墙钟秒数计
# Result 取值：
#   OK          已到目标页（State 形如 PAGE:SETTLE）
#   TIMEOUT     超时（画面干净，可重试）
#   ERR         判定故障（STOP）
#   LOGIN       被踢回登录页（需重登）
#   POPUP_STOP  弹窗未消/红线（STOP；exit 6）
#   STAMINA     体力/门票说明（交调用方 Resolve-WxStaminaStop 裁定：关掉继续 / 停机）
#   REVIVED     已点「立即复活」（仅 -AllowRevive）→ 调用方必须重开自动战斗后重新等待
function New-WxWaitResult {
    param([string]$Result = "OK", [string]$State = "", [string]$Detail = "")
    [pscustomobject]@{ Result = $Result; State = $State; Detail = $Detail }
}

function Wait-WxState {
    param(
        [int]$Pid2 = 0,
        [string]$TargetPage = "SETTLE",
        [int]$TimeoutSec = 90,
        [int]$PopupConfirmN = 3,      # POPUP 连击确认次数（滤掉瞬时画面）
        [int]$StaminaConfirmN = 3,    # 体力弹窗连击确认次数（滤掉瞬时绿色特效）
        [int]$UnknownDeepN = 10,      # UNKNOWN 连续多少次后查一次登录页
        [switch]$VerifyLogin,
        [switch]$AllowRevive
    )
    $popStreak = 0; $stamStreak = 0; $unkStreak = 0
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $j = Invoke-WxScreenJudge -Pid2 $Pid2
    while ($true) {
        if ($j.Err) { return (New-WxWaitResult -Result "ERR" -State "ERR" -Detail $j.Err) }
        $label = "$($j.Kind):$($j.Value)"

        if ($j.Kind -eq "PAGE") {
            $isTarget = $false
            if ($TargetPage -eq "BATTLE") { $isTarget = ($j.Value -in @("BATTLE_ON", "BATTLE_OFF")) }
            else { $isTarget = ($j.Value -eq $TargetPage) }
            if ($isTarget) { return (New-WxWaitResult -Result "OK" -State $label) }
            $popStreak = 0; $stamStreak = 0; $unkStreak = 0
        } elseif ($j.Kind -eq "POPUP") {
            $stamStreak = 0; $unkStreak = 0
            $popStreak++
            if ($popStreak -ge $PopupConfirmN) {
                $g = Invoke-WxPopupGuard -Pid2 $Pid2 -Judge $j -VerifyLogin:$VerifyLogin -AllowRevive:$AllowRevive
                if ($g.Verdict -eq "OK") { $popStreak = 0 }
                elseif ($g.Verdict -eq "NONE") { $popStreak = 0 }
                elseif ($g.Verdict -eq "LOGIN") { return (New-WxWaitResult -Result "LOGIN" -State $label -Detail "cls=$($g.Cls)") }
                elseif ($g.Verdict -eq "REVIVE") { return (New-WxWaitResult -Result "REVIVED" -State $label -Detail "cls=$($g.Cls)") }
                else { return (New-WxWaitResult -Result "POPUP_STOP" -State $label -Detail "cls=$($g.Cls)$(if ($g.Err) { " err=$($g.Err)" })") }
            }
        } elseif ($j.Kind -eq "RESOURCE") {
            $popStreak = 0; $unkStreak = 0
            $stamStreak++
            if ($stamStreak -ge $StaminaConfirmN) { return (New-WxWaitResult -Result "STAMINA" -State $label -Detail "confirmed x$stamStreak") }
        } else {
            # UNKNOWN / OCCLUDED 等
            $popStreak = 0; $stamStreak = 0
            if ($j.Kind -eq "UNKNOWN" -and $j.Value -eq "UNKNOWN") {
                $unkStreak++
                if ($unkStreak -ge $UnknownDeepN) {
                    $o = $null
                    try { $o = Invoke-WxOcr -Pid2 $Pid2 -Task server } catch { $o = $null }
                    if ($o -and -not $o.Err -and $o.Hit) { return (New-WxWaitResult -Result "LOGIN" -State "LOGIN_PAGE" -Detail "deep probe: server OCR hit") }
                    $unkStreak = 0
                }
            } else { $unkStreak = 0 }
        }

        Start-Sleep -Seconds 1
        if ($sw.Elapsed.TotalSeconds -ge $TimeoutSec) {
            # 超时前补读一次最新画面，避免把本轮 OCR 前采到的旧标签报给调用方
            $jf = $null
            try { $jf = Invoke-WxScreenJudge -Pid2 $Pid2 } catch { $jf = $null }
            if ($jf -and -not $jf.Err) { $label = "$($jf.Kind):$($jf.Value)" }
            return (New-WxWaitResult -Result "TIMEOUT" -State $label)
        }
        $j = Invoke-WxScreenJudge -Pid2 $Pid2
    }
}
# ================= blankclose 关窗状态机（2026-12-26 从 wxclaim / wxbaoku / wxblankclose 三处收敛）=================
# 唯一职责：OCR 读底部「点击空白处关闭」提示 → 命中才点提示带中心（blankclose 任务区域中心，
#           坐标唯一出处 WxOcrTasks.blankclose）→ 复读确认提示消失。读不到绝不盲点。
# 契约：同本文件其它函数——只返回结果对象、不打印裸字符串；输出行由各薄壳自己格式化。
# 参数：
#   -Pid2    游戏窗口 pid（实机）
#   -Img     离线归一化截图；非空时只识别、绝不点击（等价自动 -NoClick，保留 wxblankclose -Img 旧行为）
#   -WaitSec >0：时限内每 800ms 轮询一次（claim/baoku 领奖窗用，默认由调用方传 5）；
#            0：只识别一次（wxblankclose 薄壳旧行为）
#   -NoClick 只判不点（实机干跑）
#   -Tag     调用方段标记（stage1/stage2/reward），原样放进结果供薄壳打印
#   -Debug   透传 Invoke-WxOcr -Debug，DebugLine 原样回传
# Result.Status：
#   CLOSED      命中→已点→复验提示消失（ExitCode 0）
#   DRYRUN      命中但 -Img/-NoClick，未点击（ExitCode 0）
#   MISS        时限内/单次未读到提示（ExitCode 2，未点击）
#   STILL       点了但复验仍命中（ExitCode 9，需人工核对）
#   VERIFY_ERR  点后复验 OCR 出错/引擎不可用，无法确认是否关闭（ExitCode 7；待办 #27，2026-12-27 修）
#   UNAVAILABLE 首次识别时 OCR 引擎不可用（ExitCode 7，环境问题）
#   ERR         OCR 或点击返回错误（ExitCode 取底层码）
function New-WxBlankCloseResult {
    param(
        [string]$Status = "",
        [int]$ExitCode = 0,
        [string]$Tag = "",
        [string]$Raw = "",
        [string]$VerifyRaw = "",
        [string]$Err = "",
        [string]$DebugLine = "",
        [object[]]$Log = @(),
        [int]$ClickX = 0,
        [int]$ClickY = 0
    )
    [pscustomobject]@{
        Status    = $Status
        ExitCode  = $ExitCode
        Tag       = $Tag
        Raw       = $Raw
        VerifyRaw = $VerifyRaw
        Err       = $Err
        DebugLine = $DebugLine
        Log       = $Log
        ClickX    = $ClickX
        ClickY    = $ClickY
    }
}

function Invoke-WxBlankClose {
    param(
        [int]$Pid2 = 0,
        [string]$Img = "",
        [int]$WaitSec = 0,
        [switch]$NoClick,
        [string]$Tag = "",
        [switch]$Debug
    )

    # 关闭点＝OCR 任务区域中心（与 coords.md 通用点 (575,633) 同源；禁止在调用方另写固定坐标）
    $bcTask = $script:WxOcrTasks['blankclose']
    $bx = [int](($bcTask.x0 + $bcTask.x1) / 2)
    $by = [int](($bcTask.y0 + $bcTask.y1) / 2)

    # ---- 识别（WaitSec>0 走 deadline 轮询；OCR 错误/引擎不可用/命中立即跳出）----
    $ocr = $null
    if ($WaitSec -gt 0) {
        $deadline = (Get-Date).AddSeconds($WaitSec)
        do {
            $ocr = Invoke-WxOcr -Pid2 $Pid2 -Img $Img -Task 'blankclose' -Debug:$Debug
            if ($ocr.Err -or $ocr.Kind -eq 'unavailable' -or $ocr.Hit) { break }
            Start-Sleep -Milliseconds 800
        } while ((Get-Date) -lt $deadline)
    }
    else {
        $ocr = Invoke-WxOcr -Pid2 $Pid2 -Img $Img -Task 'blankclose' -Debug:$Debug
    }

    if ($ocr.Err) {
        return (New-WxBlankCloseResult -Status 'ERR' -ExitCode $ocr.ExitCode -Tag $Tag -Raw "$($ocr.Raw)" -Err "$($ocr.Err)" -DebugLine "$($ocr.DebugLine)" -ClickX $bx -ClickY $by)
    }
    if ($ocr.Kind -eq 'unavailable') {
        return (New-WxBlankCloseResult -Status 'UNAVAILABLE' -ExitCode 7 -Tag $Tag -Raw "$($ocr.Raw)" -DebugLine "$($ocr.DebugLine)" -ClickX $bx -ClickY $by)
    }
    if (-not $ocr.Hit) {
        return (New-WxBlankCloseResult -Status 'MISS' -ExitCode 2 -Tag $Tag -Raw "$($ocr.Raw)" -DebugLine "$($ocr.DebugLine)" -ClickX $bx -ClickY $by)
    }

    # ---- 命中但只判不点（离线图 / -NoClick）----
    if ($Img -ne "" -or $NoClick) {
        return (New-WxBlankCloseResult -Status 'DRYRUN' -ExitCode 0 -Tag $Tag -Raw "$($ocr.Raw)" -DebugLine "$($ocr.DebugLine)" -ClickX $bx -ClickY $by)
    }

    # ---- 点击提示带中心（点击后等 700ms 沿用原三条链参数）----
    $close = Invoke-WxClick -Pid2 $Pid2 -Steps "${bx}:${by}:700"
    if ($close.Err -or $close.ExitCode -ne 0) {
        return (New-WxBlankCloseResult -Status 'ERR' -ExitCode $close.ExitCode -Tag $Tag -Raw "$($ocr.Raw)" -Err "$($close.Err)" -Log @($close.Log) -DebugLine "$($ocr.DebugLine)" -ClickX $bx -ClickY $by)
    }

    # ---- 复验：再读一次，仍命中＝没关掉（点后等 600ms 沿用原参数）----
    Start-Sleep -Milliseconds 600
    $verify = Invoke-WxOcr -Pid2 $Pid2 -Task 'blankclose'
    # 复验 OCR 本身出错/引擎不可用时不能当「已关闭」：Hit=false 也可能是没读成（待办 #27）
    if ($verify.Err -or $verify.Kind -eq 'unavailable') {
        $verifyWhy = if ($verify.Kind -eq 'unavailable') { 'OCR engine unavailable' } else { "$($verify.Err)" }
        return (New-WxBlankCloseResult -Status 'VERIFY_ERR' -ExitCode 7 -Tag $Tag -Raw "$($ocr.Raw)" -VerifyRaw "$($verify.Raw)" -Err "verify OCR failed: $verifyWhy" -Log @($close.Log) -ClickX $bx -ClickY $by)
    }
    if ($verify.Hit) {
        return (New-WxBlankCloseResult -Status 'STILL' -ExitCode 9 -Tag $Tag -Raw "$($ocr.Raw)" -VerifyRaw "$($verify.Raw)" -Log @($close.Log) -ClickX $bx -ClickY $by)
    }

    return (New-WxBlankCloseResult -Status 'CLOSED' -ExitCode 0 -Tag $Tag -Raw "$($ocr.Raw)" -VerifyRaw "$($verify.Raw)" -Log @($close.Log) -ClickX $bx -ClickY $by)
}