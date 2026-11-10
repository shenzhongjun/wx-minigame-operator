param(
    [ValidateSet('Diamond','Normal','Super')][string]$Kind = 'Diamond',
    [int]$Pid2 = 0,
    [string]$Img = '',
    [switch]$SkipSign
)
# wxguildsign.ps1 — 公会签到链（2026-11-10 新增，四尺寸实机验收；同日改用「页面名称区」判页面）
# 前提：当前在主城（TOWN_PAGE）。链路：
#   公会(1012,664) → [名称区确认「公会」] → 公会签到(993,193) → 档位 → 面板X(131,152) → 返回(39,86) → 主城
#
# 🚨 涉钱：Diamond 档每次真实消耗 1000 钻石（game-mechanics.md「公会签到每天固定花 1000」）；
#   每日只有第一把有效，签到后三档按钮变灰、再点无效（幂等，不重复扣钻），故不做「已签到」二次确认
#   （用户 2026-11-10 定：点得到就算签成功）。
#   Normal(1万金币) / Super(10 红票) 两档坐标由三卡等距外推，**未实测**，首次使用须截图核对。
#
# 判据（不通过即截图 + exit 9，绝不盲点）：
#   A 起点    ：Test-GsTown 为真（探针 TOWN_PAGE **且** 底部工具栏 OCR 命中）
#   B 公会页  ：wxocr -Task pagetitle 读到标题含「公会」——**唯一权威判据**
#               （探针在公会页会误报 TOWN_PAGE，不能用作判据；见 coords.md「页面名称区」）
#   C 面板    ：不做断言（面板与签到按钮都大，正常点得到；用户 2026-11-10 定）
#   D 签到结果：软断言——档位标签条灰化（R≈G≈B）即 SIGN=SIGNED，否则 SIGN=UNKNOWN 但**不中断**
#   E 末态    ：Test-GsTown 为真（与 A 同一函数、同一条件；循环内与循环后都只认它）
#
# 🚨 主城判据的三态（2026-11-10 修 bug #40）：
#   「标题不含公会」是**否定式**判据，OCR 读空/读错都算成立 → 会把「还停在公会页」判成主城。
#   所以主城一律用**肯定式**双信号：探针 TOWN_PAGE（2/3 阳性）+ 底部工具栏 OCR 命中
#   「角色/强化/冒险/背包」≥2 个。主城实测读到「角色强化冒险背包」；公会页同区只读到
#   「发布招募」（右下角招募金钮），0 命中；面板/弹窗压暗时读空，同样 0 命中 → 一律判「不是主城」。
#
# 为什么不再重试点击公会坐标：**在公会页上 (1012,664) 正好是「发布招募」**，重复点会拉起聊天+官方交流群
#   二维码层并压暗整页（2026-11-10 实测，曾被误记为「公会页自带形态」）。所以 B 段只轮询读标题，不重点。
#
# 用法：
#   实机跑链：wxguildsign.ps1 [-Kind Diamond] [-Pid2 n] [-SkipSign]
#   离线判据：wxguildsign.ps1 -Img <归一化截图.png>  → 打印 pagetitle 原文 + 档位标签条 gray/warm 占比，不点击
# 退出码：0=链路完成；1=窗口未找到；2=起点状态不符；7=前台或最小窗守卫；9=段断言失败
. (Join-Path $PSScriptRoot '_wxcommon.ps1')
. (Join-Path $PSScriptRoot '_wxcore.ps1')

# ---- 设计坐标（1138x708，运行时由 _wxcommon 换算）----
$GI_GUILD = @(1012, 664)        # 主城底部工具栏「公会」
$GI_SIGN_ENTRY = @(993, 193)    # 公会页右侧「公会签到」
$GI_PANEL_X = @(131, 152)       # 签到面板左上角 X
$GI_BACK = @(39, 86)            # 通用返回键
$GI_KIND = @{
    Diamond = @(585, 582)       # 实测✓ 2026-11-10（点后 今日签到 12→13 人、钻石 176.2万→176.1万）
    Normal  = @(363, 582)       # 未实测（三卡等距外推）
    Super   = @(807, 582)       # 未实测（三卡等距外推）
}
$GI_TITLE_KW = '公会'                   # 公会页标题关键字（pagetitle 任务已内置区域）
$GI_BTN_BOX = @(500, 566, 670, 598)     # 档位标签条（判灰化）
$GI_GRAY_MIN = 0.50                     # 灰化占比下限=签到成功（实测：已签到 220/220/220 纯灰；可点态暖黄）

# ---- 主城正判据：底部工具栏（只存在于主城）----
# 区域盖住「角色/强化/冒险/背包」四个标签，y 上沿 640 给行检测留白、下沿 695 避开画布边。
$GI_TOWN_OCR = @(760, 640, 1135, 695)
$GI_TOWN_KWS = @('角色', '强化', '冒险', '背包')   # 不用「公会」：公会页右下「发布招募」同区，会污染
$GI_TOWN_MINKW = 2                                 # 至少命中 2 个标签才算主城（单标签易被其它界面串到）

# 标签条颜色占比：gray=已签到（R≈G≈B 的中性灰）/ warm=可点击（暖黄，R 明显高于 B）
# 区域按入参给：离线跑整图时传设计坐标，实机跑 Get-DesignRegion 裁出的位图时传 0..宽-1
function Get-GsBtnTone([System.Drawing.Bitmap]$bmp, [int]$x0, [int]$y0, [int]$x1, [int]$y1) {
    Init-PxBuf $bmp
    $buf = $script:PxBuf; $st = $script:PxStride; $bp = $script:PxBpp
    $gray = 0; $warm = 0; $tot = 0
    for ($y = $y0; $y -le $y1; $y += 2) {
        $row = $y * $st
        for ($x = $x0; $x -le $x1; $x += 2) {
            $i = $row + ($x * $bp)
            $b = $buf[$i]; $g = $buf[$i + 1]; $r = $buf[$i + 2]
            $tot++
            if ([math]::Abs($r - $g) -le 8 -and [math]::Abs($g - $b) -le 8 -and $r -ge 60) { $gray++ }
            elseif (($r - $b) -ge 40 -and $r -ge 120) { $warm++ }
        }
    }
    if ($tot -eq 0) { return @{ Gray = 0; Warm = 0 } }
    return @{ Gray = [math]::Round($gray / $tot, 3); Warm = [math]::Round($warm / $tot, 3) }
}

# ---- 离线诊断：对归一化截图跑名称区 + 档位标签条 + 主城工具栏，不碰窗口 ----
if ($Img -ne '') {
    if (-not (Test-Path $Img)) { "ERR: image not found ($Img)"; exit 2 }
    $oDiag = Invoke-WxOcr -Img $Img -Task pagetitle
    $oBarDiag = Invoke-WxOcr -Img $Img -X0 $GI_TOWN_OCR[0] -Y0 $GI_TOWN_OCR[1] -X1 $GI_TOWN_OCR[2] -Y1 $GI_TOWN_OCR[3] -F 16
    $barDiag = "$($oBarDiag.Raw)"
    $hitsDiag = 0
    foreach ($k in $GI_TOWN_KWS) { if (Test-WxKwHit $barDiag $k) { $hitsDiag++ } }
    $bmpDiag = New-Object System.Drawing.Bitmap $Img
    $tone = Get-GsBtnTone $bmpDiag $GI_BTN_BOX[0] $GI_BTN_BOX[1] $GI_BTN_BOX[2] $GI_BTN_BOX[3]
    $bmpDiag.Dispose()
    "IMGREPORT pagetitle=[$($oDiag.Raw)] bar=[$barDiag] hits=$hitsDiag townbar=$($hitsDiag -ge $GI_TOWN_MINKW) gray=$($tone.Gray) warm=$($tone.Warm) ($Img)"
    exit 0
}

$hwnd = Find-GameWindow -Pid2 $Pid2
if ($hwnd -eq [IntPtr]::Zero) { "ERR: window not found (pid=$Pid2)"; exit 1 }
[WXCommon]::SetForegroundWindow($hwnd) | Out-Null
Start-Sleep -Milliseconds 400
if (-not (Confirm-WxForeground $hwnd)) { "ERR: game not foreground (拉回重试后仍不在前台)，拒绝导航"; exit 7 }
$geo = Get-ClientGeometry $hwnd
if (-not (Test-WxMinClientW $geo.W)) { "ERR: window too small ($($geo.W)x$($geo.H))，拒绝导航"; exit 7 }
"client=$($geo.W)x$($geo.H) origin=$($geo.OX),$($geo.OY) scale=$([math]::Round($geo.S,4))"

$shotPath = "$env:TEMP\wx-verify\guildsign_fail.png"

function Invoke-GsClick([int]$x, [int]$y, [int]$delayMs) {
    # 每段点击前重读几何：缩放/挪窗后换算必须用最新 origin/scale
    $gLive = Get-ClientGeometry $hwnd
    $pt = ConvertTo-ScreenPoint $gLive $x $y
    Start-Sleep -Milliseconds 250
    [WXCommon]::SetCursorPos($pt.X, $pt.Y) | Out-Null
    Start-Sleep -Milliseconds 100
    [WXCommon]::mouse_event(0x0002, 0, 0, 0, [UIntPtr]::Zero)
    Start-Sleep -Milliseconds 60
    [WXCommon]::mouse_event(0x0004, 0, 0, 0, [UIntPtr]::Zero)
    "click $x,$y -> $($pt.X),$($pt.Y)"
    Start-Sleep -Milliseconds $delayMs
}
function Get-GsTitle() {
    $oTitle = Invoke-WxOcr -Pid2 $Pid2 -Task pagetitle
    return @{ Raw = "$($oTitle.Raw)"; IsGuild = (Test-WxKwHit "$($oTitle.Raw)" $GI_TITLE_KW) }
}

# 主城判定（A/E 段唯一入口，肯定式双信号）
# 返回 IsTown 的同时把三路证据都带出来，失败日志能直接看出是「探针不是主城」还是「工具栏没命中/读空」。
function Test-GsTown() {
    $st = (Invoke-WxProbe -Pid2 $Pid2).State
    $oBar = Invoke-WxOcr -Pid2 $Pid2 -X0 $GI_TOWN_OCR[0] -Y0 $GI_TOWN_OCR[1] -X1 $GI_TOWN_OCR[2] -Y1 $GI_TOWN_OCR[3] -F 16
    $bar = "$($oBar.Raw)"
    $hits = 0
    foreach ($k in $GI_TOWN_KWS) { if (Test-WxKwHit $bar $k) { $hits++ } }
    return @{
        IsTown = ($st -eq 'TOWN_PAGE' -and $hits -ge $GI_TOWN_MINKW)
        State  = $st
        Bar    = $bar
        Hits   = $hits
        Err    = "$($oBar.Err)"
    }
}
function Stop-GsFail([string]$step, [string]$detail) {
    "GUILD_SIGN_FAIL: $step ($detail)"
    & "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot\wxshot.ps1" -Out $shotPath -Pid2 $Pid2 | Select-Object -Last 1
    "fail screenshot=$shotPath"
    exit 9
}

# --- A段：起点必须是主城（探针 + 底部工具栏 OCR，双信号）---
$vA = Test-GsTown
"START state=$($vA.State) bar=[$($vA.Bar)] hits=$($vA.Hits) town=$($vA.IsTown)"
if (-not $vA.IsTown) {
    $whyA = if ($vA.State -ne 'TOWN_PAGE') { "探针 state=$($vA.State)" }
            elseif ($vA.Err -ne '') { "工具栏 OCR 失败：$($vA.Err)" }
            else { "工具栏 OCR 未命中/读空（hits=$($vA.Hits) bar=[$($vA.Bar)]）" }
    "ERR: 起点不是主城（$whyA），请先回城再跑"; exit 2
}

# --- B段：点公会 → 名称区确认「公会」（只读标题，绝不重点该坐标）---
Invoke-GsClick $GI_GUILD[0] $GI_GUILD[1] 2600
$tB = Get-GsTitle
if (-not $tB.IsGuild) {
    Start-Sleep -Milliseconds 1200                       # 转场未完全结束时补读一次，仍不重点
    $tB = Get-GsTitle
}
"GUILD_PAGE title=[$($tB.Raw)] ok=$($tB.IsGuild)"
if (-not $tB.IsGuild) { Stop-GsFail 'B 公会页' "名称区未读到「公会」(raw=$($tB.Raw))，未做任何签到点击" }

# --- C段：点公会签到（面板与按钮都大，不做面板断言）---
Invoke-GsClick $GI_SIGN_ENTRY[0] $GI_SIGN_ENTRY[1] 2600

# --- D段：点档位（面板已开；灰按钮点击无效=幂等）---
if ($SkipSign) {
    "SIGN skipped"
} else {
    $kPos = $GI_KIND[$Kind]
    Invoke-GsClick $kPos[0] $kPos[1] 2000
    "SIGN click kind=$Kind at $($kPos[0]),$($kPos[1])"
}

# --- D2段：软断言——档位标签条灰化即签到成功；判不出就只报 UNKNOWN，不中断 ---
$signVerdict = 'UNKNOWN'
if (-not $SkipSign) {
    $bmpBtn = Get-DesignRegion (Get-ClientGeometry $hwnd) $GI_BTN_BOX[0] $GI_BTN_BOX[1] $GI_BTN_BOX[2] $GI_BTN_BOX[3]
    $toneNow = Get-GsBtnTone $bmpBtn 0 0 ($bmpBtn.Width - 1) ($bmpBtn.Height - 1)
    $bmpBtn.Dispose()
    if ($toneNow.Gray -ge $GI_GRAY_MIN) { $signVerdict = 'SIGNED' }
    "SIGN_STATE $signVerdict gray=$($toneNow.Gray) warm=$($toneNow.Warm)"
}

# --- E段：关面板（X）→ 返回，直到主城（次数不写死；面板开着时首次返回只关面板）---
Invoke-GsClick $GI_PANEL_X[0] $GI_PANEL_X[1] 1400
# 末态判据与循环内判据**必须同一个**（bug #40：曾经循环看双条件、循环后只看探针，
# 加上「标题读空≠不是公会页」，仍会假报 OK）。这里只认 $okTown，它只由 Test-GsTown 置真。
$okTown = $false
$vE = $null
for ($iBack = 1; $iBack -le 3; $iBack++) {
    Invoke-GsClick $GI_BACK[0] $GI_BACK[1] 2200
    $vE = Test-GsTown
    $tE = Get-GsTitle
    "  back#$iBack state=$($vE.State) bar=[$($vE.Bar)] hits=$($vE.Hits) title=[$($tE.Raw)] town=$($vE.IsTown)"
    if ($vE.IsTown) { $okTown = $true; break }
}
"RETURN state=$($vE.State) bar=[$($vE.Bar)] hits=$($vE.Hits) town=$okTown title=[$((Get-GsTitle).Raw)]"
if (-not $okTown) {
    $whyE = if ($vE.State -ne 'TOWN_PAGE') { "探针 state=$($vE.State)" }
            elseif ($vE.Err -ne '') { "工具栏 OCR 失败：$($vE.Err)" }
            else { "工具栏 OCR 未命中/读空（hits=$($vE.Hits) bar=[$($vE.Bar)]），无法确认已回主城" }
    Stop-GsFail 'E 回城' "返回 3 次后仍未确认主城（$whyE）"
}

"GUILD_SIGN_OK kind=$Kind sign=$signVerdict skipSign=$($SkipSign.IsPresent)"
exit 0
