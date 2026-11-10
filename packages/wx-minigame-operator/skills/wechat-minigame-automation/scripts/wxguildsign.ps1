param(
    [ValidateSet('Diamond','Normal','Super')][string]$Kind = 'Diamond',
    [int]$Pid2 = 0,
    [string]$Img = '',
    [string]$Region = '',
    [switch]$SkipSign
)
# wxguildsign.ps1 — 公会签到链（2026-11-10 新增；五尺寸实机冒烟验收）
# 前提：当前在主城（TOWN_PAGE）。链路：
#   公会(1012,664) → 公会签到(993,193) → 签到档位 → 面板 X(131,152) → 返回(39,86) → 主城
#
# 🚨 涉钱：Diamond 档每次真实消耗 1000 钻石（game-mechanics.md「公会签到每天固定花 1000」）；
#   每日只有第一把有效，签到后三档按钮变灰、再点无效（幂等，不重复扣钻），故本脚本不做「已签到」二次确认
#   （用户 2026-11-10 定：点得到就算签成功）。
#   Normal(1万金币) / Super(10 红票) 两档坐标由三卡等距外推，**未实测**，首次使用须截图核对。
#
# 判据（每段后断言，不过即截图 + exit 9，绝不盲点；面板判据是「点档位」前的最后一道闸）：
#   A 起点  ：探针 TOWN_PAGE
#   B 公会页：OCR 区域 (860,165)-(1120,230) F=14 命中「公会签到」，或探针不再是 TOWN_PAGE——两者任一即认
#             （⚠️ 只有单一信号会误判：1000×624 下探针把公会页顶栏货币金标+红色公会旗帜判成主城三探针，
#               在公会页上返回 TOWN_PAGE，2026-11-10 实测；反过来公会页带二维码弹窗时右列被压暗、OCR 全 MISS）
#   C 面板  ：OCR 区域 (300,200)-(760,270) F=14 命中「今日签到」；MISS 则重点一次「公会签到」再判，仍 MISS 即停
#   D 关闭  ：点 X 后同区 OCR 不再命中「今日签到」
#   E 末态  ：返回键点一次后探针 TOWN_PAGE
#
# 判据为什么是 OCR 不是像素：公会页有三种形态（无聊天 / 聊天面板展开 / 聊天+官方交流群二维码弹窗），
#   后两种会把左半屏横幅压暗或盖住，任何「红色横幅占比」判据都会误判（2026-11-10 实测打到 0.002）；
#   而「今日签到」这行字只在面板里出现，主城/公会页/二维码形态全部 MISS，五尺寸（1000/1024/1138/1252/1400）实测稳定。
#   ⚠️ OCR 区域不能太窄：窄框会切掉字头导致 EMPTY，1400 尺寸下 (340,220)-(600,270) 读空、加宽到本区域即命中。
#
# 用法：
#   实机跑链：wxguildsign.ps1 [-Kind Diamond] [-Pid2 n] [-SkipSign]
#   离线判据：wxguildsign.ps1 -Img <归一化截图.png> [-Region x0,y0,x1,y1]  → 打印 red/dark/gold 占比，不点击
# 退出码：0=链路完成；1=窗口未找到；2=起点/末态状态不符；7=前台或最小窗守卫；9=段断言失败
. (Join-Path $PSScriptRoot '_wxcommon.ps1')
. (Join-Path $PSScriptRoot '_wxcore.ps1')

# ---- 设计坐标（1138x708，运行时由 _wxcommon 换算）----
$GI_GUILD = @(1012, 664)        # 主城底部工具栏「公会」
$GI_SIGN_ENTRY = @(993, 193)    # 公会页右侧「公会签到」
$GI_PANEL_X = @(131, 152)       # 签到面板左上角 X（2026-11-10 裁剪放大标定）
$GI_BACK = @(39, 86)            # 通用返回键（面板关闭后点一次即回主城）
$GI_KIND = @{
    Diamond = @(585, 582)       # 实测✓ 2026-11-10（点后 今日签到 12→13 人、钻石 176.2万→176.1万）
    Normal  = @(363, 582)       # 未实测（三卡等距外推）
    Super   = @(807, 582)       # 未实测（三卡等距外推）
}
# 面板判据：OCR 区域 + 关键字（区域取宽，窄框会切字读空）
$GI_PANEL_OCR = @(300, 200, 760, 270)
$GI_PANEL_KW = '今日签到'
# 公会页判据：OCR 区域 + 关键字（右列「公会签到」按钮标签）
$GI_GUILD_OCR = @(860, 165, 1120, 230)
$GI_GUILD_KW = '公会签到'
$GI_REGION = @(250, 180, 420, 390)   # 离线诊断默认区域

# 区域占比（走 _wxcommon 的 LockBits 缓冲，逐像素 GetPixel 会慢 20 倍）
function Get-GsRatio([System.Drawing.Bitmap]$bmp, [int]$x0, [int]$y0, [int]$x1, [int]$y1, [string]$pred) {
    Init-PxBuf $bmp
    $buf = $script:PxBuf; $st = $script:PxStride; $bp = $script:PxBpp
    $n = 0; $tot = 0
    for ($y = $y0; $y -le $y1; $y += 2) {
        $row = $y * $st
        for ($x = $x0; $x -le $x1; $x += 2) {
            $i = $row + ($x * $bp)
            $b = $buf[$i]; $g = $buf[$i + 1]; $r = $buf[$i + 2]
            $tot++
            if ($pred -eq 'red') {
                if ($r -ge 75 -and ($r - $g) -ge 45 -and $b -le 80) { $n++ }
            } elseif ($pred -eq 'dark') {
                if ($r -lt 80 -and $g -lt 80 -and $b -lt 80 -and [math]::Abs($r - $g) -lt 18) { $n++ }
            } elseif ($pred -eq 'gold') {
                if ($r -gt 200 -and $g -gt 140 -and $b -lt 110 -and ($r - $b) -gt 90) { $n++ }
            }
        }
    }
    if ($tot -eq 0) { return 0 }
    return [math]::Round($n / $tot, 3)
}

# ---- 离线诊断：对归一化截图跑颜色占比，不碰窗口（回归/调阈值用）----
if ($Img -ne '') {
    if (-not (Test-Path $Img)) { "ERR: image not found ($Img)"; exit 2 }
    $rg = $GI_REGION
    if ($Region -ne '') {
        $parts = $Region.Split(',')
        if ($parts.Length -ne 4) { "ERR: -Region 需 x0,y0,x1,y1"; exit 2 }
        $rg = @([int]$parts[0], [int]$parts[1], [int]$parts[2], [int]$parts[3])
    }
    $bmp = New-Object System.Drawing.Bitmap $Img
    $r = Get-GsRatio $bmp $rg[0] $rg[1] $rg[2] $rg[3] 'red'
    $d = Get-GsRatio $bmp $rg[0] $rg[1] $rg[2] $rg[3] 'dark'
    $gd = Get-GsRatio $bmp $rg[0] $rg[1] $rg[2] $rg[3] 'gold'
    $bmp.Dispose()
    "IMGREPORT region=$($rg -join ',') red=$r dark=$d gold=$gd ($Img)"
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

$shot = "$env:TEMP\wx-verify\guildsign_fail.png"

function Invoke-GsClick([int]$x, [int]$y, [int]$delayMs) {
    # 每段点击前重读几何：缩放/挪窗后换算必须用最新 origin/scale
    $g = Get-ClientGeometry $hwnd
    $p = ConvertTo-ScreenPoint $g $x $y
    Start-Sleep -Milliseconds 250
    [WXCommon]::SetCursorPos($p.X, $p.Y) | Out-Null
    Start-Sleep -Milliseconds 100
    [WXCommon]::mouse_event(0x0002, 0, 0, 0, [UIntPtr]::Zero)
    Start-Sleep -Milliseconds 60
    [WXCommon]::mouse_event(0x0004, 0, 0, 0, [UIntPtr]::Zero)
    "click $x,$y -> $($p.X),$($p.Y)"
    Start-Sleep -Milliseconds $delayMs
}
# 面板判据：OCR 读「今日签到」。命中=面板在；读不出或读出别的=MISS
function Test-GsPanel() {
    $o = Invoke-WxOcr -Pid2 $Pid2 -X0 $GI_PANEL_OCR[0] -Y0 $GI_PANEL_OCR[1] -X1 $GI_PANEL_OCR[2] -Y1 $GI_PANEL_OCR[3] -F 14
    if ($o.Err) { return @{ Hit = $false; Raw = "ERR:$($o.Err)" } }
    $raw = "$($o.Raw)"
    return @{ Hit = (Test-WxKwHit $raw $GI_PANEL_KW); Raw = $raw }
}
# 公会页判据：OCR 读到右列「公会签到」=HIT；否则退到「探针非主城」。
# 两信号为什么都要：1000×624 下探针会在公会页误报 TOWN_PAGE（顶栏金标+红旗帜撞主城三探针）；
#   公会页带二维码弹窗时右列被压暗、OCR 全 MISS（2026-11-10 两现象均实测）。
function Test-GsGuildPage() {
    $o = Invoke-WxOcr -Pid2 $Pid2 -X0 $GI_GUILD_OCR[0] -Y0 $GI_GUILD_OCR[1] -X1 $GI_GUILD_OCR[2] -Y1 $GI_GUILD_OCR[3] -F 14
    $raw = "$($o.Raw)"
    $hit = (-not $o.Err) -and (Test-WxKwHit $raw $GI_GUILD_KW)
    $st = (Invoke-WxProbe -Pid2 $Pid2).State
    return @{ Ok = ($hit -or ($st -ne 'TOWN_PAGE')); Ocr = $hit; State = $st; Raw = $raw }
}
function Stop-GsFail([string]$step, [string]$detail) {
    "GUILD_SIGN_FAIL: $step ($detail)"
    & "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot\wxshot.ps1" -Out $shot -Pid2 $Pid2 | Select-Object -Last 1
    "fail screenshot=$shot"
    exit 9
}

# --- A段：起点必须是主城（公会按钮只在主城底部工具栏存在）---
$st = (Invoke-WxProbe -Pid2 $Pid2).State
"START state=$st"
if ($st -ne 'TOWN_PAGE') { "ERR: 起点不是主城（state=$st），请先回城再跑"; exit 2 }

# --- B段：主城 → 公会页（双信号：OCR「公会签到」或 探针非主城）---
Invoke-GsClick $GI_GUILD[0] $GI_GUILD[1] 2200
$b = Test-GsGuildPage
if (-not $b.Ok) {
    Invoke-GsClick $GI_GUILD[0] $GI_GUILD[1] 2200   # 重试一次（转场时首点可能被吞）
    $b = Test-GsGuildPage
}
"GUILD_PAGE ok=$($b.Ok) ocr=$($b.Ocr) probe=$($b.State) raw=[$($b.Raw)]"
if (-not $b.Ok) { Stop-GsFail 'B 公会页' "OCR 未读到「公会签到」且探针仍报主城，公会按钮没命中" }

# --- C段：公会页 → 签到面板（面板是「点档位」前的最后一道闸）---
Invoke-GsClick $GI_SIGN_ENTRY[0] $GI_SIGN_ENTRY[1] 2200
$c = Test-GsPanel
if (-not $c.Hit) {
    Invoke-GsClick $GI_SIGN_ENTRY[0] $GI_SIGN_ENTRY[1] 2200   # 重试一次（转场/广告位残留时首点可能被吞）
    $c = Test-GsPanel
}
"PANEL_OPEN hit=$($c.Hit) raw=[$($c.Raw)]"
if (-not $c.Hit) { Stop-GsFail 'C 签到面板' "OCR 未读到「今日签到」，面板没开，未点任何档位" }

# --- 签到档位：面板已确认打开才点（灰按钮点击无效=幂等，不重复扣钻）---
if ($SkipSign) {
    "SIGN skipped"
} else {
    $k = $GI_KIND[$Kind]
    Invoke-GsClick $k[0] $k[1] 2000
    "SIGN click kind=$Kind at $($k[0]),$($k[1])"
}

# --- D段：点面板 X 关面板，OCR 不再命中「今日签到」---
Invoke-GsClick $GI_PANEL_X[0] $GI_PANEL_X[1] 1600
$d = Test-GsPanel
"PANEL_CLOSED hit=$($d.Hit) raw=[$($d.Raw)]"
if ($d.Hit) { Stop-GsFail 'D 关面板' "OCR 仍读到「今日签到」，X 没关掉面板" }

# --- E段：返回键点一次 → 主城（探针 TOWN_PAGE 且「公会签到」不再命中；只看探针会被公会页误报骗过）---
Invoke-GsClick $GI_BACK[0] $GI_BACK[1] 2200
$stE = (Invoke-WxProbe -Pid2 $Pid2).State
$oE = Invoke-WxOcr -Pid2 $Pid2 -X0 $GI_GUILD_OCR[0] -Y0 $GI_GUILD_OCR[1] -X1 $GI_GUILD_OCR[2] -Y1 $GI_GUILD_OCR[3] -F 14
$gE = (-not $oE.Err) -and (Test-WxKwHit "$($oE.Raw)" $GI_GUILD_KW)
if ($stE -ne 'TOWN_PAGE' -or $gE) {
    Start-Sleep -Milliseconds 1200
    $stE = (Invoke-WxProbe -Pid2 $Pid2).State
    $oE = Invoke-WxOcr -Pid2 $Pid2 -X0 $GI_GUILD_OCR[0] -Y0 $GI_GUILD_OCR[1] -X1 $GI_GUILD_OCR[2] -Y1 $GI_GUILD_OCR[3] -F 14
    $gE = (-not $oE.Err) -and (Test-WxKwHit "$($oE.Raw)" $GI_GUILD_KW)
}
"RETURN state=$stE guildOcr=$gE raw=[$($oE.Raw)]"
if ($stE -ne 'TOWN_PAGE' -or $gE) { Stop-GsFail 'E 回城' "state=$stE guildOcr=$gE（返回键点一次未回城）" }

"GUILD_SIGN_OK kind=$Kind skipSign=$($SkipSign.IsPresent)"
exit 0
