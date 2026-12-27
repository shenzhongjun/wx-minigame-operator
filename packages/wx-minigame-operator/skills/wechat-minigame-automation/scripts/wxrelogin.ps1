param([int]$Pid2 = 0, [int]$Char = 1, [int]$TownTimeoutSec = 90, [switch]$AssumeGold, [switch]$Perf)
# wxrelogin.ps1 — 组合重登链 v1（登录链唯一入口）
# 流程（2026-12-27 收束：画面判定统一走 Invoke-WxScreenJudge，弹窗处置统一走 Invoke-WxPopupGuard）：
#   阶段1 起始判定：PAGE:TOWN → 已在主城 exit 0；PAGE:SETTLE/BATTLE_* → 已在游戏内 exit 9；
#            POPUP:IDLE → 点确定继续；POPUP:RELOGIN/REVIVE/UNKNOWN → 红线 exit 9（-AssumeGold 人工放行除外）
#   阶段2 server OCR 轮询等登录页 → 点进入游戏 (571,527)
#   阶段3 charsel OCR 确认 → 委托 wxcharsel -Char N -StartGame
#   阶段4 轮询：PAGE:TOWN 成功；POPUP → Guard 处置（点击封顶 2 次）；其它继续等 → 超时 exit 9
# -AssumeGold=人工强制放行（对非 IDLE 弹窗也点确定，透传 Invoke-WxPopupGuard）。
# 复用单源：判定/处置/OCR 全部同进程调用 _wxcore/_wxflow 模块；wxcharsel 仍走子进程。
# 用法：powershell -NoProfile -ExecutionPolicy Bypass -File wxrelogin.ps1 [-Pid2 N] [-Char 1] [-TownTimeoutSec 90] [-AssumeGold] [-Perf]
# 退出码：0=RELOGIN_OK（确认到主城）｜ALREADY_TOWN（本来就在主城，未执行任何点击）；9=STOP（红线/超时/异常，人工核对）。
# -Perf：输出分段计时（t=Ns）与调用统计（perf: ...），默认关，不影响任何逻辑与耗时。
$ErrorActionPreference = 'Stop'
$scripts = $PSScriptRoot
$ps = "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe"
$T0 = Get-Date
$SubMs = 0; $SubN = 0; $CallN = 0
function TS { if ($Perf) { return " t=$([int]((Get-Date) - $T0).TotalSeconds)s" } return "" }
. (Join-Path $PSScriptRoot '_wxcommon.ps1')
. (Join-Path $PSScriptRoot '_wxcore.ps1')
. (Join-Path $PSScriptRoot '_wxflow.ps1')
# 运行尺寸强制对齐（2026-12-08 定版）：客户区不是设计尺寸 1138x708 就自动调回，调不回来停手（exit 7）
if (-not (Assert-WxDesignSize -Pid2 $Pid2)) { exit 7 }

function Invoke-Sub([string]$script, [string[]]$argList) {
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $r = & $ps -NoProfile -ExecutionPolicy Bypass -File "$scripts\$script" @argList 2>&1 | ForEach-Object { "$_" }
    $sw.Stop(); $script:SubMs += $sw.ElapsedMilliseconds; $script:SubN++; $script:CallN++
    $r
}
function Test-OcrTask([string]$task) {
    # 同进程调用；引擎缓存后每次约 0.25s
    try { $o = Invoke-WxOcr -Pid2 $Pid2 -Task $task } catch { return $false }
    if ($o.Err) { return $false }
    return [bool]$o.Hit
}
function Invoke-Click([string]$steps) {
    # 同进程调用；失败不影响主流程，靠后续状态判定兜底
    try { $null = Invoke-WxClick -Steps $steps -Pid2 $Pid2 } catch { }
}
function Get-Screen {
    # 同进程调 Invoke-WxScreenJudge；异常返回 $null（调用方按判定故障处理）
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    try { $r = Invoke-WxScreenJudge -Pid2 $Pid2 } catch { $sw.Stop(); $script:SubMs += $sw.ElapsedMilliseconds; $script:CallN++; return $null }
    $sw.Stop(); $script:SubMs += $sw.ElapsedMilliseconds; $script:CallN++
    return $r
}

# ---- 阶段1：起始画面判定 + 弹窗处置（红线分类）----
$j = Get-Screen
if ($null -eq $j -or $j.Err) { "STOP: judge error$(if ($j -and $j.Err) { ": $($j.Err)" })"; exit 9 }
"phase1 start screen=$($j.Kind):$($j.Value)$(TS)"
if ($j.Kind -eq "PAGE" -and $j.Value -eq "TOWN") { "ALREADY_TOWN: 已在主城，重登链不适用（未执行任何点击）"; exit 0 }
if ($j.Kind -eq "PAGE" -and $j.Value -in @("SETTLE", "BATTLE_ON", "BATTLE_OFF")) { "STOP: 已在游戏内(screen=PAGE:$($j.Value))，重登链不适用"; exit 9 }
if ($j.Kind -eq "POPUP") {
    "phase1 popup=$($j.Value)$(TS)"
    $g = Invoke-WxPopupGuard -Pid2 $Pid2 -Judge $j -AssumeGold:$AssumeGold
    if ($g.Verdict -eq "NONE") {
        "phase1 popup=NONE (点击未生效) -> continue$(TS)"
    } elseif ($g.Verdict -ne "OK") {
        "STOP: POPUP $($g.Cls)（顶号/未知弹窗红线，绝不自动点）$(if ($g.Err) { " err=$($g.Err)" })"; exit 9
    } else {
        "phase1 confirm clicked cls=$($g.Cls)$(if ($AssumeGold) { ' (AssumeGold)' } else { '' })"
    }
}

# ---- 阶段2：server OCR 轮询等登录页 → 点进入游戏 ----
$loginHit = $false
$deadline = (Get-Date).AddSeconds(30)
while ((Get-Date) -lt $deadline) {
    if (Test-OcrTask "server") { $loginHit = $true; break }
    Start-Sleep -Milliseconds 600
}
if ($loginHit) {
    "phase2 login page confirmed (server OCR)$(TS)"
    Invoke-Click "571:527:800"
    "phase2 enter-game clicked$(TS)"
} else {
    "phase2: 30s 未见登录页（可能已在选角页/加载中），继续按后续阶段判定$(TS)"
}

# ---- 阶段3：选角（OCR 确认后委托 wxcharsel 幂等链）----
$charselHit = $false
$deadline = (Get-Date).AddSeconds(20)
while ((Get-Date) -lt $deadline) {
    if (Test-OcrTask "charsel") { $charselHit = $true; break }
    Start-Sleep -Milliseconds 600
}
if (-not $charselHit) { "STOP: 20s 内未确认选角页（「选择角色」标题未命中），截图人工核对"; exit 9 }
"phase3 charsel confirmed -> wxcharsel char$Char startgame$(TS)"
$chArgs = @('-Char', $Char, '-StartGame', '-Pid2', $Pid2, '-SkipGuard')
if ($Perf) { $chArgs += '-Perf' }
$chOut = Invoke-Sub 'wxcharsel.ps1' $chArgs
$chOut | ForEach-Object { "charsel| $_" }
$chExit = $LASTEXITCODE
"phase3 wxcharsel done$(TS) exit=$chExit"
if ($chExit -ne 0) { "STOP: wxcharsel exit=$chExit"; exit 9 }

# ---- 阶段4：终态轮询（PAGE:TOWN 成功）----
$idleReclicked = 0
$deadline = (Get-Date).AddSeconds($TownTimeoutSec)
while ((Get-Date) -lt $deadline) {
    $j = Get-Screen
    if ($j -and -not $j.Err -and $j.Kind -eq "PAGE" -and $j.Value -eq "TOWN") {
        "RELOGIN_OK state=PAGE:TOWN char=$Char$(TS)"
        if ($Perf) { "perf: calls=$CallN (subproc=$SubN) module_ms=$SubMs" }
        exit 0
    }
    if ($j -and -not $j.Err -and $j.Kind -eq "POPUP") {
        if ($idleReclicked -ge 2) { "STOP: 弹窗反复在屏（分类后仍无法清除），截图人工核对"; exit 9 }
        "phase4 popup=$($j.Value)"
        $g = Invoke-WxPopupGuard -Pid2 $Pid2 -Judge $j
        if ($g.Verdict -eq "OK") { $idleReclicked++; continue }
        if ($g.Verdict -eq "NONE") { "phase4 popup=NONE (点击未生效) -> keep waiting"; continue }
        "STOP: POPUP $($g.Cls)（红线，绝不自动点）$(if ($g.Err) { " err=$($g.Err)" })"; exit 9
    }
    Start-Sleep -Milliseconds 1000
}
"STOP: ${TownTimeoutSec}s 内未到 TOWN_PAGE 终态（加载慢/异常弹窗），截图人工核对"; exit 9
