param([int]$Char = 0, [int]$Pid2 = 0, [switch]$StartGame, [switch]$Perf, [switch]$SkipGuard, [switch]$NoFlip, [int]$ScrollNotches = 3)
# 选角专职脚本（2026-10-27 用户定版拆分；2026-10-31 晚重构等待策略；2026-12-28 支持 1~8 号）
# 流程：状态守卫 → 起始态自适应进选角页（主城点「选角」/已在选角页直进，其余 STOP）
#       → 归位：鼠标放 (570,400) 滚轮往上滚 3 下（不判屏，把列表刷回第一屏；格数 -ScrollNotches 默认 3）
#       → Char 5~8 点翻页 (139,536) 切到第二屏 → 幂等双击目标卡
#       → -StartGame 时点开始游戏(1018,634) 并轮询 Test-WxTownPage 确认主城；默认停在选角页
# 卡表（唯一权威，坐标语言 1138x708）：
#   1(138,342) 2(421,342) 3(704,340) 4(987,340)   第一屏
#   5(138,370) 6(421,370) 7(704,370) 8(987,370)   第二屏（行 y=370，比第一屏低 28px）
#   翻页：点 (139,536) 与点下排名字条等效（第一屏→第二屏）；不判屏，也不做第二屏→第一屏的翻页按钮。
#   归位：每次进场固定滚轮往上滚 3 下（鼠标位置 (570,400)，每下 120=向上滚一格；第一屏上多滚不动，
#         幂等，所以不用先判屏）。不再用鼠标拖动（2026-12-28 用户定版：用滚轮）。
# -NoFlip：调用方已人工把目标卡摆到当前屏，跳过归位滚轮和翻页，直接双击卡。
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
if ($ScrollNotches -lt 1 -or $ScrollNotches -gt 20) { "ERR: ScrollNotches must be 1-20"; exit 1 }
$card = @{ 1 = "138:342"; 2 = "421:342"; 3 = "704:340"; 4 = "987:340"; 5 = "138:370"; 6 = "421:370"; 7 = "704:370"; 8 = "987:370" }

function Invoke-Click([string]$steps) {
    # 同进程调用（原为 wxclick.ps1 子进程）：省掉每次约 1.3s 进程启动。日志走 Write-Host，不污染返回值。
    try { $r = Invoke-WxClick -Steps $steps -Pid2 $Pid2 } catch { Write-Host "click ERR: $_"; return }
    if ($r.Err) { Write-Host "click ERR: $($r.Err)"; return }
    foreach ($l in $r.Log) { if ($l -ne 'DONE') { Write-Host "$l" } }
}
function Invoke-WheelUp([int]$Notches) {
    # 归位滚轮：鼠标移到设计坐标 (570,400)（同 wxscroll 默认点），轮子往上滚 $Notches 格（每格 120，中间隔 250ms）。
    # 前台/最小窗守卫同 Invoke-WxClick（失败原因写 Write-Host，不污染返回值）；返回 $true/$false。
    $h = Find-GameWindow -Pid2 $Pid2
    if ($h -eq [IntPtr]::Zero) { Write-Host "wheel ERR: window not found (pid=$Pid2)"; return $false }
    [WXCommon]::SetForegroundWindow($h) | Out-Null
    Start-Sleep -Milliseconds 350
    if (-not (Confirm-WxForeground $h)) { Write-Host "wheel ERR: game not foreground，拒绝滚轮"; return $false }
    $geo = Get-ClientGeometry $h
    if (-not (Test-WxMinClientW $geo.W)) { Write-Host "wheel ERR: window too small ($($geo.W)x$($geo.H))，拒绝滚轮"; return $false }
    $p = ConvertTo-ScreenPoint $geo 570 400
    [WXCommon]::SetCursorPos($p.X, $p.Y) | Out-Null
    Start-Sleep -Milliseconds 250
    for ($wi = 1; $wi -le $Notches; $wi++) {
        [WXCommon]::mouse_event(0x0800, 0, 0, [uint32]120, [UIntPtr]::Zero)   # 向上滚一格
        Start-Sleep -Milliseconds 250
    }
    Write-Host "wheel up x$Notches at design 570,400 (screen $($p.X),$($p.Y))"
    return $true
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
# 归位：固定滚轮往上滚 3 下回第一屏（从第二屏也能滚回去；已在第一屏多滚不动，幂等），不管当前停在哪一屏。
# 翻页：目标 5~8 号在第二屏，点 (139,536) 翻页一次（与点下排名字条等效）。
# -NoFlip：调用方已人工把目标卡摆到当前屏，归位滚轮和翻页都跳过，只点卡。
if (-not $NoFlip) {
    if (-not (Invoke-WheelUp -Notches $ScrollNotches)) { "STOP: 归位滚轮失败（前台/窗口守卫拒绝），未点任何卡"; exit 7 }
    "reset to screen1: wheel up x$ScrollNotches$(TS)"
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
