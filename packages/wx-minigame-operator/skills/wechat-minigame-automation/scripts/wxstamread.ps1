param(
    [int]$Pid2 = 0,
    [double]$GapSec = 1.5,
    [int]$ReadIntervalMs = 500
)
# wxstamread.ps1 — 副本页体力三连读链：主城 → 冒险 → 副本 → 读 3 次体力且结果一致 → 左上角返回键回主城（2027-01-02 新增，仿 wxtemple / wxhanglu / wxclaim）
# 前提：入口不限定死——本脚本开头自己做起点守卫（Test-WxTownPage），确认在主城才往下点。
# IN : 主城画面（非主城直接拒跑，不点任何键）；客户区由 Assert-WxDesignSize 对齐到设计尺寸 1138x708（不符自动调回，调不回 exit 7）。
# OUT: 主城 → 冒险(936,664) → 冒险菜单「副本」(843,563) → 副本选择页右上资源条连读 3 次（任务 dungeonpagestam，OCR 区域见 _wxcore）
#      → 3 次抽数「当前/上限」全部一致 → 通用返回键 (39,86) 点 1 次 → Test-WxTownPage 复验回主城 → STAMINA_READ=DONE。
#      坐标全部出自 coords.md（冒险、副本、通用返回键），OCR 区域与点击坐标不在本文件重复定义。
# 已知边界：导航两击与返回各只点一次，固定 GapSec 间隔。副本页不加 pagetitle 额外守卫——连续 3 次从右上资源条
#   抽出完全一致的「当前/上限」本身就是到达证据。若 3 次中有读不出或不一致：不点返回、停在当前页截图留证并 exit 2。
# 安全口径：链上只点冒险、副本、通用返回键，无开始战斗、无购买/付费坐标、零体力/货币消耗；每个坐标全程只点一次。
#   返回后未确认主城不追加点击（避免在未知页面多点返回），截图留证并 exit 9。
# 用法：
#   wxstamread.ps1 [-Pid2 n] [-GapSec 1.5] [-ReadIntervalMs 500]
#   示例：wxstamread.ps1 -Pid2 12860
# 退出码：0=3 次体力一致、已点返回且 Test-WxTownPage 确认主城；
#         1=点击库找不到游戏窗口；
#         2=起点不在主城（reason=NOT_START_TOWN，零点击拒跑），或 3 次中有读不出（reason=MISS）/数值不一致
#           （reason=MISMATCH，未点返回），均截图留证，回到主城或原地可重试；
#         7=尺寸/前台守卫拒绝、OCR 出错或 OCR 引擎不可用（含 OCR 返回 UNAVAILABLE）；
#         9=已点返回但 Test-WxTownPage 复验仍不是主城（截图留证，需人工核对落点）；
#         其它非零＝点击库透传的 STOP 码（如前台守卫 exit 7），禁止原样重试。
. (Join-Path $PSScriptRoot '_wxcommon.ps1')
. (Join-Path $PSScriptRoot '_wxcore.ps1')

if (-not (Assert-WxDesignSize -Pid2 $Pid2)) { exit 7 }

$gapMs = [int][math]::Round($GapSec * 1000)

# ---- 段 0：起点守卫——必须先确认当前在主城（用户 2027-01-02 定：入口可能不是主城，前置确认）----
$startTown = Test-WxTownPage -Pid2 $Pid2
"START_TOWN_CHECK top=[$($startTown.Top)] topHits=$($startTown.TopHits) bot=[$($startTown.Bot)] botHits=$($startTown.BotHits) town=$($startTown.IsTown)"
if ($startTown.Err) {
    "ERR [start_town]: $($startTown.Err)"
    exit 7
}
if (-not $startTown.IsTown) {
    $startFailDir = Join-Path $env:TEMP 'wx-verify'
    if (-not (Test-Path $startFailDir)) { New-Item -ItemType Directory -Force -Path $startFailDir | Out-Null }
    $startFailShot = Join-Path $startFailDir 'stam_start_not_town.png'
    & "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot\wxshot.ps1" -Out $startFailShot -Pid2 $Pid2 | Select-Object -Last 1
    "STAMINA_READ=FAIL reason=NOT_START_TOWN top=[$($startTown.Top)] bot=[$($startTown.Bot)]（起点非主城，未做任何点击）"
    "fail screenshot=$startFailShot"
    exit 2
}

# ---- 段 1：主城 → 冒险 → 副本；末击 delayAfter=gapMs，给资源条留出加载时间 ----
$navSteps = "936:664:$gapMs;843:563:$gapMs"
$click = Invoke-WxClick -Pid2 $Pid2 -Steps $navSteps
foreach ($line in $click.Log) { $line }
if ($click.Err) { "ERR: $($click.Err)"; exit $click.ExitCode }
if ($click.ExitCode -ne 0) { exit $click.ExitCode }

# ---- 段 2：连读 3 次 dungeonpagestam（每轮新抓屏），抽数值并比对 3 次一致 ----
$reads = @()
$raws = @()
$readFailReason = ''
$cur = 0
$max = 0
for ($i = 1; $i -le 3; $i++) {
    if ($i -gt 1 -and $ReadIntervalMs -gt 0) { Start-Sleep -Milliseconds $ReadIntervalMs }
    $o = Invoke-WxOcr -Pid2 $Pid2 -Task 'dungeonpagestam'
    if ($o.Err) { "ERR [dungeonpagestam]: $($o.Err)"; exit $o.ExitCode }
    if ($o.Kind -eq 'unavailable') { "ERR [dungeonpagestam]: OCR engine UNAVAILABLE（中文识别组件不可用，环境问题，停手）"; exit 7 }
    $raw = "$($o.Raw)"
    $compact = $raw -replace '\s', ''
    # 抽数正则：兼容全角「／」与前缀噪声（行尾反引号落在匹配外）；不做 CUR≤MAX 校验（溢出合法）。
    $m = [regex]::Match($compact, '(\d{1,3})[/／](\d{2,3})')
    if (-not $m.Success) {
        $raws += $raw
        "STAMINA_READ_ONE idx=$i ok=False raw=[$raw]"
        $readFailReason = 'MISS'
        break
    }
    $cur = [int]$m.Groups[1].Value
    $max = [int]$m.Groups[2].Value
    $reads += "$cur/$max"
    $raws += $raw
    "STAMINA_READ_ONE idx=$i ok=True value=$cur/$max raw=[$raw]"
}

$consistent = ($readFailReason -eq '') -and ($reads.Count -eq 3) -and ($reads[0] -eq $reads[1]) -and ($reads[1] -eq $reads[2])
if (-not $consistent) {
    if ($readFailReason -eq '') { $readFailReason = 'MISMATCH' }
    $failDir = Join-Path $env:TEMP 'wx-verify'
    if (-not (Test-Path $failDir)) { New-Item -ItemType Directory -Force -Path $failDir | Out-Null }
    $failShot = Join-Path $failDir 'stam_read_fail.png'
    & "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot\wxshot.ps1" -Out $failShot -Pid2 $Pid2 | Select-Object -Last 1
    "STAMINA_READ=FAIL reason=$readFailReason values=[$($reads -join ',')] raws=[$($raws -join ' | ')]（未点返回）"
    "fail screenshot=$failShot"
    exit 2
}

# ---- 段 3：3 次一致 → 点左上角通用返回键 1 次 → Test-WxTownPage 末态自证（同 wxclaim 口径）----
$back = Invoke-WxClick -Pid2 $Pid2 -Steps "39:86:$gapMs"
foreach ($line in $back.Log) { $line }
if ($back.Err) { "ERR: $($back.Err)"; exit $back.ExitCode }
if ($back.ExitCode -ne 0) { exit $back.ExitCode }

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
    "STAMINA_READ=DONE STAMINA=$cur/$max CUR=$cur MAX=$max VALUES=[$($reads -join ',')]"
    exit 0
}

$townFailDir = Join-Path $env:TEMP 'wx-verify'
if (-not (Test-Path $townFailDir)) { New-Item -ItemType Directory -Force -Path $townFailDir | Out-Null }
$townFailShot = Join-Path $townFailDir 'stam_town_fail.png'
& "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot\wxshot.ps1" -Out $townFailShot -Pid2 $Pid2 | Select-Object -Last 1
"STAMINA_READ=FAIL reason=NOT_TOWN STAMINA=$cur/$max top=[$($town.Top)] bot=[$($town.Bot)]"
"fail screenshot=$townFailShot"
exit 9
