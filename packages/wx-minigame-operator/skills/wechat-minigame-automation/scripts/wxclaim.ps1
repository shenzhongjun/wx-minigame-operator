param([int]$Pid2 = 0, [int]$PopupWaitSec = 5, [double]$GapSec = 1.5)
# wxclaim.ps1 — 商城每日免费「不死鸟羽毛 + 每日体力」领取链（2026-12-26 重做并补第二段，替代 2026-10-24 七连盲链）
# 前提：当前在主城（起点主城由上游保证，本脚本不做起点自证）。
# IN : 主城画面；客户区由 Assert-WxDesignSize 对齐到设计尺寸 1138x708（不符自动调回，调不回 exit 7）。
# OUT: 连领两张每日免费卡——先领不死鸟羽毛、再领每日体力；每次领取各弹一个「恭喜获得」窗，
#      均由 _wxflow.Invoke-WxBlankClose 统一识别/点击/复验（blankclose OCR 命中后点提示带中心，
#      坐标运行时从 WxOcrTasks 取，当前 (575,633)，禁止另写固定坐标）；
#      最后点一次通用返回键，并用 Test-WxTownPage 复验已回主城，未确认则截图 exit 9。
# 关键机制（2026-12-26 用户实机确认）：礼包页第一排最左的卡位是动态的——
#      点 (324,305) 领走「不死鸟羽毛」后，卡片立即重排，「每日体力」免费卡补到同一个卡位、同一个坐标，
#      所以间隔 1.5s 后在同一坐标 (324,305) 再点一次，领的就是体力（不是重复领羽毛）。
# 链路（设计坐标，运行时由 Invoke-WxClick 按实时客户区换算；坐标出处 coords.md「商城」表）：
#   商城入口(876,103) 点后等 2000ms
#   → 左侧「礼包」分类(80,278) 点后等 2000ms
#   → 第 1 点 (324,305)＝不死鸟羽毛·免费卡，点后等 2000ms（2026-12-26 由 y375 上移，原点位偏下，用户目视定版）
#   → 【第 1 段关窗】Invoke-WxBlankClose 轮询 blankclose（上限 -PopupWaitSec 秒，默认 5）→ 点中心 → 复验（羽毛窗）
#   → 间隔 -GapSec 秒（默认 1.5），等卡片重排、体力卡补位
#   → 第 2 点 同一坐标 (324,305)＝重排后补位的每日体力·免费卡，点后等 2000ms
#   → 【第 2 段关窗】同一共享函数（体力窗）
#   → 间隔 -GapSec 秒（默认 1.5）
#   → 左上角通用返回键(39,86) 点一次（claim 固定一次，用户 2026-12-26 确认）
#   → Test-WxTownPage 末态复验（首次 + 未中 1200ms 后重读一次，不追加点击）
# 安全口径：
#   - 本链只领羽毛、体力两张绿色「免费」卡并点通用返回，步骤里没有任何付费/购买坐标。
#   - 每段关窗都以 OCR 读到「点击空白处关闭」为前提；读不到就什么都不点（exit 2），绝不盲点空白。
#   - 任一段落 MISS / STILL / 环境错误都立即停手并带段号（stage1=羽毛窗 / stage2=体力窗），
#     不带着未确认的弹窗继续点下一动作。
# 退出码：0=两次领取的弹窗均关闭、返回已点且主城复验通过；1=窗口未找到；
#         2=某段读不到关闭提示（无弹窗，未额外点击）；7=尺寸/前台守卫拒绝、主城 OCR 出错或 OCR 引擎不可用；
#         9=点了关闭点但提示仍在，或一次返回后仍未确认主城（截 claim_town_fail.png，需人工核对）。
. (Join-Path $PSScriptRoot '_wxcommon.ps1')
. (Join-Path $PSScriptRoot '_wxcore.ps1')
. (Join-Path $PSScriptRoot '_wxflow.ps1')

if (-not (Assert-WxDesignSize -Pid2 $Pid2)) { exit 7 }

# 一段关窗结果的统一打印（状态机本体在 _wxflow.Invoke-WxBlankClose；这里只保留 stage 段号展示）。
function Show-WxClaimPopupResult {
    param($Result)
    $tag = $Result.Tag
    if ($Result.Status -eq 'CLOSED') {
        "BLANKCLOSE=HIT [$tag] raw=[$($Result.Raw)] click=$($Result.ClickX),$($Result.ClickY)"
    }
    foreach ($line in $Result.Log) { $line }
    switch ($Result.Status) {
        'CLOSED' { "BLANKCLOSE=CLOSED [$tag]" }
        'MISS' { "BLANKCLOSE=MISS [$tag] raw=[$($Result.Raw)]（时限内未读到关闭提示，未点击）" }
        'STILL' { "BLANKCLOSE=STILL_VISIBLE [$tag]（点了但提示仍在，未关闭，人工核对）" }
        'VERIFY_ERR' { "BLANKCLOSE=VERIFY_ERR [$tag]（点后复验 OCR 失败，无法确认是否关闭）：$($Result.Err)" }
        'UNAVAILABLE' { "BLANKCLOSE=UNAVAILABLE [$tag]（OCR 引擎不可用，属环境问题，停手）" }
        'ERR' { "ERR [$tag]: $($Result.Err)" }
    }
}

# ---- 动作三连：商城 → 礼包 → 第 1 点（不死鸟羽毛·免费）----
$claimSteps = '876:103:2000;80:278:2000;324:305:2000'
$click = Invoke-WxClick -Pid2 $Pid2 -Steps $claimSteps
foreach ($line in $click.Log) { $line }
if ($click.Err) { "ERR: $($click.Err)"; exit $click.ExitCode }
if ($click.ExitCode -ne 0) { exit $click.ExitCode }

# ---- 第 1 段：确认并关闭羽毛领奖窗 ----
$result1 = Invoke-WxBlankClose -Pid2 $Pid2 -WaitSec $PopupWaitSec -Tag 'stage1'
Show-WxClaimPopupResult -Result $result1
if ($result1.Status -ne 'CLOSED') { exit $result1.ExitCode }

# ---- 等卡片重排（体力卡补到同一卡位），在同一坐标第 2 点领体力 ----
Start-Sleep -Seconds $GapSec
$click2 = Invoke-WxClick -Pid2 $Pid2 -Steps '324:305:2000'
foreach ($line in $click2.Log) { $line }
if ($click2.Err) { "ERR: $($click2.Err)"; exit $click2.ExitCode }
if ($click2.ExitCode -ne 0) { exit $click2.ExitCode }

# ---- 第 2 段：确认并关闭体力领奖窗 ----
$result2 = Invoke-WxBlankClose -Pid2 $Pid2 -WaitSec $PopupWaitSec -Tag 'stage2'
Show-WxClaimPopupResult -Result $result2
if ($result2.Status -ne 'CLOSED') { exit $result2.ExitCode }

# ---- 间隔后点一次左上角通用返回键 ----
Start-Sleep -Seconds $GapSec
$back = Invoke-WxClick -Pid2 $Pid2 -Steps '39:86:1500'
foreach ($line in $back.Log) { $line }
if ($back.Err) { "ERR: $($back.Err)"; exit $back.ExitCode }
if ($back.ExitCode -ne 0) { exit $back.ExitCode }

# ---- 末态自证：一次返回后必须读到主城身份词；首次读空只重读一次，不自行追加点击 ----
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
    'CLAIM_FEATHER=DONE（羽毛→关窗1→同点补位领体力→关窗2→返回→主城已确认）'
    exit 0
}

$claimFailShot = "$env:TEMP\wx-verify\claim_town_fail.png"
& "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot\wxshot.ps1" -Out $claimFailShot -Pid2 $Pid2 | Select-Object -Last 1
"CLAIM_FEATHER=FAIL reason=NOT_TOWN top=[$($town.Top)] topHits=$($town.TopHits) bot=[$($town.Bot)] botHits=$($town.BotHits)"
"fail screenshot=$claimFailShot"
exit 9
