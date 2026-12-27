param([int]$Rounds = 1, [int]$Pid2 = 0, [int]$RetryX = 936, [int]$RetryY = 269, [int]$SettleWaitSec = 90, [int]$EnterWaitSec = 25, [int]$RetryAttempts = 1, [switch]$AutoRetry, [bool]$Revive = $true, [int]$ReviveMax = 2)
# 固化刷本循环（主力）——2026-12-27 收束改版：状态判据统一走 _wxcore.Invoke-WxScreenJudge，
#   等结算/等进图共用 _wxflow.Wait-WxState（唯一去抖处；弹窗连续 3 次确认后交 Invoke-WxPopupGuard 处置）。
# 流程/轮：等结算(PAGE:SETTLE) → 点再来一次 → 等进图(PAGE:BATTLE_*) → 确保自动战斗 → 下一轮
# 退出码（三档契约：0=达成 / 2=未达成但画面干净可原地重试 / 其它=STOP，细分码仅供诊断）：
#   0=本轮目标达成且已自证 | 2=未达成但画面干净可原地重试（结算超时 / 点击未进图）
#   3=自动战斗确保失败
#   5=资源不足停机 —— **必须同时看 reason=**（reason=STAMINA 真体力不足收工；reason=TICKET 门票不足换图继续；
#       reason=TOOLTIP_UNCLOSED 提示关不掉；reason=UNKNOWN 读不出）
#   6=弹窗未消/红线（顶号/未知/复活次数用尽）  7=被踢回登录页（交操作员重登）  9=判定/点击故障
#   1=窗口未找到（-AutoRetry 预检）
# 复活（2026-11-01 第二层，用户定版）：-Revive 默认开，-ReviveMax 默认 2（整个运行共享配额）。
#   段1 遇 POPUP:REVIVE 且还有配额 → Guard 点「立即复活」→ 重开自动战斗 → 继续等；
#   配额用尽则按红线 exit 6 交人工。`-Revive $false` 关闭。
$scripts = $PSScriptRoot
. (Join-Path $PSScriptRoot '_wxcommon.ps1')
. (Join-Path $PSScriptRoot '_wxcore.ps1')
. (Join-Path $PSScriptRoot '_wxflow.ps1')
# 运行尺寸强制对齐（2026-12-08 定版）：客户区不是设计尺寸 1138x708 就自动调回，调不回来停手（exit 7）
if (-not (Assert-WxDesignSize -Pid2 $Pid2)) { exit 7 }
# -RetryAttempts（2026-11-01 新增，默认 1）：段2「点再来一次」的内部重试次数。默认只点 1 次，
#   失败 exit 2 交编排层重试（重试权归编排层，避免内部×外部次数相乘误触）。
# -AutoRetry（2026-10-25 新增）：每轮点击前自动扫描结算暗红按钮位置（Resolve-WxRetryCoords），
#   扫描失败回退固定坐标。-RetryX/-RetryY 是回退坐标。
if ($AutoRetry) {
    $script:grindHwnd = Find-GameWindow -Pid2 $Pid2
    if ($script:grindHwnd -eq [IntPtr]::Zero) { "ERR: window not found (pid=$Pid2)"; exit 1 }
    $null = Get-ClientGeometry $script:grindHwnd
}

function Invoke-Click([string]$steps) {
    & "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "$scripts\wxclick.ps1" -Pid2 $Pid2 -Steps $steps 2>&1 | ForEach-Object { "$_" }
}
# 自动战斗确保（全链唯一入口=wxautoensure）。入场与复活后共用一处。返回 $true=已确保 ON。
function Invoke-EnsureAuto {
    $out = & "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "$scripts\wxautoensure.ps1" -Pid2 $Pid2 -TimeoutSec 30 2>&1
    $out | ForEach-Object { "$_" }
    return (($out -join "`n") -match 'AUTO_ENSURED')
}
# 体力/门票说明弹窗裁定（Resolve-WxStaminaStop 单源）：Wait-WxState 返回 STAMINA 时统一走这里。
#   CONTINUE=道具说明已关掉，继续等；其余=停机（reason=TICKET/STAMINA/TOOLTIP_UNCLOSED/UNKNOWN/ERR）。
function Invoke-StaminaVerdict([int]$Attempt) {
    $rs = Resolve-WxStaminaStop -Pid2 $Pid2 -Attempt $Attempt
    if ($rs.Action -eq "CONTINUE") { return $rs }
    if ($rs.Reason -eq "TICKET") { "STOP: ticket popup, not stamina (换图继续，勿收工) reason=TICKET ocr=[$($rs.Raw)]"; exit 5 }
    if ($rs.Reason -eq "STAMINA") { "STOP: stamina popup, confirmed by ocr reason=STAMINA ocr=[$($rs.Raw)]"; exit 5 }
    if ($rs.Reason -eq "ERR") { "STOP: stamina verdict failed (dismiss/probe error) reason=ERR err=[$($rs.Err)]"; exit 9 }
    "STOP: stamina popup, ocr unconfirmed reason=$($rs.Reason) ocr=[$($rs.Raw)] err=[$($rs.Err)]"; exit 5
}

$reviveLeft = 0
if ($Revive) { $reviveLeft = $ReviveMax }
for ($i = 1; $i -le $Rounds; $i++) {
    "=== round $i/$Rounds ==="
    # 1) 等结算页（Wait-WxState：唯一去抖/等待处；弹窗 3 连确认后交 PopupGuard）
    $w = $null
    $tooltipCloses = 0
    while ($true) {
        while ($true) {
            $w = Wait-WxState -Pid2 $Pid2 -TargetPage "SETTLE" -TimeoutSec $SettleWaitSec -VerifyLogin -AllowRevive:($reviveLeft -gt 0)
            if ($w.Result -ne "REVIVED") { break }
            $reviveLeft--
            "round ${i}: REVIVED (left=$reviveLeft) -> re-ensure auto"
            if (-not (Invoke-EnsureAuto)) { "STOP: auto ensure failed after revive"; exit 3 }
        }
        if ($w.Result -eq "STAMINA") {
            $rs = Invoke-StaminaVerdict ($tooltipCloses + 1)
            $tooltipCloses++
            if ($tooltipCloses -gt 3) { "STOP: resource tooltip keeps popping ($tooltipCloses times) reason=TOOLTIP_LOOP last=[$($rs.Raw)]"; exit 5 }
            "round ${i}: resource tooltip closed (#$tooltipCloses), re-wait settle"
            continue
        }
        break
    }
    switch ($w.Result) {
        "OK"         { }
        "TIMEOUT"    { "STOP: settle wait timeout ($SettleWaitSec s), last=$($w.State)"; exit 2 }
        "ERR"        { "STOP: judge error: $($w.Detail)"; exit 9 }
        "LOGIN"      { "STOP: kicked to login page (exit 7)"; exit 7 }
        "POPUP_STOP" { "STOP: persistent popup, $($w.Detail)"; exit 6 }
        default      { "STOP: unexpected wait result=$($w.Result)"; exit 9 }
    }
    $st = $w.State

    # 2) 点再来一次：点完等 800ms，就绪判定交给 Wait-WxState(BATTLE)
    $entered = $false
    for ($attempt = 1; $attempt -le $RetryAttempts; $attempt++) {
        $rc = Resolve-WxRetryCoords -Pid2 $Pid2 -EnableScan:$AutoRetry -FallbackX $RetryX -FallbackY $RetryY
        if ($rc.Err) { Write-Host "retry scan: $($rc.Err)" }
        if (-not $rc.Auto -and $AutoRetry) { Write-Host "retry autoscan failed, fallback fixed ($($rc.X),$($rc.Y))" }
        "round ${i}: click retry (attempt $attempt/$RetryAttempts, target=$($rc.X),$($rc.Y)$(if ($rc.Auto) { ' (auto)' } else { '' }))"
        Invoke-Click "$($rc.X):$($rc.Y):800" | Out-Null

        $ew = $null; $popCloses = 0
        while ($true) {
            $ew = Wait-WxState -Pid2 $Pid2 -TargetPage "BATTLE" -TimeoutSec $EnterWaitSec -VerifyLogin
            if ($ew.Result -ne "STAMINA") { break }
            $rsE = Invoke-StaminaVerdict ($popCloses + 1)
            $popCloses++
            "round ${i}: resource tooltip closed (enter wait #$popCloses), keep polling"
        }
        if ($ew.Result -eq "OK") { $entered = $true; $st = $ew.State; break }
        if ($ew.Result -eq "POPUP_STOP") { "STOP: persistent popup during enter wait, $($ew.Detail)"; exit 6 }
        if ($ew.Result -eq "LOGIN") { "STOP: kicked to login page during enter wait (exit 7)"; exit 7 }
        if ($ew.Result -eq "ERR") { "STOP: judge error during enter wait: $($ew.Detail)"; exit 9 }
        "round ${i}: not entered after attempt $attempt (state=$($ew.State), waited ${EnterWaitSec}s)"
    }
    if (-not $entered) { "STOP: retry click not entered ($RetryAttempts attempt(s), round $i) -> exit 2 (交编排层重试)"; exit 2 }
    "round ${i}: entered, state=$st"

    # 3) 自动战斗确保（无条件每场必调：ON 优先判定，已开则 0 点击）
    "round ${i}: ensure auto (wxautoensure)"
    if (-not (Invoke-EnsureAuto)) { "STOP: auto ensure failed"; exit 3 }
}
"LOOP: $Rounds rounds completed"
$jf = Invoke-WxScreenJudge -Pid2 $Pid2
"final screen=$($jf.Kind):$($jf.Value)"
