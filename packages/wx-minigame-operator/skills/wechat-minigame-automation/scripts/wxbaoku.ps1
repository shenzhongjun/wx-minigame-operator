param([int]$Pid2 = 0, [int]$PopupWaitSec = 5, [double]$GapSec = 1.5)
# wxbaoku.ps1 — 金银宝库每日扫荡链（2026-12-26 新增；blankclose 判据离线十图验证 + 当日三轮实机 exit 0）
# 前提：当前在主城。
# IN : 主城画面；客户区由 Assert-WxDesignSize 对齐到设计尺寸 1138x708（不符自动调回，调不回 exit 7）。
# OUT: 冒险(936,664) → 冒险菜单「副本」(843,563) → 日常副本页「金银宝库」卡(417,211)
#      → 宝库详情「扫荡最高通关」(768,592) 点一次（每日每角色 1 次；相邻 (948,592) 是「开始战斗」，严禁误点）
#      → 扫荡奖励「恭喜获得」窗由 blankclose OCR 命中后点通用关闭点（OCR 区域中心，运行时从 WxOcrTasks 取，
#        与 wxblankclose / wxclaim 同一口径，禁止另写固定坐标）并复验消失
#      → 通用返回键 (39,86) 点两次：第 1 击的目的是关闭宝库详情界面（不是返回动作），
#        第 2 击才是真正离开副本日常页回主城（用户 2026-12-26 定口径）
#      → Test-WxTownPage OCR 复验已回主城（只在第 2 击后做），确认后才打印 BAOKU_SWEEP=DONE。
# 间隔口径：链上每个点击后等待统一 1500ms；关窗成功后到第 1 击间隔 -GapSec（默认 1.5s）；两击之间 1500ms。
#      第 2 击后首次主城判定未命中且无 OCR 错误时，只等待 1200ms 原样重读一次，不额外点击。
#      共享关窗函数内部 OCR 轮询 800ms、点关闭点后等 700ms、复验前等 600ms（OCR 节奏，不是游戏动作间隔）。
# 安全口径：
#   - 全链唯一消耗动作是「扫荡最高通关」（coords.md 备注实点 10 次零误点）；步骤里没有任何付费/购买坐标。
#   - 关窗以 OCR 读到「点击空白处关闭」为前提；读不到就什么都不点（exit 2），绝不盲点空白。
#   - 关窗 MISS / STILL / 环境错误立即停手并带 [reward] 标记，不带着未确认的奖励窗继续点返回。
# 离线验证（2026-12-26，样本＝测试图片集\运行截图 d20 系列 10 张）：
#   3 张宝库扫荡奖励窗（邀请函 50/40/25 三档）与 2 张商城领奖窗 blankclose 全部 HIT，raw 逐字=「点击空白处关闭」；
#   宝库详情扫荡前/后、副本日常页、商城每日礼包页、商城推荐页 5 张负样本全部 MISS（不会在非奖励窗误点）。
# 用法：
#   实机跑链：wxbaoku.ps1 [-Pid2 n] [-PopupWaitSec 5] [-GapSec 1.5]
# 退出码：0=奖励窗已关闭、两次返回已点且 Test-WxTownPage 确认主城；1=点击库找不到游戏窗口；
#         2=时限内未读到关闭提示（无奖励窗，未额外点击）；7=尺寸/前台守卫拒绝、主城 OCR 出错或 OCR 引擎不可用；
#         9=点了关闭点但提示仍在，或两次返回后仍未确认主城（截图留证，需人工核对落点）。
#         注：Assert-WxDesignSize 找不到窗口时只告警并继续，真正的窗口缺失由后续 Invoke-WxClick / OCR 返回。
. (Join-Path $PSScriptRoot '_wxcommon.ps1')
. (Join-Path $PSScriptRoot '_wxcore.ps1')
. (Join-Path $PSScriptRoot '_wxflow.ps1')

if (-not (Assert-WxDesignSize -Pid2 $Pid2)) { exit 7 }

# 关窗状态机唯一实现在 _wxflow.Invoke-WxBlankClose；本脚本只保留 reward 段标记和打印。

# 统一格式化关窗段结果（点击库日志 + BLANKCLOSE 状态行，reward＝宝库扫荡奖励窗）
function Show-WxBkRewardResult {
    param($Result)
    if ($Result.Status -eq 'CLOSED') {
        "BLANKCLOSE=HIT [reward] raw=[$($Result.Raw)] click=$($Result.ClickX),$($Result.ClickY)"
    }
    foreach ($line in $Result.Log) { $line }
    switch ($Result.Status) {
        'CLOSED' { "BLANKCLOSE=CLOSED [reward]" }
        'MISS' { "BLANKCLOSE=MISS [reward] raw=[$($Result.Raw)]（时限内未读到关闭提示，未点击）" }
        'STILL' { "BLANKCLOSE=STILL_VISIBLE [reward]（点了但提示仍在，未关闭，人工核对）" }
        'VERIFY_ERR' { "BLANKCLOSE=VERIFY_ERR [reward]（点后复验 OCR 失败，无法确认是否关闭）：$($Result.Err)" }
        'UNAVAILABLE' { "BLANKCLOSE=UNAVAILABLE [reward]（OCR 引擎不可用，属环境问题，停手）" }
        'ERR' { "ERR [reward]: $($Result.Err)" }
    }
}

# ---- 导航 + 扫荡：主城 → 冒险 → 副本 → 金银宝库卡 → 扫荡最高通关（每拍点击后等 1500ms）----
$sweepSteps = '936:664:1500;843:563:1500;417:211:1500;768:592:1500'
$click = Invoke-WxClick -Pid2 $Pid2 -Steps $sweepSteps
foreach ($line in $click.Log) { $line }
if ($click.Err) { "ERR: $($click.Err)"; exit $click.ExitCode }
if ($click.ExitCode -ne 0) { exit $click.ExitCode }

# ---- OCR 确认并关闭扫荡奖励窗（共享状态机，单段 reward）----
$result = Invoke-WxBlankClose -Pid2 $Pid2 -WaitSec $PopupWaitSec -Tag 'reward'
Show-WxBkRewardResult -Result $result
if ($result.Status -ne 'CLOSED') { exit $result.ExitCode }

# ---- 间隔 1.5s 后点通用返回键两次：第 1 击关宝库详情界面、第 2 击才离开副本日常页回主城；两击各等 1500ms ----
Start-Sleep -Seconds $GapSec
$back = Invoke-WxClick -Pid2 $Pid2 -Steps '39:86:1500;39:86:1500'
foreach ($line in $back.Log) { $line }
if ($back.Err) { "ERR: $($back.Err)"; exit $back.ExitCode }
if ($back.ExitCode -ne 0) { exit $back.ExitCode }

# ---- 末态自证：第 2 击（真正返回）后必须读到主城身份词；首次读空只重读一次，不自行追加点击 ----
$town = Test-WxTownPage -Pid2 $Pid2
"TOWN_CHECK first top=[$($town.Top)] topHits=$($town.TopHits) bot=[$($town.Bot)] botHits=$($town.BotHits) town=$($town.IsTown)"
if ($town.Err) {
    "ERR [town]: $($town.Err)"
    exit 7
}

if (-not $town.IsTown) {
    Start-Sleep -Milliseconds 1200
    $town = Test-WxTownPage -Pid2 $Pid2
    "TOWN_CHECK retry top=[$($town.Top)] topHits=$($town.TopHits) bot=[$($town.Bot)] botHits=$($town.BotHits) town=$($town.IsTown)"
    if ($town.Err) {
        "ERR [town]: $($town.Err)"
        exit 7
    }
}

if ($town.IsTown) {
    'BAOKU_SWEEP=DONE（冒险→副本→金银宝库卡→扫荡→OCR 关奖励窗→返回×2→主城已确认）'
    exit 0
}

$townFailShot = "$env:TEMP\wx-verify\baoku_town_fail.png"
& "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot\wxshot.ps1" -Out $townFailShot -Pid2 $Pid2 | Select-Object -Last 1
"BAOKU_SWEEP=FAIL reason=NOT_TOWN top=[$($town.Top)] topHits=$($town.TopHits) bot=[$($town.Bot)] botHits=$($town.BotHits)"
"fail screenshot=$townFailShot"
exit 9
