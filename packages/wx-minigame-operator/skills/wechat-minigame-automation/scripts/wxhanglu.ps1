param(
    [int]$Pid2 = 0,
    [int]$PopupWaitSec = 10,
    [double]$GapSec = 1.5
)
# wxhanglu.ps1 — 进航路（邦庄航路 · 小队突击）导航链（2026-12-28 新增，仿 wxabyss.ps1 / wxtemple.ps1；坐标出自 coords.md，零新增标定）
# 前提：当前在主城（起点由上游/操作员保证，本脚本不做起点 OCR 守卫，与 wxclaim / wxabyss / wxtemple 同口径）。
# IN : 主城画面；客户区由 Assert-WxDesignSize 对齐到设计尺寸 1138x708（不符自动调回，调不回 exit 7）。
# OUT: 主城 → 冒险(936,664) → 冒险菜单「副本」(843,563) → 副本页「邦庄航路」(70,506)
#      → 航路页「小队突击」(986,637) → 小队突击弹窗 → OCR 轮询 squadtitle（弹窗中上方标题行原文，上限 PopupWaitSec 秒）
#      比对「小队突击」（容 2 字 → MinHit=2）命中才点「开始游戏」(572,586) → 同一点击链末尾 auto 步骤委托
#      wxautoensure 立即开自动（OCR 轮询扛转场黑屏，OFF 才点、点完复读 ON；失败由 Invoke-WxClick 透传 exit 3）。
#      AUTO_ENSURED 后才 HANGLU_ENTER=DONE。本脚本不打本，刷本循环另接 wxgrind.ps1。
# 已知边界：导航三击（冒险→副本→邦庄航路）与「小队突击」按固定 GapSec（默认 1.5s）间隔，与 wxbaoku / wxtemple 同口径；
#   真正防呆靠末尾的 squadtitle OCR——没读出「小队突击」就停手截图（未点开始游戏、未消耗体力）。不自行加延时硬试。
#   弹窗空位（+号）不加队友，直接点开始游戏（机制见 dungeon-runs.md 邦庄航路段）。
# 安全口径：链上每个坐标全程只点一次，无循环重按；无任何付费/购买坐标。「开始游戏」消耗 10 体力/场（见 game-mechanics.md），
#   这是本链的任务目的本身；体力不足表现与圣殿不同（结算后点再来一次会退回主城并弹体力弹窗，wxgrind exit 5），
#   由下游 wxgrind 状态机按 reason=STAMINA/TICKET 分流裁定。
# 用法：
#   wxhanglu.ps1 [-Pid2 n] [-PopupWaitSec 10] [-GapSec 1.5]
#   示例：wxhanglu.ps1 -Pid2 28880
#   进图后接刷本：wxgrind.ps1 -Pid2 28880 -Rounds 20 -AutoRetry（航路体力不足时 wxgrind 会 exit 5 reason=STAMINA）
# 退出码：0=链走完、已点「开始游戏」且链尾 auto 回执 AUTO_ENSURED（自动战斗已开并复验）；
#         1=点击库找不到游戏窗口；
#         2=PopupWaitSec 内 squadtitle 没读到「小队突击」（只点过导航与小队突击按钮，未点开始游戏、未消耗体力，截图留证，可重试）；
#         3=链尾 auto 步骤确保自动战斗失败（wxautoensure 超时/点击超次）；
#         7=尺寸/前台守卫拒绝、OCR 出错或 OCR 引擎不可用；
#         其它非零＝点击库透传的 STOP 码（如前台守卫 exit 7），禁止原样重试。
. (Join-Path $PSScriptRoot '_wxcommon.ps1')
. (Join-Path $PSScriptRoot '_wxcore.ps1')

if (-not (Assert-WxDesignSize -Pid2 $Pid2)) { exit 7 }

$gapMs = [int][math]::Round($GapSec * 1000)
$squadKw = '小队突击'
$squadMinHit = 2   # 4 字容 2（用户 2026-12-28 定：弹窗中上方「小队突击」四个字，容错 2）

# ---- 段 1：主城 → 冒险 → 副本 → 邦庄航路 → 小队突击；末击 delayAfter=0，等待交给紧随其后的 squadtitle OCR 轮询 ----
$navSteps = "936:664:$gapMs;843:563:$gapMs;70:506:$gapMs;986:637:0"
$click = Invoke-WxClick -Pid2 $Pid2 -Steps $navSteps
foreach ($line in $click.Log) { $line }
if ($click.Err) { "ERR: $($click.Err)"; exit $click.ExitCode }
if ($click.ExitCode -ne 0) { exit $click.ExitCode }

# ---- 到达确认：轮询 squadtitle（弹窗中上方标题行原文），按「小队突击」比对；上限 PopupWaitSec 秒，立即首读，未中每秒重读 ----
$popHit = $false
$popRaw = ''
$startAt = Get-Date
$deadline = $startAt.AddSeconds($PopupWaitSec)
while ($true) {
    $o = Invoke-WxOcr -Pid2 $Pid2 -Task 'squadtitle'
    if ($o.Err) { "ERR [squadtitle]: $($o.Err)"; exit $o.ExitCode }
    if ($o.Kind -eq 'unavailable') { "ERR [squadtitle]: OCR engine UNAVAILABLE（中文识别组件不可用，环境问题，停手）"; exit 7 }
    $popRaw = [string]$o.Raw
    if ($popRaw.Contains($squadKw) -or (Test-WxKwHit $popRaw $squadKw $squadMinHit)) { $popHit = $true; break }
    if ((Get-Date) -ge $deadline) { break }
    Start-Sleep -Milliseconds 1000
}

if (-not $popHit) {
    $waited = [int]((Get-Date) - $startAt).TotalSeconds
    $failDir = Join-Path $env:TEMP 'wx-verify'
    if (-not (Test-Path $failDir)) { New-Item -ItemType Directory -Force -Path $failDir | Out-Null }
    $failShot = Join-Path $failDir 'hanglu_popup_timeout.png'
    & "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot\wxshot.ps1" -Out $failShot -Pid2 $Pid2 | Select-Object -Last 1
    "HANGLU_ENTER=FAIL reason=POPUP_TIMEOUT waited=${waited}s raw=[$popRaw]（未读到「小队突击」，未点开始游戏）"
    "fail screenshot=$failShot"
    exit 2
}
"HANGLU_POPUP=HIT raw=[$popRaw]"

# ---- 段 2：小队突击弹窗「开始游戏」→ auto 立即开自动 ----
# 末尾 auto 是 wxclick Steps 内建步骤：同进程链委托 wxautoensure（见 _wxcore.Invoke-WxClick），
# 点完开始游戏不拆工具往返；进图黑屏期由 wxautoensure 内部 OCR 轮询自愈，auto 失败 ExitCode=3 由下方检查透传。
$enterSteps = "572:586:0;auto"
$click2 = Invoke-WxClick -Pid2 $Pid2 -Steps $enterSteps
foreach ($line in $click2.Log) { $line }
if ($click2.Err) { "ERR: $($click2.Err)"; exit $click2.ExitCode }
if ($click2.ExitCode -ne 0) { exit $click2.ExitCode }

"HANGLU_ENTER=DONE target=(572,586)（导航四击 + 弹窗标题确认 + 开始游戏 + 链尾 auto 已完成，自动战斗已确保；刷本接 wxgrind.ps1 -Rounds N -AutoRetry）"
exit 0