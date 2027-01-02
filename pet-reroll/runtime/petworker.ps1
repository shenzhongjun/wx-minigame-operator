param(
    [int]$Pid2 = 0,
    [ValidateSet('light', 'fire', 'ice', 'dark')]
    [string]$TargetAttr = 'fire',
    [int]$Target = 4,
    [int]$MaxSec = 420,
    [string]$StateFile = "",
    [int]$PopupWaitMs = 900,
    [int]$BlindShotRounds = 0,
    [switch]$ResetState,
    [switch]$Once,
    [switch]$DryRun,
    [switch]$Timing,
    [switch]$Quiet,
    [switch]$Preflight,
    # 仅实机验证用：命中也不保留，照样走重置链（省材料，不把被测宠物洗成目标属性）
    [switch]$AlwaysReset
)
# wxpet.ps1 — 洗宠物（宠物培养-升星 连刷）循环
# 2026-11-22 v3：目标属性可配（光/火/冰/暗，-TargetAttr，默认火）。
#   整轮只保留一个判据——升星后读到「<目标属性>属性强化」。
#   其余确认（返还材料断言 / 恭喜获得轮询 / 页面复判 / 槽位签名 / 弹窗轮询）全部删除，盲点直接走完。
#
# IN : 游戏窗口存在，画面停在「宠物 → 宠物培养 → 升星」页（pagetitle 含「宠物」）。
# OUT: 连续 Target 次目标属性强化 → exit 0，状态文件 keep=Target。
#
# 单轮流程：
#   一键添加(614,636) → 升星(448,636) → 等 PopupWaitMs → 读一次 petattr_<attr>
#     ├ 命中 → keep+1 → 够数先截图留证 → 两次空白关弹窗 → 收工
#     └ 没读到 → 点空白 → 重置(702,172) → 确认(570,586) → 两次空白 → keep=0 → 下一轮
#
# 为什么不再单独判「到顶」：到顶和非目标的后续动作完全一样（重置、清零、重来）；
#   而「凑够 Target 个目标属性」在读到的那个弹窗就 exit 0 了，绝不可能走到重置那一步。
#
# 🚨 判据红线：到顶界面看不到历史天赋，所以每次升星的弹窗必须当场读完，读不到就按
#   「没洗到」处理（重置重来）。宁可白刷一轮，也不猜。
#
# 安全网只三件，其余确认一律不加：
#   ① 开机断言一次：画面不在宠物升星页就停；
#   ② 连续 120 轮没命中 → 先复判页面，连续两次才截图停机（等于点没生效）；
#   ③ OCR 报错（不在前台 / 引擎不可用）→ 立即停，绝不当成「没洗到」。
#
# 状态文件：默认 %LOCALAPPDATA%\PetReroll\state.json（GUI 经 PET_REROLL_DATA 指定数据目录；旧版曾存 <项目根>\运行数据\pet-wash-state.json，2027-01-02 已废弃删除）
#   字段 attr / keep / rounds / hits / stats{四属性各自 rounds,hits} / updated；
#   每轮落盘，分段接续靠它；切换目标属性时 keep 清零，统计按属性分开累计。
#
# 退出码：0=达到目标；2=本段预算用完（可继续）；3=手动停止；9=停机需人工（页面不对 / OCR 报错 /
#         连续零命中）；1=窗口未找到。
# 用法：
#   正式一段：wxpet.ps1 -Pid2 n -MaxSec 420 -TargetAttr fire
#   调试一轮：wxpet.ps1 -Pid2 n -Once
#   只看不点：wxpet.ps1 -Pid2 n -DryRun
#   清空进度：wxpet.ps1 -ResetState
#   带耗时：  wxpet.ps1 -Pid2 n -Once -Timing
#   盲点留证：wxpet.ps1 -Pid2 n -Once -BlindShotRounds 5   （前 5 轮每个盲点动作后截图）
#   验证省料：wxpet.ps1 -Pid2 n -MaxSec 120 -AlwaysReset  （命中也不保留，每轮都重置）
. (Join-Path $PSScriptRoot '_wxcommon.ps1')
. (Join-Path $PSScriptRoot '_wxcore.ps1')

# ---- 目标属性（四选一；默认火）----
# 判据沿用 petattr 的标定区域，按属性换关键字；命中后再用别名表确认属性首字。
# 别名只收该属性的 OCR 常见误读（实测「火」会读成「灰」），四种属性之间不会互相误判。
$ATTR_DEFS = [ordered]@{
    light = @{ Name = '光'; Kw = '光属性强化'; Alias = @('光') }
    fire  = @{ Name = '火'; Kw = '火属性强化'; Alias = @('火', '灰') }
    ice   = @{ Name = '冰'; Kw = '冰属性强化'; Alias = @('冰', '水') }
    dark  = @{ Name = '暗'; Kw = '暗属性强化'; Alias = @('暗', '黯') }
}
$ATTR_NAME = $ATTR_DEFS[$TargetAttr].Name
$baseAttr = $script:WxOcrTasks['petattr']
foreach ($ak in $ATTR_DEFS.Keys) {
    $script:WxOcrTasks["petattr_$ak"] = @{
        x0 = $baseAttr.x0; y0 = $baseAttr.y0; x1 = $baseAttr.x1; y1 = $baseAttr.y1
        kind = 'kw'; kw = $ATTR_DEFS[$ak].Kw; minhit = 2; f = $baseAttr.f
    }
}
function Test-AttrHit([string]$raw) {
    foreach ($alias in $ATTR_DEFS[$TargetAttr].Alias) {
        if ($raw.Contains($alias)) { return $true }
    }
    return $false
}

# ---- 设计坐标（1138x708）----
$PT_ADD = @(614, 636)      # 一键添加
$PT_UP = @(448, 636)       # 升星
$PT_RESET = @(702, 172)    # 宠物页右侧「重置」
$PT_CONFIRM = @(570, 586)  # 返还材料弹窗「重置」确认
$PT_BLANK = @(200, 580)    # 可点空白关闭弹窗的关闭点（2026-11-19 实测：提示文字中心不关）

# 连续零命中报警线：单次命中率约 10%，120 连空概率 0.9^120≈3e-6（1 万轮误报约 3%）
# 2026-11-20 实测教训：原来定 50 轮，1 万轮光靠运气就会误停约 50 次（0.9^50≈0.5%/轮）。
# 触发后先复判页面：仍在宠物升星页 = 坏运气，记一次并继续；连续两次触发（≈240 轮零命中）才停机。
$ZERO_HIT_LIMIT = 120
$ZERO_HIT_GUARD_MAX = 2

# 数据目录（GUI 通过环境变量 PET_REROLL_DATA 传入；默认 %LOCALAPPDATA%\PetReroll）
$dataDir = $env:PET_REROLL_DATA
if (-not $dataDir) { $dataDir = Join-Path $env:LOCALAPPDATA 'PetReroll' }
if (-not (Test-Path $dataDir)) { New-Item -ItemType Directory -Path $dataDir -Force | Out-Null }
if ($StateFile -eq "") { $StateFile = Join-Path $dataDir 'state.json' }
$stateDir = Split-Path -Parent $StateFile
if (-not (Test-Path $stateDir)) { New-Item -ItemType Directory -Path $stateDir -Force | Out-Null }
$stopFile = Join-Path $dataDir 'stop.flag'

# ---- 耗时累加（无论是否 -Timing 都记，开销是微秒级；只在 -Timing 时打印）----
$script:tim = [ordered]@{}
function Add-Tim([string]$k, [int]$ms) {
    if (-not $script:tim.Contains($k)) { $script:tim[$k] = 0 }
    $script:tim[$k] = $script:tim[$k] + $ms
}

# ---- 进度文件 ----
# 结构：{ attr, keep, rounds, hits, stats{light|fire|ice|dark:{rounds,hits,attempt}}, updated }
#   keep 只对当前 attr 有效（换目标属性即清零）；
#   rounds/hits 是该属性的历史累计（命中率用）；attempt 是本次洗炼轮数：
#     没洗成 → 关程序再开继续累计；洗成 → 下一次启动把它归零重新计数。
$ATTR_KEYS = @('light', 'fire', 'ice', 'dark')

function New-AttrBucket { return [pscustomobject]@{ rounds = 0; hits = 0; attempt = 0 } }

function Read-PetState {
    $st = $null
    if (Test-Path $StateFile) {
        try { $st = Get-Content -LiteralPath $StateFile -Raw -Encoding UTF8 | ConvertFrom-Json } catch { }
    }
    if ($null -eq $st) { $st = [pscustomobject]@{} }

    # 旧格式迁移（2026-11-22 之前）：{keep,rounds,light} → stats.light，attr 视为 light
    if (-not ($st.PSObject.Properties.Name -contains 'stats') -or $null -eq $st.stats) {
        $oldRounds = if ($st.PSObject.Properties.Name -contains 'rounds') { [int]$st.rounds } else { 0 }
        $oldHits = if ($st.PSObject.Properties.Name -contains 'light') { [int]$st.light } else { 0 }
        $stats = [pscustomobject]@{}
        $stats | Add-Member -NotePropertyName 'light' -NotePropertyValue ([pscustomobject]@{ rounds = $oldRounds; hits = $oldHits; attempt = $oldRounds })
        $st | Add-Member -NotePropertyName 'stats' -NotePropertyValue $stats -Force
    }
    foreach ($k in $ATTR_KEYS) {
        if (-not ($st.stats.PSObject.Properties.Name -contains $k)) {
            $st.stats | Add-Member -NotePropertyName $k -NotePropertyValue (New-AttrBucket) -Force
        } else {
            $b = $st.stats.$k
            if (-not ($b.PSObject.Properties.Name -contains 'attempt')) {
                # 老状态没有本次计数：用该属性历史轮数兜底，界面不清零
                $b | Add-Member -NotePropertyName 'attempt' -NotePropertyValue ([int]$b.rounds) -Force
            }
        }
    }
    if (-not ($st.PSObject.Properties.Name -contains 'attr')) { $st | Add-Member -NotePropertyName 'attr' -NotePropertyValue 'light' -Force }
    if (-not ($st.PSObject.Properties.Name -contains 'keep')) { $st | Add-Member -NotePropertyName 'keep' -NotePropertyValue 0 -Force }
    if (-not ($st.PSObject.Properties.Name -contains 'updated')) { $st | Add-Member -NotePropertyName 'updated' -NotePropertyValue '' -Force }

    # 上一次已洗成（keep 达到目标）：本次洗炼结束，把完成属性的本次轮数清零，下一次从 0 开始。
    # 没洗成（keep < 目标）则保留 keep 与 attempt，关程序再开继续接上。
    if ($st.keep -ge $Target -and ($ATTR_KEYS -contains $st.attr)) {
        $st.keep = 0
        $st.stats.$($st.attr).attempt = 0
    }

    # 扁平字段只反映当前目标属性
    $st | Add-Member -NotePropertyName 'rounds' -NotePropertyValue ([int]$st.stats.$TargetAttr.rounds) -Force
    $st | Add-Member -NotePropertyName 'hits' -NotePropertyValue ([int]$st.stats.$TargetAttr.hits) -Force
    # 换目标属性：连击清零，统计各自独立
    if ($st.attr -ne $TargetAttr) { $st.keep = 0; $st.attr = $TargetAttr }
    return $st
}
function Save-PetState($st) {
    $st.updated = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    $st | ConvertTo-Json -Depth 6 -Compress | Set-Content -LiteralPath $StateFile -Encoding UTF8
}

# 截图存档（不给操作员看，只落盘留证；路径打到输出里）
function Save-PetShot([string]$tag) {
    $geo = Get-ClientGeometry $hwnd
    $b = Get-DesignBitmap $geo
    $dir = Join-Path $dataDir 'screenshots'
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $p = Join-Path $dir ("洗宠物-" + $ATTR_NAME + "-" + $tag + "-" + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.png')
    $b.Save($p, [System.Drawing.Imaging.ImageFormat]::Png)
    $b.Dispose()
    "SHOT tag=$tag path=$p"
}

$st = Read-PetState
if ($ResetState) {
    $stats = [pscustomobject]@{}
    foreach ($k in $ATTR_KEYS) { $stats | Add-Member -NotePropertyName $k -NotePropertyValue (New-AttrBucket) }
    $st = [pscustomobject]@{ attr = $TargetAttr; keep = 0; rounds = 0; hits = 0; stats = $stats; updated = '' }
    Save-PetState $st
    "STATE_RESET file=$StateFile"
    exit 0
}

$hwnd = Find-GameWindow -Pid2 $Pid2
if ($hwnd -eq [IntPtr]::Zero) { "ERR: window not found (pid=$Pid2)"; exit 1 }

# 页面身份：宠物页左上名称区读「宠物」（pagetitle 任务，raw 用包含比对）
# 2026-11-22 实测：窗口最小化还原后的首帧 Canvas 还没重绘，OCR 读空；旧版直接判「不在该页」，
#   导致第一次自检必失败、再点一次才通过。空读时短暂重试，读到任何非空文本就按真实页面判定。
function Test-PetPage {
    for ($i = 1; $i -le 6; $i++) {
        $o = Invoke-WxOcr -Pid2 $Pid2 -Task 'pagetitle'
        if ($o.Err) { return @{ Ok = $false; Err = $o.Err; Raw = '' } }
        if ("$($o.Raw)".Trim().Length -gt 0) {
            return @{ Ok = ($o.Raw -like '*宠物*'); Err = ''; Raw = $o.Raw }
        }
        if ($i -lt 6) { Start-Sleep -Milliseconds 700 }
    }
    return @{ Ok = $false; Err = ''; Raw = '' }
}

function Invoke-PetClick([int]$x, [int]$y, [int]$waitMs) {
    return (Invoke-WxClick -Pid2 $Pid2 -Steps "${x}:${y}:${waitMs}")
}

# ---- 开机自检（GUI 专用；只读，不点击）----
# 2026-11-22：窗口最小化时 GetClientRect 返回最小化尺寸（实测 179x24，窗口矩形 -32000），
#   旧版先量尺寸、后由 OCR 还原窗口，导致「最小化」被误报成「窗口小于 1000」，
#   且同一份自检里 PF_WIDTH=FAIL 却 PF_PAGE=OK。量尺寸前必须先还原/拉前台。
if ($Preflight) {
    $pmin = [WXCommon]::IsIconic($hwnd)
    $null = Confirm-WxForeground $hwnd '自检'
    # 最小化还原后给 Canvas 一点重绘时间（Test-PetPage 内部还会对空读重试）
    if ($pmin) { Start-Sleep -Milliseconds 900 }
    $pgeo = Get-ClientGeometry $hwnd
    $pocr = Initialize-WxOcrEngine
    $pwid = ($pgeo.W -ge $WX_MIN_CLIENT_W)
    $ppage = Test-PetPage
    "PF_CLIENT=$($pgeo.W)x$($pgeo.H)"
    "PF_SCALE=$([math]::Round($pgeo.S,4))"
    "PF_CHROME=$($pgeo.CHROME)"
    "PF_MINIMIZED=" + $(if ($pmin) { 'YES' } else { 'NO' })
    "PF_OCR=" + $(if ($pocr) { 'OK' } else { 'FAIL' })
    "PF_WIDTH=" + $(if ($pwid) { 'OK' } else { 'FAIL' })
    "PF_PAGE=" + $(if ($ppage.Ok) { 'OK' } else { 'FAIL' })
    if ($ppage.Err) { "PF_PAGE_ERR=$($ppage.Err)" }
    if ($ppage.Raw) { "PF_PAGE_RAW=$($ppage.Raw)" }
    # 标题栏 55px 验证：固定设计坐标能读到「宠物」，说明 55px 假设成立
    "PF_CHROME55=" + $(if ($ppage.Ok) { 'OK' } else { 'FAIL' })
    $pok = $pocr -and $pwid -and $ppage.Ok
    "PF_RESULT=" + $(if ($pok) { 'PASS' } else { 'FAIL' })
    if (-not $pok) {
        $pw = @()
        if (-not $pocr) { $pw += 'OCR不可用，需安装中文(简体)OCR语言包' }
        if (-not $pwid) {
            if ([WXCommon]::IsIconic($hwnd)) { $pw += '游戏窗口处于最小化且自动还原失败，请手动还原窗口' }
            else { $pw += "窗口客户区宽$($pgeo.W)，小于1000" }
        }
        if (-not $ppage.Ok) {
            if ($ppage.Err) { $pw += "页面识别失败：$($ppage.Err)" }
            elseif ("$($ppage.Raw)".Trim().Length -eq 0) { $pw += '未读到画面文字（窗口刚还原可能还没重绘，请再点一次开始）' }
            else { $pw += "当前不在宠物升星页（读到「$($ppage.Raw)」）" }
        }
        "PF_REASON=" + ($pw -join '；')
    }
    exit $(if ($pok) { 0 } else { 9 })
}

# ---- 开机断言（每段只做一次）----
$pg = Test-PetPage
if ($pg.Err) { "ERR: $($pg.Err)"; exit 9 }
if (-not $pg.Ok) {
    # 停在「返还材料」确认框：点确认会清空全部天赋，交人工决定，绝不自动点
    $rp = Invoke-WxOcr -Pid2 $Pid2 -Task 'petresetpop'
    if ($rp.Hit) { "STOP: 停在「返还材料」弹窗，确认会清空天赋，交人工决定（raw=[$($rp.Raw)]）"; exit 9 }
    # 其余可点空白关闭的弹窗：关一次再重判
    $c = Invoke-PetClick $PT_BLANK[0] $PT_BLANK[1] 400
    if (-not $c.Err) { $pg = Test-PetPage }
}
if (-not $pg.Ok) { "STOP: 当前不在宠物升星页（pagetitle raw=[$($pg.Raw)]）"; exit 9 }
"PET_START attr=$TargetAttr keep=$($st.keep) rounds=$($st.rounds) hits=$($st.hits) target=$Target maxsec=$MaxSec popupwait=$PopupWaitMs"
if ($DryRun) { "DRYRUN: 页面身份通过，不执行点击"; exit 0 }

$swTotal = [System.Diagnostics.Stopwatch]::StartNew()
$swPh = [System.Diagnostics.Stopwatch]::StartNew()
$exitCode = 2
$missStreak = 0
$zeroGuard = 0
$run = 0   # 本次运行的轮数（与状态文件累计 rounds 分开：盲点截图门控用这个）

# 点击合批：Invoke-WxClick 每调用一次都要重新找窗口 + 拉前台睡 350ms。
# 用分号把多步串进一次调用能省掉重复开销；节拍由 -FocusWaitMs/-StepGapMs 传入（默认值不变，别的脚本不受影响）。
function Invoke-PetChain([string]$steps) {
    # 窗口已在最前时不必再等 350ms 拉前台；每步落点前的 250ms 也压到 100ms
    # （2026-11-20 实测：升星弹窗 620~1086ms 就出来，点击节拍不需要那么松）
    $fg = ([WXCommon]::GetForegroundWindow() -eq $hwnd)
    $fw = if ($fg) { 0 } else { 350 }
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $r = Invoke-WxClick -Pid2 $Pid2 -Steps $steps -FocusWaitMs $fw -StepGapMs 100
    Add-Tim 'click' ([int]$sw.ElapsedMilliseconds)
    return $r
}

while ($swTotal.Elapsed.TotalSeconds -lt $MaxSec) {
    # 优雅停止：外面写 stop.flag 后，本轮做完就退，绝不把点击链切断留半截弹窗
    if (Test-Path $stopFile) {
        Remove-Item -LiteralPath $stopFile -Force -ErrorAction SilentlyContinue
        "STOP: 收到停止信号"
        $exitCode = 3
        break
    }
    $st.rounds++
    $bucket = $st.stats.$TargetAttr
    $bucket.rounds++
    $bucket.attempt++
    $round = $st.rounds
    $run++
    $blind = ($BlindShotRounds -gt 0 -and $run -le $BlindShotRounds)

    # 1+2) 一键添加 → 升星（合成一次点击：省一次找窗口 + 拉前台）
    $c = Invoke-PetChain ("{0}:{1}:250;{2}:{3}:0" -f $PT_ADD[0], $PT_ADD[1], $PT_UP[0], $PT_UP[1])
    if ($c.Err) { "STOP: 一键添加/升星点击失败 $($c.Err)"; $exitCode = 9; break }

    # 3) 等弹窗出现，然后只读一次属性（整轮唯一判据）
    $swPh.Restart()
    Start-Sleep -Milliseconds $PopupWaitMs
    $attr = Invoke-WxOcr -Pid2 $Pid2 -Task "petattr_$TargetAttr"
    Add-Tim 'popup+attr' ([int]$swPh.ElapsedMilliseconds)
    if ($attr.Err) { "STOP: 属性读取报错 $($attr.Err)（不当「没洗到」处理）"; $exitCode = 9; break }
    if ($attr.Kind -eq 'unavailable') { "STOP: OCR 不可用"; $exitCode = 9; break }
    # 2026-11-20 维护实战：弹窗盖住属性行时读到「服务器维护中，请…」，此时点什么都没用，
    # 必须立刻停，别把整段预算耗在盲点上。
    if ($attr.Raw -like '*维护*') {
        "STOP: 弹窗提示「服务器维护中」，服务端不可用，等维护结束后再跑（未点任何按钮）"
        $exitCode = 9; break
    }

    $isHit = $attr.Hit -and (Test-AttrHit $attr.Raw)
    if ($isHit) {
        # 4a) 命中目标属性：先计数；够数就趁弹窗还在截图留证，然后才关窗收工
        $st.hits++
        $bucket.hits++
        $missStreak = 0
        $zeroGuard = 0
        if ($AlwaysReset) {
            # 验证模式：命中也不保留，记一行后照走重置链（省材料，不把被测宠物洗成目标属性）
            "ROUND=$round RESULT=HIT attr=$TargetAttr raw=[$($attr.Raw)] keep=$($st.keep) test=always-reset"
            Save-PetState $st
        } else {
            $st.keep++
            $isDone = ($st.keep -ge $Target)
            "ROUND=$round RESULT=HIT attr=$TargetAttr raw=[$($attr.Raw)] keep=$($st.keep)"
            if ($isDone) { Save-PetShot 'final' }
            # 关弹窗点两次空白：防首点被吞留下旧弹窗 → 下一轮读到同一个弹窗造成假命中
            if ($blind) {
                Save-PetShot "r$run-1-hitpopup"
                $c = Invoke-PetChain ("{0}:{1}:200" -f $PT_BLANK[0], $PT_BLANK[1])
                Save-PetShot "r$run-2-after-close1"
                if (-not $c.Err) { $c = Invoke-PetChain ("{0}:{1}:200" -f $PT_BLANK[0], $PT_BLANK[1]) }
            } else {
                $c = Invoke-PetChain ("{0}:{1}:150;{0}:{1}:150" -f $PT_BLANK[0], $PT_BLANK[1])
            }
            if ($c.Err) { "STOP: 关闭升星弹窗失败 $($c.Err)"; $exitCode = 9; break }
            Save-PetState $st
            if ($isDone) {
                "PET_DONE attr=$TargetAttr keep=$($st.keep) attempt=$($bucket.attempt) rounds=$round（只在此处收工，未点重置）"
                $exitCode = 0
                break
            }
            if ($Once) { break }
            continue
        }
    }

    # 4b) 没命中（或 AlwaysReset 验证模式）：关掉可能的弹窗 → 重置 → 清零 → 下一轮（全程不再断言行不行）
    if (-not $isHit -and -not $Quiet) { "ROUND=$round RESULT=OTHER attr=$TargetAttr raw=[$($attr.Raw)] keep=0" }
    if ($blind) {
        # 验证模式：逐步点击，每步后截图（只用于确认盲点没点歪）
        $c = Invoke-PetChain ("{0}:{1}:200" -f $PT_BLANK[0], $PT_BLANK[1])
        Save-PetShot "r$run-1-after-close"
        if (-not $c.Err) { $c = Invoke-PetChain ("{0}:{1}:600" -f $PT_RESET[0], $PT_RESET[1]) }
        Save-PetShot "r$run-2-after-reset"
        if (-not $c.Err) { $c = Invoke-PetChain ("{0}:{1}:900" -f $PT_CONFIRM[0], $PT_CONFIRM[1]) }
        Save-PetShot "r$run-3-after-confirm"
        if (-not $c.Err) { $c = Invoke-PetChain ("{0}:{1}:200;{0}:{1}:200" -f $PT_BLANK[0], $PT_BLANK[1]) }
    } else {
        # 正常模式：整条重置链一次调用（空白→重置→确认→两次空白）
        # 等待按 2026-11-20 实测收紧：重置后确认框 ≤500ms 出现，确认后「恭喜获得」≤700ms 出现
        $c = Invoke-PetChain ("{0}:{1}:150;{2}:{3}:500;{4}:{5}:700;{0}:{1}:150;{0}:{1}:150" -f `
                $PT_BLANK[0], $PT_BLANK[1], $PT_RESET[0], $PT_RESET[1], $PT_CONFIRM[0], $PT_CONFIRM[1])
    }
    if ($c.Err) { "STOP: 重置链点击失败 $($c.Err)"; $exitCode = 9; break }

    $st.keep = 0
    Save-PetState $st
    $missStreak++

    if ($missStreak -ge $ZERO_HIT_LIMIT) {
        Save-PetShot "zerohit-$missStreak"
        $pg2 = Test-PetPage
        if ($pg2.Err -or -not $pg2.Ok) {
            "STOP: 连续 $missStreak 轮没命中目标属性且不在宠物升星页（raw=[$($pg2.Raw)]），截图已存"
            $exitCode = 9
            break
        }
        $zeroGuard++
        if ($zeroGuard -ge $ZERO_HIT_GUARD_MAX) {
            "STOP: 连续 $($missStreak * $zeroGuard) 轮以上没命中目标属性，疑似点击未生效，截图已存"
            $exitCode = 9
            break
        }
        "WARN: 连续 $missStreak 轮没命中目标属性，但仍在宠物升星页（读到的都是真实天赋名），按坏运气继续（第 $zeroGuard 次）"
        $missStreak = 0
    }
    if ($Once) { break }
}

Save-PetState $st
$elapsed = [int]$swTotal.Elapsed.TotalSeconds
"PET_END exit=$exitCode attr=$TargetAttr keep=$($st.keep) rounds=$($st.rounds) hits=$($st.hits) elapsed=${elapsed}s"
if ($Timing -and $run -gt 0) {
    $sum = 0
    $parts = @()
    foreach ($k in $script:tim.Keys) {
        $sum += [int]$script:tim[$k]
        $parts += ("$k=$($script:tim[$k])ms")
    }
    "PET_TIME runrounds=$run perround=$([int]($sum / $run))ms " + ($parts -join ' ')
}
exit $exitCode
