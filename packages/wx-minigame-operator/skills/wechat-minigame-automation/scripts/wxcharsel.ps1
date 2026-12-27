param([int]$Char = 0, [int]$Pid2 = 0, [switch]$StartGame, [switch]$Perf, [switch]$SkipGuard, [switch]$NoFlip, [int]$DragDist = 320)
# 选角专职脚本（2026-10-27 用户定版拆分；2026-10-31 晚重构等待策略；2026-12-28 支持 1~8 号）
# 流程：状态守卫 → 起始态自适应进选角页（主城点「选角」/已在选角页直进，其余 STOP）
#       → 归位：往上拖动 3 下（不判屏，把列表刷回第一屏）→ Char 5~8 点翻页 (139,536) 切到第二屏
#       → 幂等双击目标卡 → -StartGame 时点开始游戏(1018,634) 并轮询 Test-WxTownPage 确认主城；默认停在选角页
# 卡表（唯一权威，坐标语言 1138x708）：
#   1(138,342) 2(421,342) 3(704,340) 4(987,340)   第一屏
#   5(138,370) 6(421,370) 7(704,370) 8(987,370)   第二屏（行 y=370，比第一屏低 28px）
#   翻页：点 (139,536) 与点下排名字条等效（第一屏→第二屏）；不判屏，也不做第二屏→第一屏的翻页按钮。
#   归位：每次进场固定往上拖动 3 下（默认起点 (569,610)，拖动距离 -DragDist 默认 320 设计 px，
#         即终点 (569, 610-320)=(569,290)）；第一屏上多拖不动，幂等，所以不用先判屏。
# -NoFlip：调用方已人工把目标卡摆到当前屏，跳过归位拖动和翻页，直接双击卡。
# 判据：选角页=wxocr charsel；主城=探针 TOWN_PAGE（底层 Test-WxTownPage 身份区 OCR）。
# OCR 判不了选中态（金框描边）——选卡靠幂等双击（用户定版，勿再提选中态验证）。
# 前台/最小窗口守卫由 wxclick/wxocr 内置（Confirm-WxForeground / Test-WxMinClientW）。
# ⚠️ 等待策略（2026-10-31 晚，用户现场观察驱动）：点击后只等 400~600ms 让点击生效，随后一律
#    **轮询 OCR 判定就绪即走**，禁止再硬等固定秒数。原「点选角等 3s / 切屏后等 0.9s 再串行测两屏 /
#    双击各等 1.5s」是选角段 34s 的主要来源（用户原话：点进游戏后停半天才切屏、切完又过好几秒才点角色）。
# -Perf：输出各段累计计时（t=Ns），用于定位慢在哪一步；默认关，不影响逻辑。
$scripts = $PSScriptRoot
# 同进程模块库（2026-10-31 晚）：OCR 引擎在进程内缓存，本脚本 4 次 OCR 从各约 3s 降到首次 1s + 后续 0.25s。
. (Join-Path $scripts '_wxcommon.ps1')
. (Join-Path $scripts '_wxcore.ps1')
# 2026-12-27：起点守卫用 Invoke-WxScreenJudge 统一判定；挂机弹窗交 Invoke-WxPopupGuard 处置（策略层单源）。
. (Join-Path $scripts '_wxflow.ps1')
# 运行尺寸强制对齐（2026-12-08 定版）：客户区不是设计尺寸 1138x708 就自动调回，调不回来停手（exit 7）
if (-not (Assert-WxDesignSize -Pid2 $Pid2)) { exit 7 }
$T0 = Get-Date
function TS { if ($Perf) { return " t=$([int]((Get-Date) - $T0).TotalSeconds)s" } return "" }

if ($Char -lt 1 -or $Char -gt 8) { "ERR: Char must be 1-8"; exit 1 }
if ($DragDist -lt 50 -or $DragDist -gt 500) { "ERR: DragDist must be 50-500 (design px)"; exit 1 }
$card = @{ 1 = "138:342"; 2 = "421:342"; 3 = "704:340"; 4 = "987:340"; 5 = "138:370"; 6 = "421:370"; 7 = "704:370"; 8 = "987:370" }

function Invoke-Click([string]$steps) {
    # 同进程调用（原为 wxclick.ps1 子进程）：省掉每次约 1.3s 进程启动。日志走 Write-Host，不污染返回值。
    try { $r = Invoke-WxClick -Steps $steps -Pid2 $Pid2 } catch { Write-Host "click ERR: $_"; return }
    if ($r.Err) { Write-Host "click ERR: $($r.Err)"; return }
    foreach ($l in $r.Log) { if ($l -ne 'DONE') { Write-Host "$l" } }
}
function Invoke-SwipeUp([int]$Dist) {
    # 归位拖动（纯鼠标手势）：设计坐标 (569,610) 按下左键 → 分 12 段上移到 (569, 610-Dist) → 抬起。
    # 前台/最小窗守卫同 Invoke-WxClick（失败原因写 Write-Host，不污染返回值）；返回 $true/$false。
    $h = Find-GameWindow -Pid2 $Pid2
    if ($h -eq [IntPtr]::Zero) { Write-Host "drag ERR: window not found (pid=$Pid2)"; return $false }
    [WXCommon]::SetForegroundWindow($h) | Out-Null
    Start-Sleep -Milliseconds 350
    if (-not (Confirm-WxForeground $h)) { Write-Host "drag ERR: game not foreground，拒绝拖动"; return $false }
    $geo = Get-ClientGeometry $h
    if (-not (Test-WxMinClientW $geo.W)) { Write-Host "drag ERR: window too small ($($geo.W)x$($geo.H))，拒绝拖动"; return $false }
    $p1 = ConvertTo-ScreenPoint $geo 569 610
    $p2 = ConvertTo-ScreenPoint $geo 569 (610 - $Dist)
    $ok = $false
    try {
        [WXCommon]::SetCursorPos($p1.X, $p1.Y) | Out-Null
        Start-Sleep -Milliseconds 120
        [WXCommon]::mouse_event(0x0002, 0, 0, 0, [UIntPtr]::Zero)   # 左键按下
        Start-Sleep -Milliseconds 60
        $swipeSteps = 12
        for ($si = 1; $si -le $swipeSteps; $si++) {
            $cx = [int]($p1.X + ($p2.X - $p1.X) * $si / $swipeSteps)
            $cy = [int]($p1.Y + ($p2.Y - $p1.Y) * $si / $swipeSteps)
            [WXCommon]::SetCursorPos($cx, $cy) | Out-Null
            Start-Sleep -Milliseconds 25
        }
        Start-Sleep -Milliseconds 60
        $ok = $true
    } finally {
        [WXCommon]::mouse_event(0x0004, 0, 0, 0, [UIntPtr]::Zero)   # 左键抬起（异常也要抬，避免卡住按键）
    }
    if ($ok) { Write-Host "drag up 569,610 -> 569,$(610 - $Dist) screen $($p1.X),$($p1.Y) -> $($p2.X),$($p2.Y)" }
    return $ok
}

function Test-OcrTask([string]$task) {
    # 同进程调用（原为 wxocr.ps1 子进程）；引擎缓存后每次约 0.25s
    try { $o = Invoke-WxOcr -Pid2 $Pid2 -Task $task } catch { return $false }
    if ($o.Err) { return $false }
    return [bool]$o.Hit
}
function Enter-Charsel {
    # 点选角 (196,179) -> 轮询 charsel OCR，命中即走（原为点后硬等 3s 再判）
    for ($a = 1; $a -le 3; $a++) {
        $null = Invoke-Click "196:179:600"
        $deadline = (Get-Date).AddSeconds(4)
        while ((Get-Date) -lt $deadline) {
            if (Test-OcrTask "charsel") { Write-Host "enter-charsel attempt=$a HIT$(TS)"; return $true }
        }
        Write-Host "enter-charsel attempt=$a MISS, retry$(TS)"
    }
    return $false
}

# ---- 起始态守卫（-SkipGuard 时整段跳过：调用方 wxrelogin 已用 charsel OCR 确认在选角页，
#      再判定一遍是重复开销）----
if ($SkipGuard) {
    "guard skipped (caller confirmed charsel page)$(TS)"
} else {
    # ---- 起始态守卫（2026-12-27 收束：Invoke-WxScreenJudge 统一判定 + Invoke-WxPopupGuard 处置）----
    #   判定结论：PAGE:TOWN / PAGE:CHARSEL → 可开始；PAGE:SETTLE / PAGE:BATTLE_* → 已在游戏内，停手 exit 9；
    #   POPUP:IDLE → 点确定后重判一轮（最多 2 轮）；POPUP:RELOGIN/REVIVE/UNKNOWN → 红线 exit 9。
    #   其它（UNKNOWN / RESOURCE）→ 不在主城也不在选角页，停手 exit 9。
    $st = ""
    for ($guardPass = 1; $guardPass -le 2; $guardPass++) {
        $j = $null
        try { $j = Invoke-WxScreenJudge -Pid2 $Pid2 } catch { $j = $null }
        if ($null -eq $j -or $j.Err) { "STOP: judge error$(if ($j -and $j.Err) { ": $($j.Err)" })"; exit 9 }
        "start screen=$($j.Kind):$($j.Value)$(TS)"

        if ($j.Kind -eq "PAGE" -and $j.Value -eq "TOWN") { $st = "TOWN_PAGE"; break }
        if ($j.Kind -eq "PAGE" -and $j.Value -eq "CHARSEL") { $st = "CHARSEL_PAGE"; break }
        if ($j.Kind -eq "PAGE" -and $j.Value -in @("SETTLE", "BATTLE_ON", "BATTLE_OFF")) { "STOP: 已在游戏内(screen=PAGE:$($j.Value))，选角链不适用"; exit 9 }

        if ($j.Kind -eq "POPUP") {
            if ($j.Value -eq "IDLE") {
                $g = Invoke-WxPopupGuard -Pid2 $Pid2 -Judge $j -VerifyLogin
                "popup guard: verdict=$($g.Verdict) cls=$($g.Cls)$(if ($g.Err) { " err=$($g.Err)" })"
                if ($g.Verdict -eq "OK") { continue }
                if ($g.Verdict -eq "LOGIN") { "STOP: 挂机弹窗处置后复验为登录页(exit 7)，请走 wxrelogin 重登"; exit 7 }
                "STOP: 挂机弹窗未处置成功(verdict=$($g.Verdict))，截图人工核对"; exit 9
            }
            "STOP: 弹窗=$($j.Value)（顶号/复活/未知，红线），先走 wxrelogin.ps1 或人工处理"; exit 9
        }

        "STOP: 不在主城也不在选角页(screen=$($j.Kind):$($j.Value))，先 wxrelogin 或人工核对"; exit 9
    }
    if ($st -eq "") { "STOP: 挂机弹窗处置后两轮仍未确认主城/选角页，截图人工核对"; exit 9 }

    # ---- 进选角页（起始态自适应）----
    $charselOk = ($st -eq "CHARSEL_PAGE")
    if (-not $charselOk) { $charselOk = Test-OcrTask "charsel" }
    if (-not $charselOk) {
        if ($st -eq "TOWN_PAGE") {
            if (-not (Enter-Charsel)) { "STOP: 点选角 3 次未确认（charsel OCR 未命中），截图人工核对"; exit 9 }
        } else {
            "STOP: 不在主城也不在选角页(state=$st)，先 wxrelogin 或人工核对"; exit 9
        }
    }
    "charsel confirmed$(TS)"
}
# ---- 归位 + 翻页（不判屏，2026-12-28 定版）----
# 归位：固定往上拖动 3 下回第一屏（从第二屏也能拖回去；已在第一屏多拖不动，幂等），不管当前停在哪一屏。
# 翻页：目标 5~8 号在第二屏，点 (139,536) 翻页一次（与点下排名字条等效）。
# -NoFlip：调用方已人工把目标卡摆到当前屏，归位拖动和翻页都跳过，只点卡。
if (-not $NoFlip) {
    for ($dragN = 1; $dragN -le 3; $dragN++) {
        if (-not (Invoke-SwipeUp -Dist $DragDist)) { "STOP: 归位拖动第 $dragN 下失败（前台/窗口守卫拒绝），未点任何卡"; exit 7 }
    }
    "reset to screen1: drag up x3 dist=$DragDist$(TS)"
    if ($Char -ge 5) {
        Invoke-Click "139:536:600"
        "flip to screen2 (click 139,536, equivalent to bottom name strip)$(TS)"
    }
}

# ---- 幂等双击选卡（无选中态回读——用户定版）----
# 两次独立点击各等 600ms（原 1500ms）：目的只是确保「选中已生效 + 不被识别成误触」，用户实测
# 点完角色后进游戏本就很快，无需每次等 1.5s。合并成一次 wxclick 多步调用，省一次子进程启动。
Invoke-Click "$($card[$Char]):600;$($card[$Char]):600"
"char$Char card clicked (double, idempotent) at $($card[$Char])$(TS)"

# ---- 出口：默认停选角页；-StartGame 进游戏 ----
if (-not $StartGame) {
    "charsel done (stopped at charsel page, no start)；进游戏请加 -StartGame"
    exit 0
}
Invoke-Click "1018:634:600"
# 终态确认：旧 -Task town 已于 2026-12-19 删除，改轮询 Test-WxTownPage（探针 TOWN_PAGE 的同一实现）。
$deadline = (Get-Date).AddSeconds(15)
$townHit = $false
while ((Get-Date) -lt $deadline) {
    if ((Test-WxTownPage -Pid2 $Pid2).IsTown) { $townHit = $true; break }
    Start-Sleep -Milliseconds 500
}
if ($townHit) { "START ok: TOWN_PAGE confirmed (char$Char in town)$(TS)" }
else { "WARN: 开始游戏后 15s 未确认主城（可能加载慢/弹窗），截图人工核对$(TS)" }
