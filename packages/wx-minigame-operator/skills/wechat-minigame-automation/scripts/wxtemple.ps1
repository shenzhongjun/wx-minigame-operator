param(
    [int]$Pid2 = 0,
    [ValidateSet('temple', 'empire', 'ruins')]
    [string]$Dungeon = 'temple',
    [int]$PopupWaitSec = 10,
    [double]$GapSec = 1.5
)
# wxtemple.ps1 — 进远古副本导航链：堕落圣殿 / 帝国试验场 / 暗精灵遗迹（2026-12-28 新增，仿 wxabyss.ps1；坐标出自 coords.md，零新增标定）
# 前提：当前在主城（起点由上游/操作员保证，本脚本不做起点 OCR 守卫，与 wxclaim / wxabyss 同口径）。
# IN : 主城画面；客户区由 Assert-WxDesignSize 对齐到设计尺寸 1138x708（不符自动调回，调不回 exit 7）。
# OUT: 主城 → 冒险(936,664) → 冒险菜单「副本」(843,563) → 副本页「远古副本」tab(70,231)
#      → 远古副本页 目标卡（-Dungeon 三选一，坐标见下表）→ 副本详情弹窗「开始战斗」(948,592)
#      → 同一点击链末尾 auto 步骤委托 wxautoensure 立即开自动（OCR 轮询扛转场黑屏，OFF 才点、点完复读 ON；
#        失败由 Invoke-WxClick 透传 exit 3）。
#      点卡后先 OCR 轮询 dungeontitle（弹窗中上方标题行原文，上限 PopupWaitSec 秒），按 -Dungeon 期望的副本名
#      比对命中才点开始战斗；AUTO_ENSURED 后才 DUNGEON_ENTER=DONE。本脚本不打本，刷本循环另接 wxgrind.ps1。
# 副本表（坐标唯一档案 coords.md「通用坐标表」远古副本行；三张卡只有卡片坐标与副本名不同）：
#   temple = 堕落圣殿 (419,348)   empire = 帝国试验场 (421,208)   ruins = 暗精灵遗迹 (880,208)
#   弹窗标题判据（期望副本名 + 容错字数，用户 2026-12-28 定「容错都改成容 2」）：堕落圣殿 4 字容 2（MinHit=2）；帝国试验场 / 暗精灵遗迹 5 字容 2（MinHit=3）
# 已知边界：导航三击（冒险→副本→远古副本）按固定 GapSec（默认 1.5s）间隔，与 wxbaoku 同口径（该链 2026-12-26
#   离线十图 + 三轮实机通过）；真正防呆靠末尾的 dungeontitle OCR——点卡后时限内读不到目标副本名就停手
#   截图报用户（此时未点开始战斗，零消耗）。不自行加延时硬试。
# 安全口径：链上每个坐标全程只点一次，无循环重按；无任何付费/购买坐标。「开始战斗」会消耗 7 体力或当日
#   远古副本免费首把（首把免费只限远古副本），这是本链的任务目的本身；体力/资源不足弹窗是否拦住入场，
#   由下游 wxgrind 状态机按 reason=STAMINA/TICKET 分流裁定。
# 用法：
#   wxtemple.ps1 [-Pid2 n] [-Dungeon temple|empire|ruins] [-PopupWaitSec 10] [-GapSec 1.5]
#   示例（默认堕落圣殿）：wxtemple.ps1 -Pid2 28880
#   示例（帝国试验场）：  wxtemple.ps1 -Pid2 28880 -Dungeon empire
#   示例（暗精灵遗迹）：  wxtemple.ps1 -Pid2 28880 -Dungeon ruins
#   进图后接刷本：        wxgrind.ps1 -Pid2 28880 -Rounds 20 -AutoRetry
# 退出码：0=链走完、已点「开始战斗」且链尾 auto 回执 AUTO_ENSURED（自动战斗已开并复验）；
#         1=点击库找不到游戏窗口；
#         2=PopupWaitSec 内 dungeontitle 没读到目标副本名（只点过导航与目标卡，未点开始战斗、未消耗体力，截图留证，可重试）；
#         3=链尾 auto 步骤确保自动战斗失败（wxautoensure 超时/点击超次）；
#         7=尺寸/前台守卫拒绝、OCR 出错或 OCR 引擎不可用；
#         其它非零＝点击库透传的 STOP 码（如前台守卫 exit 7），禁止原样重试。
. (Join-Path $PSScriptRoot '_wxcommon.ps1')
. (Join-Path $PSScriptRoot '_wxcore.ps1')

if (-not (Assert-WxDesignSize -Pid2 $Pid2)) { exit 7 }

# ---- 副本参数表（key 必须与 param ValidateSet 一致；坐标唯一档案 coords.md）----
$dungeonMap = @{
    temple = @{ X = 419; Y = 348; Name = '堕落圣殿';   MinHit = 2 }
    empire = @{ X = 421; Y = 208; Name = '帝国试验场'; MinHit = 3 }
    ruins  = @{ X = 880; Y = 208; Name = '暗精灵遗迹'; MinHit = 3 }
}
$target = $dungeonMap[$Dungeon]
$gapMs = [int][math]::Round($GapSec * 1000)

# ---- 段 1：主城 → 冒险 → 副本 → 远古副本 → 目标副本卡；末击 delayAfter=0，等待交给紧随其后的 dungeontitle OCR 轮询 ----
$navSteps = "936:664:$gapMs;843:563:$gapMs;70:231:$gapMs;$($target.X):$($target.Y):0"
$click = Invoke-WxClick -Pid2 $Pid2 -Steps $navSteps
foreach ($line in $click.Log) { $line }
if ($click.Err) { "ERR: $($click.Err)"; exit $click.ExitCode }
if ($click.ExitCode -ne 0) { exit $click.ExitCode }

# ---- 到达确认：轮询 dungeontitle（弹窗中上方标题行原文），按目标副本名比对；上限 PopupWaitSec 秒，立即首读，未中每秒重读 ----
$popHit = $false
$popRaw = ''
$startAt = Get-Date
$deadline = $startAt.AddSeconds($PopupWaitSec)
while ($true) {
    $o = Invoke-WxOcr -Pid2 $Pid2 -Task 'dungeontitle'
    if ($o.Err) { "ERR [dungeontitle]: $($o.Err)"; exit $o.ExitCode }
    if ($o.Kind -eq 'unavailable') { "ERR [dungeontitle]: OCR engine UNAVAILABLE（中文识别组件不可用，环境问题，停手）"; exit 7 }
    $popRaw = [string]$o.Raw
    if ($popRaw.Contains($target.Name) -or (Test-WxKwHit $popRaw $target.Name $target.MinHit)) { $popHit = $true; break }
    if ((Get-Date) -ge $deadline) { break }
    Start-Sleep -Milliseconds 1000
}

if (-not $popHit) {
    $waited = [int]((Get-Date) - $startAt).TotalSeconds
    $failDir = Join-Path $env:TEMP 'wx-verify'
    if (-not (Test-Path $failDir)) { New-Item -ItemType Directory -Force -Path $failDir | Out-Null }
    $failShot = Join-Path $failDir 'dungeon_popup_timeout.png'
    & "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot\wxshot.ps1" -Out $failShot -Pid2 $Pid2 | Select-Object -Last 1
    "DUNGEON_ENTER=FAIL reason=POPUP_TIMEOUT dungeon=$Dungeon name=$($target.Name) waited=${waited}s raw=[$popRaw]（未读到目标副本名，未点开始战斗）"
    "fail screenshot=$failShot"
    exit 2
}
"DUNGEON_POPUP=HIT dungeon=$Dungeon name=$($target.Name) raw=[$popRaw]"

# ---- 段 2：副本详情弹窗「开始战斗」→ auto 立即开自动 ----
# 末尾 auto 是 wxclick Steps 内建步骤：同进程链委托 wxautoensure（见 _wxcore.Invoke-WxClick），
# 点完开始战斗不拆工具往返；进图黑屏期由 wxautoensure 内部 OCR 轮询自愈，auto 失败 ExitCode=3 由下方检查透传。
$enterSteps = "948:592:0;auto"
$click2 = Invoke-WxClick -Pid2 $Pid2 -Steps $enterSteps
foreach ($line in $click2.Log) { $line }
if ($click2.Err) { "ERR: $($click2.Err)"; exit $click2.ExitCode }
if ($click2.ExitCode -ne 0) { exit $click2.ExitCode }

"DUNGEON_ENTER=DONE dungeon=$Dungeon name=$($target.Name) target=($($target.X),$($target.Y))（导航四击 + 弹窗标题确认 + 开始战斗 + 链尾 auto 已完成，自动战斗已确保；刷本接 wxgrind.ps1 -Rounds N -AutoRetry）"
exit 0