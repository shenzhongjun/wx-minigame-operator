param([int]$Char = 0, [int]$Pid2 = 0, [switch]$StartGame, [switch]$Perf, [switch]$SkipGuard, [switch]$NoFlip)
# 选角专职脚本（2026-10-27 用户定版拆分；2026-10-31 晚重构等待策略）
# 流程：状态守卫 → 起始态自适应进选角页（主城点「选角」/已在选角页直进，其余 STOP）
#       → 按重登机制翻页（不判屏）→ 幂等双击目标卡
#       → -StartGame 时点开始游戏(1018,634) 并轮询 Test-WxTownPage 确认主城；默认停在选角页
# 卡表（唯一权威，坐标语言 1138x708）：
#   1(138,342) 2(421,342) 3(704,340) 4(987,340)   第一屏
#   5(138,370) 6(421,370) 7(704,370)               第二屏（行 y=370，比第一屏低 28px）
#   ⚠️ (139,536)=翻页按钮≠卡5（2026-10-27 定论，旧档案「直点选5/6」已证伪，见 coords.md）
# 判据：选角页=wxocr charsel；主城=探针 TOWN_PAGE（底层 Test-WxTownPage 身份区 OCR）。屏号不由脚本判定：重登后必停第一屏；
#   同会话中途进选角页时屏幕不定，必须人工确认后用 -NoFlip 跳过自动翻页。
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
# 2026-12-26：起点守卫 GOLD 复核后，挂机弹窗要委托 Invoke-WxGoldGuard 处置（策略层单源）。
. (Join-Path $scripts '_wxflow.ps1')
# 运行尺寸强制对齐（2026-12-08 定版）：客户区不是设计尺寸 1138x708 就自动调回，调不回来停手（exit 7）
if (-not (Assert-WxDesignSize -Pid2 $Pid2)) { exit 7 }
$T0 = Get-Date
function TS { if ($Perf) { return " t=$([int]((Get-Date) - $T0).TotalSeconds)s" } return "" }

if ($Char -lt 1 -or $Char -gt 7) { "ERR: Char must be 1-7"; exit 1 }
$card = @{ 1 = "138:342"; 2 = "421:342"; 3 = "704:340"; 4 = "987:340"; 5 = "138:370"; 6 = "421:370"; 7 = "704:370" }

function Invoke-Click([string]$steps) {
    # 同进程调用（原为 wxclick.ps1 子进程）：省掉每次约 1.3s 进程启动。日志走 Write-Host，不污染返回值。
    try { $r = Invoke-WxClick -Steps $steps -Pid2 $Pid2 } catch { Write-Host "click ERR: $_"; return }
    if ($r.Err) { Write-Host "click ERR: $($r.Err)"; return }
    foreach ($l in $r.Log) { if ($l -ne 'DONE') { Write-Host "$l" } }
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
#      再 probe + OCR 复核一遍是重复开销，实测白花 5s）----
if ($SkipGuard) {
    "guard skipped (caller confirmed charsel page)$(TS)"
} else {
    # ---- 起始态守卫（2026-12-26 改造：GOLD 不再一见即停，先做 OCR 二次复核）----
    # 旧逻辑见 GOLD_DIALOG 直接 exit 9，但像素金会被角色翅膀/金色卡片/结算金框欺骗
    # （2026-12-24 主城翅膀事故，操作员被迫手动开选角页 + -SkipGuard 绕过）。
    # 现路径：probe 首判 → GOLD 时 Invoke-WxGoldReview 只读复核：
    #   FALSE_GOLD+TOWN/CHARSEL → 改写状态走原有分支；POPUP_IDLE → GoldGuard 点确定后重探；
    #   其余真弹窗 / 读不懂的金色画面 → 仍按红线 exit 9（涉钱与未知弹窗不自动放行）。
    # 最多 2 轮：仅给「点确定后重探」一次机会，防止异常情况下无限循环。
    $st = "ERR"
    for ($guardPass = 1; $guardPass -le 2; $guardPass++) {
        # 同进程 probe（原为子进程），异常/错误统一回 ERR，语义同旧版
        $pr = $null
        try { $pr = Invoke-WxProbe -Pid2 $Pid2 } catch { }
        $st = if ($null -eq $pr -or $pr.Err) { "ERR" } else { $pr.State }
        "start state=$st$(TS)"
        if ($st -eq "ERR") { "STOP: probe error"; exit 9 }
        if ($st -ne "GOLD_DIALOG") { break }

        $rv = $null
        try { $rv = Invoke-WxGoldReview -Pid2 $Pid2 } catch { $rv = $null }
        if ($null -eq $rv -or "$($rv.Err)" -ne "") { "STOP: gold review 复核失败，截图人工核对$(if ($rv) { " err=$($rv.Err)" })"; exit 9 }
        $rvPage = if ("$($rv.Page)" -ne "") { $rv.Page } else { "-" }
        "gold review: verdict=$($rv.Verdict) cls=$($rv.Cls) page=$rvPage gold=$($pr.Gold) goldbtn=$($rv.GoldBtn)$(TS)"

        if ($rv.Verdict -eq "FALSE_GOLD") {
            if ($rv.Page -eq "TOWN") { $st = "TOWN_PAGE"; "false gold confirmed by town OCR -> continue as TOWN_PAGE"; break }
            if ($rv.Page -eq "CHARSEL") { $st = "CHARSEL_PAGE"; "false gold confirmed by charsel OCR -> continue as charsel page"; break }
            # POPUP_NONE（金钮区无货）但页面兜底没命中：再给 charsel/主城一次现成 OCR 机会，
            # 仍不认就说明可能停在结算/其它页面，不假装主城、不盲点。
            if (Test-OcrTask "charsel") { $st = "CHARSEL_PAGE"; "false gold + charsel OCR hit -> continue as charsel page"; break }
            if ((Test-WxTownPage -Pid2 $Pid2).IsTown) { $st = "TOWN_PAGE"; "false gold + town OCR hit -> continue as TOWN_PAGE"; break }
            "STOP: 金像素假阳性(cls=$($rv.Cls))但主城/选角身份均未确认，可能停在结算或其它页面，截图人工核对"; exit 9
        }

        if ($rv.Verdict -eq "POPUP" -and $rv.Cls -eq "POPUP_IDLE") {
            # 挂机弹窗：与 wxgrind/wxrelogin 走同一个单源守卫（OCR 关键词命中才点固定确定钮）。
            $g = Invoke-WxGoldGuard -Pid2 $Pid2 -Cls $rv.Cls -VerifyLogin
            "gold guard: verdict=$($g.Verdict) cls=$($g.Cls)$(if ($g.Err) { " err=$($g.Err)" })"
            if ($g.Verdict -eq "OK") { continue }
            if ($g.Verdict -eq "LOGIN") { "STOP: 挂机弹窗处置后复验为登录页(exit 7)，请走 wxrelogin 重登"; exit 7 }
            "STOP: 挂机弹窗未处置成功(verdict=$($g.Verdict))，截图人工核对"; exit 9
        }

        # POPUP + 复活/顶号/扩展券/礼包，或 UNKNOWN：本脚本不复制处置链（复活配额归 wxgrind、
        # 礼包关叉与 AssumeGold 在 wxrelogin），统一交 wxrelogin 或人工。
        "STOP: GOLD_DIALOG 复核为真弹窗/未知(verdict=$($rv.Verdict) cls=$($rv.Cls))，按红线先走 wxrelogin.ps1 或人工处理"; exit 9
    }
    if ($st -eq "GOLD_DIALOG") { "STOP: 挂机弹窗处置后两轮仍报 GOLD_DIALOG，截图人工核对"; exit 9 }
    if ($st -in @("SETTLE_PAGE", "AUTO_ON", "AUTO_OFF")) { "STOP: 已在游戏内(state=$st)，选角链不适用"; exit 9 }

    # ---- 进选角页（起始态自适应）----
    # 主城资格只认探针 $st -eq TOWN_PAGE（=Test-WxTownPage 读到主城独有按钮文字）。
    #   旧 -Task town（读左上角「选角」小字的窄区域判据）已于 2026-12-19 删除：
    #   区域窄、读空即假阴性，12-18/12-19 两次实机都出现 state=TOWN_PAGE 却被它误拒 exit 9。
    # CHARSEL_PAGE 来自上方金色复核的 charsel OCR 命中，不必再读一次。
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

# ---- 翻页（不判屏）：重登/重开后必停第一屏（游戏机制，见 game-mechanics.md）。
#      目标 5 号及以后默认点一次翻页；-NoFlip 表示调用方已人工确认并翻好屏，脚本只点卡 ----
if (-not $NoFlip -and $Char -ge 5) {
    Invoke-Click "139:536:600"
    "flip to screen2 (mechanism-based, no ocr)$(TS)"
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
