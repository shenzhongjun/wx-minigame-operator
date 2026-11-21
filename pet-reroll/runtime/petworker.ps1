param(
    [int]$Pid2 = 0,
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
    [switch]$Preflight
)
# wxpet.ps1 — 洗宠物（宠物培养-升星 连刷）循环
# 2026-11-19 v2 提速版（用户定稿）：整轮只保留一个判据——升星后读到「光属性强化」。
#   其余确认（返还材料断言 / 恭喜获得轮询 / 页面复判 / 槽位签名 / 弹窗轮询）全部删除，盲点直接走完。
#
# IN : 游戏窗口存在，画面停在「宠物 → 宠物培养 → 升星」页（pagetitle 含「宠物」）。
# OUT: 连续 Target 次「光属性强化」→ exit 0，状态文件 keep=Target。
#
# 单轮流程：
#   一键添加(614,636) → 升星(448,636) → 等 PopupWaitMs → 读一次 petattr
#     ├ 命中 → keep+1 → 够数先截图留证 → 两次空白关弹窗 → 收工
#     └ 没读到 → 点空白 → 重置(702,172) → 确认(570,586) → 两次空白 → keep=0 → 下一轮
#
# 为什么不再单独判「到顶」：到顶和非光的后续动作完全一样（重置、清零、重来）；
#   而「凑够 Target 个光」在读到光的那一刻就 exit 0 了，绝不可能走到重置那一步。
#
# 🚨 判据红线：到顶界面看不到历史天赋，所以每次升星的弹窗必须当场读完，读不到就按
#   「没洗到」处理（重置重来）。宁可白刷一轮，也不猜。
#
# 安全网只三件，其余确认一律不加：
#   ① 开机断言一次：画面不在宠物升星页就停；
#   ② 连续 50 轮没出光 → 截图停机（正常出光率约 10%，50 连空概率 0.5%，等于点没生效）；
#   ③ OCR 报错（不在前台 / 引擎不可用）→ 立即停，绝不当成「不是光」。
#
# 状态文件（包外，运行时数据不进包）：默认 <项目根>\运行数据\pet-wash-state.json
#   字段 keep / rounds / light / updated；每轮落盘，定时任务分段接续靠它。
#
# 退出码：0=达到目标；2=本段预算用完（可继续）；9=停机需人工（页面不对 / OCR 报错 /
#         连续 50 轮零光）；1=窗口未找到。
# 用法：
#   正式一段：wxpet.ps1 -Pid2 n -MaxSec 420
#   调试一轮：wxpet.ps1 -Pid2 n -Once
#   只看不点：wxpet.ps1 -Pid2 n -DryRun
#   清空进度：wxpet.ps1 -ResetState
#   带耗时：  wxpet.ps1 -Pid2 n -Once -Timing
#   盲点留证：wxpet.ps1 -Pid2 n -Once -BlindShotRounds 5   （前 5 轮每个盲点动作后截图）
. (Join-Path $PSScriptRoot '_wxcommon.ps1')
. (Join-Path $PSScriptRoot '_wxcore.ps1')

# ---- 设计坐标（1138x708）----
$PT_ADD = @(614, 636)      # 一键添加
$PT_UP = @(448, 636)       # 升星
$PT_RESET = @(702, 172)    # 宠物页右侧「重置」
$PT_CONFIRM = @(570, 586)  # 返还材料弹窗「重置」确认
$PT_BLANK = @(200, 580)    # 可点空白关闭弹窗的关闭点（2026-11-19 实测：提示文字中心不关）

# 连续零光报警线：正常出光率约 10%，120 连空概率 0.9^120≈3e-6（1 万轮误报约 3%）
# 2026-11-20 实测教训：原来定 50 轮，1 万轮光靠运气就会误停约 50 次（0.9^50≈0.5%/轮）。
# 触发后先复判页面：仍在宠物升星页 = 坏运气，记一次并继续；连续两次触发（≈240 轮零光）才停机。
$ZERO_LIGHT_LIMIT = 120
$ZERO_LIGHT_GUARD_MAX = 2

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

# 截图存档（不给操作员看，只落盘留证；路径打到输出里）
function Save-PetShot([string]$tag) {
    $geo = Get-ClientGeometry $hwnd
    $b = Get-DesignBitmap $geo
    $dir = Join-Path $dataDir 'screenshots'
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $p = Join-Path $dir ("洗宠物-" + $tag + "-" + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.png')
    $b.Save($p, [System.Drawing.Imaging.ImageFormat]::Png)
    $b.Dispose()
    "SHOT tag=$tag path=$p"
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

function Invoke-PetClick([int]$x, [int]$y, [int]$waitMs) {
    return (Invoke-WxClick -Pid2 $Pid2 -Steps "${x}:${y}:${waitMs}")
}

# ---- 开机自检（GUI 专用；只读，不点击）----
if ($Preflight) {
    $pgeo = Get-ClientGeometry $hwnd
    $pocr = Initialize-WxOcrEngine
    $pwid = ($pgeo.W -ge $WX_MIN_CLIENT_W)
    $ppage = Test-PetPage
    "PF_CLIENT=$($pgeo.W)x$($pgeo.H)"
    "PF_SCALE=$([math]::Round($pgeo.S,4))"
    "PF_CHROME=$($pgeo.CHROME)"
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
        if (-not $pwid) { $pw += "窗口客户区宽$($pgeo.W)，小于1000" }
        if (-not $ppage.Ok) { $pw += '未识别到宠物升星页（可能不在该页，或微信标题栏高度非55）' }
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
"PET_START keep=$($st.keep) rounds=$($st.rounds) light=$($st.light) target=$Target maxsec=$MaxSec popupwait=$PopupWaitMs"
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
    $round = $st.rounds
    $run++
    $blind = ($BlindShotRounds -gt 0 -and $run -le $BlindShotRounds)

    # 1+2) 一键添加 → 升星（合成一次点击：省一次找窗口 + 拉前台）
    $c = Invoke-PetChain ("{0}:{1}:250;{2}:{3}:0" -f $PT_ADD[0], $PT_ADD[1], $PT_UP[0], $PT_UP[1])
    if ($c.Err) { "STOP: 一键添加/升星点击失败 $($c.Err)"; $exitCode = 9; break }

    # 3) 等弹窗出现，然后只读一次属性（整轮唯一判据）
    $swPh.Restart()
    Start-Sleep -Milliseconds $PopupWaitMs
    $attr = Invoke-WxOcr -Pid2 $Pid2 -Task 'petattr'
    Add-Tim 'popup+attr' ([int]$swPh.ElapsedMilliseconds)
    if ($attr.Err) { "STOP: 属性读取报错 $($attr.Err)（不当「不是光」处理）"; $exitCode = 9; break }
    if ($attr.Kind -eq 'unavailable') { "STOP: OCR 不可用"; $exitCode = 9; break }
    # 2026-11-20 维护实战：弹窗盖住属性行时读到「服务器维护中，请…」，此时点什么都没用，
    # 必须立刻停，别把整段预算耗在盲点上。
    if ($attr.Raw -like '*维护*') {
        "STOP: 弹窗提示「服务器维护中」，服务端不可用，等维护结束后再跑（未点任何按钮）"
        $exitCode = 9; break
    }

    if ($attr.Hit) {
        # 4a) 出光：先计数；够数就趁弹窗还在截图留证，然后才关窗收工
        $st.keep++
        $st.light++
        $missStreak = 0
        $zeroGuard = 0
        $isDone = ($st.keep -ge $Target)
        "ROUND=$round RESULT=LIGHT raw=[$($attr.Raw)] keep=$($st.keep)"
        if ($isDone) { Save-PetShot 'final' }
        # 关弹窗点两次空白：防首点被吞留下旧弹窗 → 下一轮读到同一个弹窗造成假出光
        if ($blind) {
            Save-PetShot "r$run-1-lightpopup"
            $c = Invoke-PetChain ("{0}:{1}:200" -f $PT_BLANK[0], $PT_BLANK[1])
            Save-PetShot "r$run-2-after-close1"
            if (-not $c.Err) { $c = Invoke-PetChain ("{0}:{1}:200" -f $PT_BLANK[0], $PT_BLANK[1]) }
        } else {
            $c = Invoke-PetChain ("{0}:{1}:150;{0}:{1}:150" -f $PT_BLANK[0], $PT_BLANK[1])
        }
        if ($c.Err) { "STOP: 关闭升星弹窗失败 $($c.Err)"; $exitCode = 9; break }
        Save-PetState $st
        if ($isDone) {
            "PET_DONE keep=$($st.keep) rounds=$round（只在此处收工，未点重置）"
            $exitCode = 0
            break
        }
        if ($Once) { break }
        continue
    }

    # 4b) 没读到光：关掉可能的弹窗 → 重置 → 清零 → 下一轮（全程不再断言行不行）
    if (-not $Quiet) { "ROUND=$round RESULT=OTHER raw=[$($attr.Raw)] keep=0" }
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

    if ($missStreak -ge $ZERO_LIGHT_LIMIT) {
        Save-PetShot "zerolight-$missStreak"
        $pg2 = Test-PetPage
        if ($pg2.Err -or -not $pg2.Ok) {
            "STOP: 连续 $missStreak 轮没出光且不在宠物升星页（raw=[$($pg2.Raw)]），截图已存"
            $exitCode = 9
            break
        }
        $zeroGuard++
        if ($zeroGuard -ge $ZERO_LIGHT_GUARD_MAX) {
            "STOP: 连续 $($missStreak * $zeroGuard) 轮以上没出光，疑似点击未生效，截图已存"
            $exitCode = 9
            break
        }
        "WARN: 连续 $missStreak 轮没出光，但仍在宠物升星页（读到的都是真实天赋名），按坏运气继续（第 $zeroGuard 次）"
        $missStreak = 0
    }
    if ($Once) { break }
}

Save-PetState $st
$elapsed = [int]$swTotal.Elapsed.TotalSeconds
"PET_END exit=$exitCode keep=$($st.keep) rounds=$($st.rounds) light=$($st.light) elapsed=${elapsed}s"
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
