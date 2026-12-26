param([int]$Rounds = 1, [int]$Pid2 = 0, [int]$RetryX = 936, [int]$RetryY = 269, [int]$SettleWaitSec = 90, [int]$EnterWaitSec = 25, [int]$RetryAttempts = 1, [switch]$AutoRetry, [bool]$Revive = $true, [int]$ReviveMax = 2)
# 判据（2026-12-19 扶正为唯一来源）：等结算/进图/收尾统一走「结算按钮文字 OCR」
#   （_wxcore.Invoke-WxSettleProbe）——settlebtn 任务读到「再来一次/返回城镇」= 结算页，
#   读不到且 autobtn=ON/OFF = 战斗帧；金弹窗/体力弹窗仍由其内部 Quick 像素前置 + 体力 OCR 兜底识别。
#   历史：2026-12-17 曾以 -SettleOcr 开关灰度（治冥渊紫场景像素探针误报/认不出、进图判据
#     `$enterOk=@('AUTO_ON','AUTO_OFF')` 永不成立、每回合 exit 2）；2026-12-19 实机 24 把验证稳定后，
#     该开关与刷图链上的像素分支一并删除、原地退役，不设回退开关（旧命令里的 -SettleOcr 需自行去掉）。
#   退出码语义（0/2/3/5/6/7/9、reason=TICKET/STAMINA 分流）一律不动。
#   边界：_wxcore.Invoke-WxProbe/Invoke-WxProbeHeal 本体保留——SettleProbe 内部 Quick、
#     wxprobe 诊断、离线回归表 A1、wxrelogin/wxcharsel 起点判定仍在用，退役的只是本刷图链拿像素状态当判据。
# 固化刷本循环（2026-10-24 新增，替代 wxfarm 的通用扫描方案，语法0错误未实战）
# 思路：不再扫描按钮位置——结算「再来一次」用固定坐标（圣殿两行布局实测 (936,269)），
#       每步用 wxprobe 验证状态，异常即停。依赖 wxprobe/wxclick 同目录。
# 流程/轮：等结算 → 点再来一次 → 验证离场 → (AUTO_OFF 时 gated 开自动) → 等下一结算
# 退出码（模块契约三档：0=达成 / 2=可原地重试 / 其它=STOP，2026-11-01 校正）：
#   0=本轮目标达成且已自证 | 2=未达成但画面干净可原地重试（结算超时 / 点击未进图）
#   其它一律 STOP 禁止重试，细分码仅供诊断：
#     3=自动战斗确保失败
#     5=资源不足停机 —— **必须同时看 reason= 才知道是哪一种**（2026-11-08 扩语义）：
#         reason=STAMINA 真体力不足（收工）；reason=TICKET 门票/入场材料不足（换图继续，不是收工）；
#         reason=TOOLTIP_UNCLOSED 提示关不掉；reason=UNKNOWN 读不出（保守停，人看一眼）
#     6=金弹窗未消(死亡/顶号/未知)  7=被踢回登录页(交操作员重登)  9=探针/点击故障
#     ⚠ reason=ERR 属"裁定没验成"（关提示的点击被拒、或复探失败），走 9 不走 5，别混成体力停机。
#   1=窗口未找到（-AutoRetry 预检）
#   ⚠ 2026-11-01 修正：原「两次点击未进图」错报 exit 0（老口径 0=完成/重试失败），
#     会导致编排层把失败当成功继续跑下一轮，已改 exit 2。
# 复活（2026-11-01 第二层，用户定版）：-Revive **默认开**，-ReviveMax 默认 2。段1 遇 POPUP_REVIVE 自动点
#   「立即复活」→ 重开自动战斗 → 继续等；次数用尽则该轮按红线 exit 6 交人工。`-Revive $false` 完全关闭。
#   理由：复活消耗羽毛（每天免费领 1 个），属不可逆动作，故必须封顶 + 可关。
$scripts = $PSScriptRoot
# 模块化 P3（2026-11-01）：引入策略层，金弹窗处置单源。
#   原 wxgrind.Invoke-PopupGuard 与 wxrelogin 阶段1/阶段4 三处各写一份，现收敛为 _wxflow.Invoke-WxGoldGuard。
#   _wxcommon 的 Add-Type 有 'WXCommon' -as [type] 保护，重复 dot-source 安全，故 -AutoRetry 分支不再单独加载。
#   代价：一次性加载约 0.5-1s（Add-Type 编译）；收益：Guard 内 OCR 引擎进程内复用（单次 3s → 0.25s）。
. (Join-Path $PSScriptRoot '_wxcommon.ps1')
. (Join-Path $PSScriptRoot '_wxcore.ps1')
. (Join-Path $PSScriptRoot '_wxflow.ps1')
# 运行尺寸强制对齐（2026-12-08 定版）：客户区不是设计尺寸 1138x708 就自动调回，调不回来停手（exit 7）
if (-not (Assert-WxDesignSize -Pid2 $Pid2)) { exit 7 }
# -RetryAttempts（2026-11-01 新增，默认 1）：段2「点再来一次」的内部重试次数。默认只点 1 次，
#   失败 exit 2 交编排层按 §七 重试（重试权归编排层，避免内部×外部次数相乘误触）。
# -AutoRetry（2026-10-25 新增）：每轮点击前自动扫描结算暗红按钮位置（复用 wxfarm 扫描带算法），
#   替代人工按副本/布局传 RetryX/Y；扫描失败回退固定坐标。扫描带 BX=915±38, y225-445（设计坐标）。
if ($AutoRetry) {
    # 预检：提前暴露窗口丢失/尺寸异常（扫描逻辑本身已固化进 _wxcore，不再需要本地状态）
    $script:grindHwnd = Find-GameWindow -Pid2 $Pid2
    if ($script:grindHwnd -eq [IntPtr]::Zero) { "ERR: window not found (pid=$Pid2)"; exit 1 }
    $null = Get-ClientGeometry $script:grindHwnd
}
# ---- 结算按钮扫描（2026-11-01 P4 固化入 _wxcore）----
# 原 Find-RetryY / Resolve-RetryCoords（本文件私有，依赖 $script:grindHwnd）已删除。
# 现用 _wxcore.Find-WxRetryY（纯算法）/ Resolve-WxRetryCoords（取图+回退，支持 -Img 离线验图）。
# 判据、扫描带（BX=915±25 / y225-444 / 连续段>=10px）、回退逻辑全部逐字照搬，零漂移。
# 原 Invoke-Probe（子进程调 wxprobe.ps1 的字符串版）于 P5b 删除——改薄后已无调用者。
# 2026-12-19 起本文件状态判据统一走 _wxcore.Invoke-WxSettleProbe（OCR）；
#   _wxcore.Invoke-WxProbe / Invoke-WxProbeHeal 仅由 SettleProbe 内部 Quick 与诊断/离线回归使用。
# ⚠ P5a 实测结论（重要，别按旧估计做规划）：
#   单次 wxprobe 子进程实际约 **1.2s**（早先估的 0.3-0.5s 明显偏低）——因为每次都要
#   dot-source _wxcommon（含 Add-Type 编译）+ 抓图 + 全区扫描。
#   ⇒ 段1 名义上「1s 轮询」，实际每轮约 2.2s；切同进程后降到约 1.2s，等结算页近乎提速一倍。
#   ⇒ 冒烟（两次探针）从 5.2s 降到 2.7s。
# 状态判据（2026-12-19 起唯一来源，像素分支已删除）：结算按钮文字 + 自动战斗按钮 OCR，
#   统一走 _wxcore.Invoke-WxSettleProbe。返回同一套状态字符串
#   （SETTLE_PAGE/AUTO_ON/AUTO_OFF/GOLD_DIALOG/STAMINA_POP/UNKNOWN/ERR），
#   故下游的 $enterOk 判据、break/exit 分支、日志格式全部不用改。
function Get-JudgeState {
    $r = Invoke-WxSettleProbe -Pid2 $Pid2
    if ($r.Err) { return "ERR" }
    return $r.State
}
# ---- 挂机保活：不做（poke 已证伪并删除）----
# poke 无法重置挂机计时、战斗中点没反应、非战斗场景也不需要，净效果只有子进程开销 + 抢前台。
# 挂机弹窗由段1/段3 的单源守卫 Invoke-WxGoldGuard 处置（分类 POPUP_IDLE → 点确定 → 复验）。
function Invoke-Click([string]$steps) {
    & "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "$scripts\wxclick.ps1" -Pid2 $Pid2 -Steps $steps 2>&1 | ForEach-Object { "$_" }
}
# 自动战斗确保（v1.1.12 起唯一入口=wxautoensure）。段3 入场与段1 复活后共用一处。
# 返回 $true=已确保 ON。
function Invoke-EnsureAuto {
    $out = & "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "$scripts\wxautoensure.ps1" -Pid2 $Pid2 -TimeoutSec 30 2>&1
    $out | ForEach-Object { "$_" }
    return (($out -join "`n") -match 'AUTO_ENSURED')
}
# ---- 金弹窗处置（2026-11-01 P3 单源化）----
# 原 Invoke-PopupGuard（本文件私有，70 行）已删除，改用 _wxflow.Invoke-WxGoldGuard。
# 迁移对照（行为零改动）：
#   POPUP_NONE（probe 假金，事件20）        → Verdict="NONE"  继续等
#   POPUP_IDLE（挂机弹窗）                  → 点 (700,513) → 等 2s → server OCR 复验 → "OK" / "LOGIN"
#   顶号/扩展券/未知                        → Verdict="STOP"  红线停机
# 差异（均为纯收益）：① 同进程调用省 1.3s/次进程启动；② OCR 引擎复用 3s→0.25s；
#   ③ 去掉一次 Invoke-ProbeHeal 无用调用（原代码取了 $after 却从未使用）。
# 复活配额（2026-11-01 修正）：**整个运行共享**，不是每轮重置。
#   初版把 $reviveLeft 写在 for 循环体内 → 每轮各 2 次 → 连刷 10 轮最坏能烧 20 根羽毛，
#   与用户「封顶 2 次」的口径相反。现提到循环外：一次 wxgrind 运行总共最多复活 ReviveMax 次，
#   用完则后续每轮遇复活弹窗一律红线 STOP（exit 6 交人工）。
$reviveLeft = 0
if ($Revive) { $reviveLeft = $ReviveMax }
for ($i = 1; $i -le $Rounds; $i++) {
    "=== round $i/$Rounds ==="
    # 1) 等结算页（2026-11-01 P5b：内联 while → _wxflow.Wait-WxState 状态机）
    #    原手工 while + goldStreak/unkStreak 两个计数器 + 四处 exit 已下沉；
    #    GOLD 三连确认、UNKNOWN 十连全探、体力弹窗、超时的判据与计数行为逐行照搬，零漂移。
    #    2026-11-08 14:00 增补：若等来的是 STAMINA（SettleProbe 内 Quick 像素前置或 settlebtn HIT 后的体力 OCR），
    #      先交给 Resolve-WxStaminaStop 裁定——
    #      是「资源道具说明」就点空白关掉、回到等待（continue），不再当成体力刷完停机。
    # 复活重入（2026-11-01 第二层，用户定版）：状态机遇 `POPUP_REVIVE` 且授权时会点「立即复活」并返回 REVIVED。
    #   复活后画面回到战斗，但**自动战斗是关着的**——不重开就是接着站桩连环死，把羽毛烧光。故此时必须
    #   ensure auto 后重新等待。封顶 `-ReviveMax`（默认 2）：**整个运行共享配额**（见循环外初始化），
    #   用完则不再授权，遇复活弹窗直接红线 STOP。
    #   ⚠ 复活是消耗资源（羽毛，每天免费领 1 个）的不可逆动作，默认开着，`-Revive $false` 可关。
    $w = $null
    #    防死循环：同一处第 1 次弹当手滑关掉，第 2 次还弹就按真不够停机（Resolve 内部 -Attempt 判的）。
    #    所以正常最多关 1 次；`-gt 3` 只是防御性上限，按现有判据走不到，留着以防将来放宽 Attempt 阈值。
    $tooltipCloses = 0
    while ($true) {
        while ($true) {
            $w = Wait-WxState -Pid2 $Pid2 -Target "SETTLE_PAGE" -TimeoutSec $SettleWaitSec -GoldGuard -VerifyLogin -AllowRevive:($reviveLeft -gt 0)
            if ($w.Result -ne "REVIVED") { break }
            $reviveLeft--
            "round ${i}: REVIVED (left=$reviveLeft) -> re-ensure auto"
            if (-not (Invoke-EnsureAuto)) { "STOP: auto ensure failed after revive"; exit 3 }
        }
        if ($w.Result -eq "STAMINA") {
            #  -Attempt 传「这是本轮第几次弹」：第 1 次当手滑关掉，第 2 次还弹就按真不够停机。
            $rs = Resolve-WxStaminaStop -Pid2 $Pid2 -Attempt ($tooltipCloses + 1)
            if ($rs.Action -eq "CONTINUE") {
                $tooltipCloses++
                if ($tooltipCloses -gt 3) { "STOP: resource tooltip keeps popping ($tooltipCloses times) reason=TOOLTIP_LOOP last=[$($rs.Raw)]"; exit 5 }
                "round ${i}: resource tooltip closed (#$tooltipCloses), re-wait settle"
                continue
            }
            if ($rs.Reason -eq "TICKET") { "STOP: ticket popup, not stamina (换图继续，勿收工) reason=TICKET ocr=[$($rs.Raw)]"; exit 5 }
            if ($rs.Reason -eq "STAMINA") { "STOP: stamina popup, confirmed by ocr reason=STAMINA ocr=[$($rs.Raw)]"; exit 5 }
            # ERR = 关提示的点击/复探没验成（不是体力结论）⇒ 按探针故障 exit 9，别混成资源停机。
            if ($rs.Reason -eq "ERR") { "STOP: stamina verdict failed (dismiss/probe error) reason=ERR err=[$($rs.Err)]"; exit 9 }
            # UNKNOWN=读不出、TOOLTIP_UNCLOSED=点了空白没关掉 ⇒ 按资源停机交人看。
            "STOP: stamina popup, ocr unconfirmed reason=$($rs.Reason) ocr=[$($rs.Raw)] err=[$($rs.Err)]"; exit 5
        }
        break
    }
    switch ($w.Result) {
        "OK"      { }
        "TIMEOUT" { "STOP: settle wait timeout ($SettleWaitSec s), last=$($w.State)"; exit 2 }
        "ERR"     { "STOP: probe error (wxprobe failed - 窗口丢失或尺寸不符，见 wxprobe 输出)"; exit 9 }
        "LOGIN"   { "STOP: kicked to login page (exit 7)"; exit 7 }
        "GOLD"    { "STOP: persistent gold dialog (death/idle/login), $($w.Detail)"; exit 6 }
        default   { "STOP: unexpected wait result=$($w.Result)"; exit 9 }
    }
    $st = $w.State
    # 2) 点再来一次
    #    D2/D3（2026-11-01 用户定版）：点击后只等 800ms 让点击生效，就绪判定全交给紧随其后的
    #      EnterWaitSec 轮询；若要多试一次，第二次也**不重复硬等**——第一次失败说明点击没生效，不是等得不够。
    #    D4（选 A）：重试权归编排层。内部默认只点 1 次，失败 exit 2 交外部按 §七 最多重试 3 次，
    #      避免「内部 2 次 × 外部 3 次 = 连续 6 次点击」误触。需要内部多试请显式 -RetryAttempts N。
    $entered = $false
    #    注意：用 for 而非 foreach (1..$RetryAttempts)——PS 的 1..0 会展开成 (1,0) 两元素，
    #    传 0 反而点两次。for 在 <=0 时天然不循环，直接落到 exit 2。
    # 进图判定（2026-11-08 用户定版；2026-12-19 判据来源换成 OCR）：只认战斗画面本身——
    #   SettleProbe 的 autobtn OCR 读出 AUTO_ON/AUTO_OFF（左上「取消自动/自动战斗」按钮）才算进图。
    #   弹窗不算进图：进图瞬间没有礼包弹窗（用户实测），GOLD_DIALOG/STAMINA_POP 不是「已进入」的证据。
    #   UNKNOWN/登录页/加载中/遮挡/弹窗一律继续轮询，EnterWaitSec 内等不到战斗画面就 exit 2。
    #   STAMINA_POP 不再等于停机（2026-11-08 14:00 改）：先由 Resolve-WxStaminaStop 裁定——
    #   资源道具说明（数量>0）就点空白关掉接着等；真不足（数量=0）才 exit 5。
    $enterOk = @('AUTO_ON','AUTO_OFF')
    for ($attempt = 1; $attempt -le $RetryAttempts; $attempt++) {
        $rc = Resolve-WxRetryCoords -Pid2 $Pid2 -EnableScan:$AutoRetry -FallbackX $RetryX -FallbackY $RetryY
        if ($rc.Err) { Write-Host "retry scan: $($rc.Err)" }
        if (-not $rc.Auto -and $AutoRetry) { Write-Host "retry autoscan failed, fallback fixed ($($rc.X),$($rc.Y))" }
        "round ${i}: click retry (attempt $attempt/$RetryAttempts, target=$($rc.X),$($rc.Y)$(if ($rc.Auto) { ' (auto)' } else { '' }))"
        Invoke-Click "$($rc.X):$($rc.Y):800" | Out-Null
        $t = 0; $st = Get-JudgeState; $popTries = 0; $goldTries = 0
        while (($enterOk -notcontains $st) -and ($t -lt $EnterWaitSec)) {
            # 2026-11-08 14:00：同段1——先裁定是不是「资源道具说明」，是就关掉接着等，不是才停。
            if ($st -eq "STAMINA_POP") {
                $goldTries = 0
                $popTries++
                $rsEnter = Resolve-WxStaminaStop -Pid2 $Pid2 -Attempt $popTries
                if ($rsEnter.Action -eq "CONTINUE") {
                    "round ${i}: resource tooltip closed (enter wait #$popTries), keep polling"
                    Start-Sleep -Milliseconds 500; $t += 1; $st = Get-JudgeState; continue
                }
                if ($rsEnter.Reason -eq "TICKET") { "STOP: ticket popup, not stamina (换图继续，勿收工) reason=TICKET ocr=[$($rsEnter.Raw)]"; exit 5 }
                if ($rsEnter.Reason -eq "STAMINA") { "STOP: stamina popup, confirmed by ocr reason=STAMINA ocr=[$($rsEnter.Raw)]"; exit 5 }
                if ($rsEnter.Reason -eq "ERR") { "STOP: stamina verdict failed (dismiss/probe error) reason=ERR err=[$($rsEnter.Err)]"; exit 9 }
                "STOP: stamina popup, ocr unconfirmed reason=$($rsEnter.Reason) ocr=[$($rsEnter.Raw)] err=[$($rsEnter.Err)]"; exit 5
            }
            # 2026-12-26：进图等待段补金色复核（连续 3 次，阈值与 Wait-WxState 一致）。
            #   SettleProbe 的 Quick 前置会把金色技能/翅膀特效报成 GOLD_DIALOG；三连后交单源
            #   Invoke-WxGoldGuard 做 OCR 分类：NONE=假金/点击未生效、OK=挂机弹窗已确定 → 清零继续；
            #   LOGIN=被踢登录页 exit 7；STOP=顶号/未知/未授权复活 → exit 6。本段不授权复活。
            if ($st -eq "GOLD_DIALOG") {
                $goldTries++
                if ($goldTries -ge 3) {
                    $ggEnter = Invoke-WxGoldGuard -Pid2 $Pid2 -VerifyLogin
                    "round ${i}: enter-wait gold guard -> verdict=$($ggEnter.Verdict) cls=$($ggEnter.Cls)$(if ($ggEnter.Err) { " err=$($ggEnter.Err)" })"
                    if ($ggEnter.Verdict -eq "LOGIN") { "STOP: kicked to login page during enter wait (exit 7)"; exit 7 }
                    if ($ggEnter.Verdict -eq "STOP") { "STOP: persistent gold dialog during enter wait, cls=$($ggEnter.Cls)"; exit 6 }
                    $goldTries = 0
                }
                Start-Sleep -Seconds 1; $t += 1; $st = Get-JudgeState; continue
            }
            $goldTries = 0
            Start-Sleep -Seconds 1; $t += 1; $st = Get-JudgeState
        }
        if ($enterOk -contains $st) { $entered = $true; break }
        "round ${i}: not entered after attempt $attempt (state=$st, waited ${t}s)"
    }
    if (-not $entered) { "STOP: retry click not entered ($RetryAttempts attempt(s), round $i) -> exit 2 (交编排层重试)"; exit 2 }
    # 3) 入场确认 + 自动战斗
    "round ${i}: entered, state=$st"
    # 进图后 $st 只可能是 AUTO_ON/AUTO_OFF；弹窗处置统一归等结算状态机（GOLD 三连 + 守卫单源）。
    if ($st -eq "ERR") { "STOP: probe error after enter"; exit 9 }
    # 3.5) 自动战斗确保（v1.1.12 起唯一入口=wxautoensure，OCR 单判据；旧模板 gated 路径退役——
    #      其布局常量/锚点已被 v1.1.10/11 两次变更甩下，wxprobe AUTO 态仅存诊断用途）。
    #      无条件每场必调：ON 优先判定（已开 ~1s 返回 0 点击），不再依赖 probe AUTO_OFF 触发。
    #      2026-11-01：抽成 Invoke-EnsureAuto，与段1 复活后重开共用一处，避免两份逻辑漂移。
    "round ${i}: ensure auto (wxautoensure)"
    if (-not (Invoke-EnsureAuto)) { "STOP: auto ensure failed"; exit 3 }
    # 4) 等战斗结束（下一轮的等结算负责等待）
}
"LOOP: $Rounds rounds completed"
$st = Get-JudgeState
"final state=$st"
