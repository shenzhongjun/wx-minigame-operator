param(
    [ValidateSet('Diamond','Normal','Super')][string]$Kind = 'Diamond',
    [int]$Pid2 = 0,
    [switch]$SkipSign
)
# wxguildsign.ps1 — 公会签到链（2026-11-10 新增；2026-12-26 按用户口径做减法）
# 前提：调用方保证当前在主城（起点主城由上游保证，本脚本不再做起点自证）。链路：
#   公会(1012,664) → [名称区确认「公会」] → 公会签到(993,193) → 档位 → 面板X(131,152) → 返回(39,86) 一次 → 主城复验
#
# 🚨 涉钱：Diamond 档每次真实消耗 1000 钻石（game-mechanics.md「公会签到每天固定花 1000」）；
#   每日只有第一把有效，签到后三档按钮变灰、再点无效（幂等，不重复扣钻），故不做「已签到」二次确认
#   （用户定：点得到就算签成功；2026-12-26 删除档位灰化像素软断言——点了就是成功，不做结果断言）。
#   Normal(1万金币) / Super(10 红票) 两档坐标由三卡等距外推，**未实测**，首次使用须截图核对。
#
# 判据（2026-12-26 起只剩两道导航硬判定，不通过即截图 + exit 9，绝不盲点）：
#   B 公会页  ：wxocr -Task pagetitle 读到标题含「公会」——**唯一权威判据**
#               （探针在公会页会误报 TOWN_PAGE，不能用作判据；见 coords.md「页面名称区」）
#   E 末态    ：固定一次返回后走 Test-WxTownPage（顶部四按钮 ≥2 或 底部四按钮 ≥2）；未中只静默重读一次，不追加点击
#   不做的事  ：起点主城守卫（上游保证在主城调用）、档位灰化结果断言（点了即完成）、离线诊断模式、循环追加返回
#
# 主城身份只用肯定式判据 Test-WxTownPage：必须**看到主城独有文字**（顶部 福利/活动/商城/交易行
#   或 底部 角色/强化/冒险/背包，各 ≥2 命中），读空一律「不是主城」（bug #40 教训：否定式判据会把读空当成立）。
#
# 为什么不再重试点击公会坐标：**在公会页上 (1012,664) 正好是「发布招募」**，重复点会拉起聊天+官方交流群
#   二维码层并压暗整页（2026-11-10 实测，曾被误记为「公会页自带形态」）。所以 B 段只轮询读标题，不重点。
#
# 所有点击统一走 _wxcore.Invoke-WxClick（自带找窗/前台守卫/最小窗宽/几何换算/点击日志），不再手搓 mouse_event。
#
# 用法：
#   实机跑链：wxguildsign.ps1 [-Kind Diamond] [-Pid2 n] [-SkipSign]
# 退出码：0=链路完成且末态读到主城；1=窗口未找到（点击库返回）；7=尺寸/前台守卫拒绝或主城 OCR 出错；
#         9=B 公会页断言失败（未碰档位）或 E 一次返回后仍未确认主城（截图留证，需人工核对）
. (Join-Path $PSScriptRoot '_wxcommon.ps1')
. (Join-Path $PSScriptRoot '_wxcore.ps1')

# 运行尺寸强制对齐（2026-12-08 定版）：客户区不是设计尺寸 1138x708 就自动调回，调不回来停手（exit 7）
if (-not (Assert-WxDesignSize -Pid2 $Pid2)) { exit 7 }

# ---- 设计坐标（1138x708，运行时由 Invoke-WxClick 换算）----
$GI_GUILD = @(1012, 664)        # 主城底部工具栏「公会」
$GI_SIGN_ENTRY = @(993, 193)    # 公会页右侧「公会签到」
$GI_PANEL_X = @(131, 152)       # 签到面板左上角 X
$GI_BACK = @(39, 86)            # 通用返回键（公会链固定只点一次，用户 2026-12-26 确认）
$GI_KIND = @{
    Diamond = @(585, 582)       # 实测✓ 2026-11-10（点后 今日签到 12→13 人、钻石 176.2万→176.1万）
    Normal  = @(363, 582)       # 未实测（三卡等距外推）
    Super   = @(807, 582)       # 未实测（三卡等距外推）
}
$GI_TITLE_KW = '公会'                   # 公会页标题关键字（pagetitle 任务已内置区域；容 1 字 → minhit=1，含「公」或「会」其一即过）

$shotPath = "$env:TEMP\wx-verify\guildsign_fail.png"

function Get-GsTitle() {
    $oTitle = Invoke-WxOcr -Pid2 $Pid2 -Task pagetitle
    return @{ Raw = "$($oTitle.Raw)"; IsGuild = (Test-WxKwHit "$($oTitle.Raw)" $GI_TITLE_KW 1) }
}

function Stop-GsFail([string]$step, [string]$detail) {
    "GUILD_SIGN_FAIL: $step ($detail)"
    & "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot\wxshot.ps1" -Out $shotPath -Pid2 $Pid2 | Select-Object -Last 1
    "fail screenshot=$shotPath"
    exit 9
}

# 点击统一入口：打印点击库日志，点击被守卫/窗口问题拒绝时按底层退出码停（不带着失败继续走）
function Invoke-GsStep([string]$Step, [string]$Label) {
    $c = Invoke-WxClick -Pid2 $Pid2 -Steps $Step
    foreach ($line in $c.Log) { $line }
    if ($c.Err) { "ERR [$Label]: $($c.Err)"; exit $c.ExitCode }
    if ($c.ExitCode -ne 0) { exit $c.ExitCode }
}

# --- B段：点公会 → 名称区确认「公会」（只读标题，绝不重点该坐标）---
Invoke-GsStep "$($GI_GUILD[0]):$($GI_GUILD[1]):2600" 'B 点公会'
$tB = Get-GsTitle
if (-not $tB.IsGuild) {
    Start-Sleep -Milliseconds 1200                       # 转场未完全结束时补读一次，仍不重点
    $tB = Get-GsTitle
}
"GUILD_PAGE title=[$($tB.Raw)] ok=$($tB.IsGuild)"
if (-not $tB.IsGuild) { Stop-GsFail 'B 公会页' "名称区未读到「公会」(raw=$($tB.Raw))，未做任何签到点击" }

# --- C段：点公会签到（面板与按钮都大，不做面板断言）---
Invoke-GsStep "$($GI_SIGN_ENTRY[0]):$($GI_SIGN_ENTRY[1]):2600" 'C 公会签到'

# --- D段：点档位（面板已开；灰按钮点击无效=幂等；不做灰化结果断言）---
if ($SkipSign) {
    "SIGN skipped"
} else {
    $kPos = $GI_KIND[$Kind]
    Invoke-GsStep "$($kPos[0]):$($kPos[1]):2000" 'D 档位'
    "SIGN click kind=$Kind at $($kPos[0]),$($kPos[1])"
}

# --- E段：关面板（X）→ 固定一次返回 → 末态主城复验（不循环追加返回）---
Invoke-GsStep "$($GI_PANEL_X[0]):$($GI_PANEL_X[1]):1400" 'E 关面板X'
Invoke-GsStep "$($GI_BACK[0]):$($GI_BACK[1]):2200" 'E 返回'

$vE = Test-WxTownPage -Pid2 $Pid2
"RETURN first top=[$($vE.Top)] topHits=$($vE.TopHits) bot=[$($vE.Bot)] botHits=$($vE.BotHits) town=$($vE.IsTown)"
if ($vE.Err) {
    "ERR [town]: $($vE.Err)"
    exit 7
}
if (-not $vE.IsTown) {
    Start-Sleep -Milliseconds 1200
    $vE = Test-WxTownPage -Pid2 $Pid2
    "RETURN retry top=[$($vE.Top)] topHits=$($vE.TopHits) bot=[$($vE.Bot)] botHits=$($vE.BotHits) town=$($vE.IsTown)"
    if ($vE.Err) {
        "ERR [town]: $($vE.Err)"
        exit 7
    }
}
if (-not $vE.IsTown) {
    Stop-GsFail 'E 回城' "一次返回后仍未确认主城（顶部命中 $($vE.TopHits)/4、底部命中 $($vE.BotHits)/4）"
}

"GUILD_SIGN_OK kind=$Kind skipSign=$($SkipSign.IsPresent)"
exit 0
