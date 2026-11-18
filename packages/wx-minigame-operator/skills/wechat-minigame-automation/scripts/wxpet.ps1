param(
    [int]$Pid2 = 0,
    [int]$Target = 4,
    [int]$MaxSec = 420,
    [string]$StateFile = "",
    [switch]$ResetState,
    [switch]$Once,
    [switch]$DryRun
)
# wxpet.ps1 — 洗宠物（宠物培养-升星 连刷）循环（2026-11-19 新增）
# IN : 游戏窗口存在，画面停在「宠物 → 宠物培养 → 升星」页（页面身份=pagetitle 含「宠物」）。
# OUT: 目标达成（连续 Target 次升星都出光属性强化）→ exit 0，状态文件 keep=Target。
#
# 单轮流程（用户 2026-11-19 定稿）：
#   一键添加(614,636) → 升星(448,636) → 轮询 petstar 等升星成功弹窗
#     ├ 弹窗到 → petattr 判光
#     │   ├ 光（HIT）  → keep+1 → blankclose 关弹窗 → keep=Target 则收工
#     │   └ 非光（MISS）→ blankclose 关弹窗 → 重置(702,172) → petresetpop 断言
#     │                  → 确认重置(570,586) → blankclose 关「恭喜获得」→ keep=0
#     └ 10 秒无弹窗 → 判「到顶」：点一键添加后槽位区像素签名不变才算成立
#                     → keep=Target 收工；否则重置归零继续
#
# 🚨 判据红线（用户 2026-11-19 强调）：到顶界面看不到已有天赋，所以每一次升星的
#   弹窗必须当场判掉，不允许到顶后再补判。petstar 未出现时，宁可停机也不能猜。
#
# 状态文件（包外，运行时数据不进包）：默认 <项目根>\运行数据\pet-wash-state.json
#   字段 keep / rounds / light / updated；每轮落盘，定时任务分段接续靠它。
#
# 退出码：0=目标达成；2=本段预算用完（可继续）；9=停机需人工（页面不对/弹窗身份不符/
#         重置链失败/OCR 不可用）；1=窗口未找到；7=前台或最小窗守卫。
# 用法：
#   正式一段：wxpet.ps1 -Pid2 n -MaxSec 420
#   调试一轮：wxpet.ps1 -Pid2 n -Once
#   只看不点：wxpet.ps1 -Pid2 n -DryRun
#   清空进度：wxpet.ps1 -ResetState
. (Join-Path $PSScriptRoot '_wxcommon.ps1')
. (Join-Path $PSScriptRoot '_wxcore.ps1')

# ---- 设计坐标（1138x708）----
$PT_ADD = @(614, 636)      # 一键添加
$PT_UP = @(448, 636)       # 升星
$PT_RESET = @(702, 172)    # 宠物页右侧「重置」
$PT_CONFIRM = @(570, 586)  # 返还材料弹窗「重置」确认
$PT_SLOT = @(350, 340, 540, 420)  # 升星槽位区（判一键添加有没有反应）

if ($StateFile -eq "") {
    $proj = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))))
    $StateFile = Join-Path $proj '运行数据\pet-wash-state.json'
}
$stateDir = Split-Path -Parent $StateFile
if (-not (Test-Path $stateDir)) { New-Item -ItemType Directory -Path $stateDir -Force | Out-Null }

function Read-PetState {
    if (Test-Path $StateFile) {
        try { return (Get-Content -LiteralPath $StateFile -Raw -Encoding UTF8 | ConvertFrom-Json) } catch { }
    }
    return [pscustomobject]@{ keep = 0; rounds = 0; light = 0; updated = "" }
}
function Save-PetState($st) {
    $st.updated = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    $st | ConvertTo-Json -Compress | Set-Content -LiteralPath $StateFile -Encoding UTF8
}

$st = Read-PetState
if ($ResetState) {
    $st = [pscustomobject]@{ keep = 0; rounds = 0; light = 0; updated = "" }
    Save-PetState $st
    "STATE_RESET file=$StateFile"
    exit 0
}

$hwnd = Find-GameWindow -Pid2 $Pid2
if ($hwnd -eq [IntPtr]::Zero) { "ERR: window not found (pid=$Pid2)"; exit 1 }

# 页面身份：宠物页左上名称区读「宠物」（pagetitle 任务，raw 用包含比对）
function Test-PetPage {
    $o = Invoke-WxOcr -Pid2 $Pid2 -Task 'pagetitle'
    if ($o.Err) { return @{ Ok = $false; Err = $o.Err; Raw = '' } }
    return @{ Ok = ($o.Raw -like '*宠物*'); Err = ''; Raw = $o.Raw }
}

# 槽位区像素签名：只用采样值求和，不落盘
function Get-PetSlotSig {
    $geo = Get-ClientGeometry $hwnd
    $b = Get-DesignBitmap $geo
    $sig = 0
    for ($y = $PT_SLOT[1]; $y -le $PT_SLOT[3]; $y += 4) {
        for ($x = $PT_SLOT[0]; $x -le $PT_SLOT[2]; $x += 4) {
            $c = $b.GetPixel($x, $y)
            $sig += ($c.R + $c.G * 3 + $c.B * 7)
        }
    }
    $b.Dispose()
    return $sig
}

function Invoke-PetClick([int]$x, [int]$y, [int]$waitMs) {
    $c = Invoke-WxClick -Pid2 $Pid2 -Steps "${x}:${y}:${waitMs}"
    if ($c.Err) { return $c }
    return $c
}

# 轮询 petstar 等升星成功弹窗；返回 $true=出现
function Wait-PetStar([int]$timeoutSec) {
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    while ($sw.Elapsed.TotalSeconds -lt $timeoutSec) {
        $o = Invoke-WxOcr -Pid2 $Pid2 -Task 'petstar'
        if ($o.Hit) { return @{ Hit = $true; Raw = $o.Raw } }
        if ($o.Kind -eq 'unavailable') { return @{ Hit = $false; Raw = 'UNAVAILABLE' } }
        Start-Sleep -Milliseconds 500
    }
    return @{ Hit = $false; Raw = 'TIMEOUT' }
}

# 重置链：点重置 → 断言返还材料 → 确认 → 关恭喜获得
# 返回 'OK' / 错误说明
function Invoke-PetResetChain {
    $c = Invoke-PetClick $PT_RESET[0] $PT_RESET[1] 1500
    if ($c.Err) { return "ERR: 点重置失败 $($c.Err)" }
    $rp = $null
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    while ($sw.Elapsed.TotalSeconds -lt 5) {
        $rp = Invoke-WxOcr -Pid2 $Pid2 -Task 'petresetpop'
        if ($rp.Hit -or $rp.Kind -eq 'unavailable') { break }
        Start-Sleep -Milliseconds 400
    }
    if ($rp -and $rp.Kind -eq 'unavailable') { return 'ERR: OCR 不可用' }
    if (-not ($rp -and $rp.Hit)) { return "ERR: 返还材料弹窗未出现（raw=[$($rp.Raw)]）" }
    $c = Invoke-PetClick $PT_CONFIRM[0] $PT_CONFIRM[1] 1800
    if ($c.Err) { return "ERR: 点重置确认失败 $($c.Err)" }
    # 「恭喜获得」= blankclose 命中且 petstar 不命中；关闭后复验消失
    $closed = $false
    for ($i = 0; $i -lt 8; $i++) {
        $bc = Invoke-WxOcr -Pid2 $Pid2 -Task 'blankclose'
        if ($bc.Hit) {
            $bx = 575; $by = 633
            $cc = Invoke-PetClick $bx $by 800
            if ($cc.Err) { return "ERR: 关闭恭喜获得失败 $($cc.Err)" }
            Start-Sleep -Milliseconds 500
            $v = Invoke-WxOcr -Pid2 $Pid2 -Task 'blankclose'
            if (-not $v.Hit) { $closed = $true; break }
            return 'ERR: 恭喜获得点了仍在'
        }
        Start-Sleep -Milliseconds 400
    }
    if (-not $closed) { return 'ERR: 恭喜获得弹窗未出现' }
    # 回到升星页
    $pg = Test-PetPage
    if (-not $pg.Ok) { return "ERR: 重置后不在宠物页（pagetitle raw=[$($pg.Raw)]）" }
    return 'OK'
}

# ---- 开机断言（弹窗压屏时 pagetitle 会读空，先按弹窗态分流）----
$pg = Test-PetPage
if ($pg.Err) { "ERR: $($pg.Err)"; exit 9 }
if (-not $pg.Ok) {
    $rp = Invoke-WxOcr -Pid2 $Pid2 -Task 'petresetpop'
    if ($rp.Hit) { "STOP: 停在「返还材料」弹窗，确认会清空天赋，交人工决定（raw=[$($rp.Raw)]）"; exit 9 }
    $bc = Invoke-WxOcr -Pid2 $Pid2 -Task 'blankclose'
    if ($bc.Hit) {
        # 升星成功 / 恭喜获得这类可点空白关闭的弹窗：先关掉再重判页面
        $c = Invoke-PetClick 575 633 800
        if ($c.Err) { "STOP: 关闭开机残留弹窗失败 $($c.Err)"; exit 9 }
        Start-Sleep -Milliseconds 500
        $pg = Test-PetPage
    }
}
if (-not $pg.Ok) { "STOP: 当前不在宠物升星页（pagetitle raw=[$($pg.Raw)]）"; exit 9 }
"PET_START keep=$($st.keep) rounds=$($st.rounds) light=$($st.light) target=$Target maxsec=$MaxSec"
if ($DryRun) { "DRYRUN: 页面身份通过，不执行点击"; exit 0 }

$swTotal = [System.Diagnostics.Stopwatch]::StartNew()
$exitCode = 2
while ($swTotal.Elapsed.TotalSeconds -lt $MaxSec) {
    $st.rounds++
    $round = $st.rounds

    # 1) 一键添加
    $c = Invoke-PetClick $PT_ADD[0] $PT_ADD[1] 800
    if ($c.Err) { "STOP: 一键添加点击失败 $($c.Err)"; $exitCode = 9; break }

    # 2) 升星
    $c = Invoke-PetClick $PT_UP[0] $PT_UP[1] 600
    if ($c.Err) { "STOP: 升星点击失败 $($c.Err)"; $exitCode = 9; break }

    # 3) 等弹窗
    $star = Wait-PetStar 10
    if ($star.Raw -eq 'UNAVAILABLE') { "STOP: OCR 不可用"; $exitCode = 9; break }

    if (-not $star.Hit) {
        # 4) 判到顶：再点一次一键添加，槽位签名不变才是到顶（无消耗，可安全验证）
        $sig1 = Get-PetSlotSig
        $c = Invoke-PetClick $PT_ADD[0] $PT_ADD[1] 1200
        if ($c.Err) { "STOP: 到顶复验点击失败 $($c.Err)"; $exitCode = 9; break }
        $sig2 = Get-PetSlotSig
        $changed = ([math]::Abs($sig2 - $sig1) -gt 200000)
        if ($changed) {
            "STOP: 升星无弹窗但槽位有变化，状态不明（sig $sig1→$sig2），人工核对"
            $exitCode = 9; break
        }
        "ROUND=$round RESULT=TOP keep=$($st.keep)"
        if ($st.keep -ge $Target) { "PET_DONE keep=$($st.keep) rounds=$round"; $exitCode = 0; break }
        $r = Invoke-PetResetChain
        if ($r -ne 'OK') { "STOP: 到顶后重置失败 $r"; $exitCode = 9; break }
        $st.keep = 0
        Save-PetState $st
        if ($Once) { break }
        continue
    }

    # 5) 判光
    $attr = Invoke-WxOcr -Pid2 $Pid2 -Task 'petattr'
    if ($attr.Kind -eq 'unavailable') { "STOP: OCR 不可用"; $exitCode = 9; break }
    $isLight = $attr.Hit

    # 6) 关弹窗
    $bx = 575; $by = 633
    $c = Invoke-PetClick $bx $by 800
    if ($c.Err) { "STOP: 关闭升星弹窗失败 $($c.Err)"; $exitCode = 9; break }
    Start-Sleep -Milliseconds 400

    if ($isLight) {
        $st.keep++
        $st.light++
        "ROUND=$round RESULT=LIGHT raw=[$($attr.Raw)] keep=$($st.keep)"
        Save-PetState $st
        if ($st.keep -ge $Target) { "PET_DONE keep=$($st.keep) rounds=$round"; $exitCode = 0; break }
        if ($Once) { break }
        continue
    }

    "ROUND=$round RESULT=OTHER raw=[$($attr.Raw)] keep=0"
    $r = Invoke-PetResetChain
    if ($r -ne 'OK') { "STOP: 重置失败 $r"; $exitCode = 9; break }
    $st.keep = 0
    Save-PetState $st
    if ($Once) { break }
}

Save-PetState $st
"PET_END exit=$exitCode keep=$($st.keep) rounds=$($st.rounds) light=$($st.light) elapsed=$([int]$swTotal.Elapsed.TotalSeconds)s"
exit $exitCode
