param(
    [int]$Pid2 = 0,
    [ValidateSet('entrance3', 'flame', 'forest', 'entrance6', 'ice', 'dark')]
    [string]$Card = 'dark',
    [int]$ChaosWaitSec = 15,
    [double]$GapSec = 1.5
)
# wxabyss.ps1 — 进深渊（冥渊）导航链（2026-12-26 新增，待实机验证；坐标全部出自 coords.md，零新增标定）
# 前提：当前在主城（起点由上游/操作员保证，本脚本不做起点 OCR 守卫，与 wxclaim 同口径）。
# IN : 主城画面；客户区由 Assert-WxDesignSize 对齐到设计尺寸 1138x708（不符自动调回，调不回 exit 7）。
# OUT: 主城 → 左上世界地图入口(82,109) → 等 GapSec → 世界地图「冥渊」(276,342)
#      → OCR 轮询 chaostime（左下描述区「超时空」标题，上限 ChaosWaitSec 秒）确认到达超时空页
#      → 「开启冥渊」(1092,652) → 等 GapSec → 指定冥渊卡（-Card 六选一，坐标见下表）→ 等 GapSec
#      → 关卡详情弹窗「开始战斗」(928,595) → 同一点击链末尾 auto 步骤委托 wxautoensure 立即开自动
#      （OCR 轮询扛转场黑屏，OFF 才点、点完复读 ON；失败由 Invoke-WxClick 透传 exit 3）。
#      AUTO_ENSURED 后才 ABYSS_ENTER=DONE；本脚本不打本，刷本循环另接 wxgrind.ps1（第二场起的自动归 wxgrind）。
# 卡片表（开启冥渊后的「冥渊模式选图」六卡，对应 coords.md「冥渊模式选图」两行）：
#   entrance3 = 冥渊入口-3 (285,269)   flame = 炎之魔域-3 (585,264)   forest = 森之魔域-3 (890,261)
#   entrance6 = 冥渊入口-6 (398,458)   ice   = 冰之魔域-3 (681,462)   dark   = 暗之魔域-3 (1000,454)（默认）
# 已知边界（2026-12-26 离线六卡图 + 实时帧实测）：chaostime 在开启冥渊【前】（右下蓝钮「开启冥渊」+
#   冥渊入口-1~6 卡）与开启【后】（右下红「冥渊模式」+ 六张魔域卡）是同一个页壳，左下标题与描述两态
#   完全相同，故 chaostime 只保证「在超时空页壳」，不保证冥渊已开启。「开启冥渊 → 六卡网格切换」与
#   「卡片 → 关卡详情弹窗」两段按用户 2026-12-26 定版用固定 GapSec（默认 1.5s）等待，无 OCR 确认；
#   实机若遇慢转场点空/点错，按熔断纪律停手截图报用户，不自行加延时硬试（根治＝另建右下角开启状态判据）。
# 安全口径：链上每个坐标全程只点一次，无循环重按；无任何付费/购买坐标。「开始战斗」会消耗体力/门票，
#   这是本链的任务目的本身；资源不足弹窗是否拦住由下游 wxgrind 状态机裁定（exit 5 reason=STAMINA/TICKET）。
# 用法：
#   wxabyss.ps1 [-Pid2 n] [-Card dark|entrance3|flame|forest|entrance6|ice] [-ChaosWaitSec 15] [-GapSec 1.5]
#   示例（默认暗之魔域-3）：wxabyss.ps1 -Pid2 28880
#   示例（冥渊入口-3）：    wxabyss.ps1 -Pid2 28880 -Card entrance3
#   进图后接刷本：          wxgrind.ps1 -Pid2 28880 -Rounds 20 -AutoRetry
# 退出码：0=链走完、已点「开始战斗」且链尾 auto 回执 AUTO_ENSURED（自动战斗已开并复验）；
#         1=点击库找不到游戏窗口；
#         2=ChaosWaitSec 内 chaostime 未 HIT（此时只点过世界地图/冥渊，未点开启冥渊及之后任何键，截图留证，可原地重试）；
#         3=链尾 auto 步骤确保自动战斗失败（wxautoensure 超时/点击超次）；
#         7=尺寸/前台守卫拒绝、OCR 出错或 OCR 引擎不可用；
#         其它非零＝点击库透传的 STOP 码（如前台守卫 exit 7），禁止原样重试。
. (Join-Path $PSScriptRoot '_wxcommon.ps1')
. (Join-Path $PSScriptRoot '_wxcore.ps1')

if (-not (Assert-WxDesignSize -Pid2 $Pid2)) { exit 7 }

# ---- 卡片参数表（key 必须与 param ValidateSet 一致；坐标唯一档案 coords.md）----
$cardMap = @{
    entrance3 = @{ X = 285;  Y = 269; Name = '冥渊入口-3' }
    flame     = @{ X = 585;  Y = 264; Name = '炎之魔域-3' }
    forest    = @{ X = 890;  Y = 261; Name = '森之魔域-3' }
    entrance6 = @{ X = 398;  Y = 458; Name = '冥渊入口-6' }
    ice       = @{ X = 681;  Y = 462; Name = '冰之魔域-3' }
    dark      = @{ X = 1000; Y = 454; Name = '暗之魔域-3' }
}
$target = $cardMap[$Card]
$gapMs = [int][math]::Round($GapSec * 1000)

# ---- 段 1：主城 → 世界地图入口 →（等 GapSec）→ 世界地图「冥渊」----
# 第二击 delayAfter=0：点完冥渊后的等待交给紧随其后的 chaostime OCR 轮询（首次 OCR 含引擎调用耗时）。
$navSteps = "82:109:$gapMs;276:342:0"
$click = Invoke-WxClick -Pid2 $Pid2 -Steps $navSteps
foreach ($line in $click.Log) { $line }
if ($click.Err) { "ERR: $($click.Err)"; exit $click.ExitCode }
if ($click.ExitCode -ne 0) { exit $click.ExitCode }

# ---- 到达确认：轮询 chaostime（左下「超时空」），上限 ChaosWaitSec 秒；立即首读，未中每秒重读 ----
$chaosHit = $false
$chaosRaw = ''
$startAt = Get-Date
$deadline = $startAt.AddSeconds($ChaosWaitSec)
while ($true) {
    $o = Invoke-WxOcr -Pid2 $Pid2 -Task 'chaostime'
    if ($o.Err) { "ERR [chaostime]: $($o.Err)"; exit $o.ExitCode }
    if ($o.Kind -eq 'unavailable') { "ERR [chaostime]: OCR engine UNAVAILABLE（中文识别组件不可用，环境问题，停手）"; exit 7 }
    $chaosRaw = [string]$o.Raw
    if ($o.Hit) { $chaosHit = $true; break }
    if ((Get-Date) -ge $deadline) { break }
    Start-Sleep -Milliseconds 1000
}

if (-not $chaosHit) {
    $waited = [int]((Get-Date) - $startAt).TotalSeconds
    $failDir = Join-Path $env:TEMP 'wx-verify'
    if (-not (Test-Path $failDir)) { New-Item -ItemType Directory -Force -Path $failDir | Out-Null }
    $failShot = Join-Path $failDir 'abyss_chaos_timeout.png'
    & "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot\wxshot.ps1" -Out $failShot -Pid2 $Pid2 | Select-Object -Last 1
    "ABYSS_ENTER=FAIL reason=CHAOS_TIMEOUT waited=${waited}s raw=[$chaosRaw]（未读到超时空页，未点开启冥渊及之后步骤）"
    "fail screenshot=$failShot"
    exit 2
}
"CHAOS=HIT raw=[$chaosRaw]"

# ---- 段 2：开启冥渊 →（等 GapSec）→ 目标卡片 →（等 GapSec）→ 关卡详情弹窗「开始战斗」→ auto 立即开自动 ----
# 末尾 auto 是 wxclick Steps 内建步骤：同进程链委托 wxautoensure（见 _wxcore.Invoke-WxClick），
# 点完开始战斗不拆工具往返；进图黑屏期由 wxautoensure 内部 OCR 轮询自愈，auto 失败 ExitCode=3 由下方检查透传。
$enterSteps = "1092:652:$gapMs;$($target.X):$($target.Y):$gapMs;928:595:0;auto"
$click2 = Invoke-WxClick -Pid2 $Pid2 -Steps $enterSteps
foreach ($line in $click2.Log) { $line }
if ($click2.Err) { "ERR: $($click2.Err)"; exit $click2.ExitCode }
if ($click2.ExitCode -ne 0) { exit $click2.ExitCode }

"ABYSS_ENTER=DONE card=$Card name=$($target.Name) target=($($target.X),$($target.Y))（六步点击+链尾 auto 已完成，自动战斗已确保；刷本接 wxgrind.ps1 -Rounds N -AutoRetry）"
exit 0
