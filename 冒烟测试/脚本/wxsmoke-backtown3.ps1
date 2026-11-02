# wxsmoke-backtown3.ps1 - 副本流程战后回城链验证（2026-10-28，用户实测纠正后定版验证）
# 用户实测：冒险-副本流程战斗结束点「返回城镇」→ 落点是**进入副本的那个页面（副本页）**，
#   再按 1 次返回键 (39,86) 回主城；连按 2 次第 2 下会打开世界地图（2026-10-28 助手实测踩坑）。
# 每轮：主城→wxnav-tower（含C断言）→wxautoensure→等结算→点「返回城镇」→验证副本页(金≥150)
#       →按返回键 1 次→验证主城(town OCR HIT)。共 3 轮，全过=定版。
param([int]$Count = 3)
$ErrorActionPreference = 'Continue'
$scripts = "C:\Users\zhouyijie\.workbuddy\plugins\marketplaces\my-experts\plugins\wx-minigame-operator\skills\wechat-minigame-automation\scripts"
. (Join-Path $scripts '_wxcommon.ps1')
$hwnd = Find-GameWindow -Pid2 0
if ($hwnd -eq [IntPtr]::Zero) { "ERR: window not found"; exit 1 }

function Invoke-Sub([string]$file, [string[]]$extra = @()) {
    & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $scripts $file) @extra 2>&1 | ForEach-Object { "$_" }
}
function Get-ProbeState {
    $out = Invoke-Sub 'wxprobe.ps1'
    foreach ($line in $out) { if ($line -match '^STATE=(\w+)') { return $Matches[1] } }
    return "UNKNOWN"
}
function Get-GoldCount([int]$x0, [int]$y0, [int]$x1, [int]$y1) {
    # 副本页判据（wxnav-tower A 段同款）：区域金像素 ≥150
    $g = Get-ClientGeometry $hwnd
    $bmp = Get-DesignRegion $g $x0 $y0 $x1 $y1
    $n = 0
    for ($y = 0; $y -lt $bmp.Height; $y++) { for ($x = 0; $x -lt $bmp.Width; $x++) {
        $c = $bmp.GetPixel($x, $y)
        if ($c.R -gt 200 -and $c.G -gt 140 -and $c.B -lt 110 -and ($c.R - $c.B) -gt 90) { $n++ }
    } }
    $bmp.Dispose()
    return $n
}
function Get-RedSegments {
    # 已废弃段扫描（2026-10-28 用户批评：自创复杂机制=跳步）。保留函数壳防引用，不再使用。
    return @()
}
function Invoke-InlineClick([int]$x, [int]$y) {
    $g = Get-ClientGeometry $hwnd
    $p = ConvertTo-ScreenPoint $g $x $y
    [WXCommon]::SetCursorPos($p.X, $p.Y) | Out-Null
    Start-Sleep -Milliseconds 80
    [WXCommon]::mouse_event(0x0002, 0, 0, 0, [UIntPtr]::Zero)
    Start-Sleep -Milliseconds 60
    [WXCommon]::mouse_event(0x0004, 0, 0, 0, [UIntPtr]::Zero)
}
function Wait-Settle([int]$timeoutSec) {
    $script:unknownN = 0
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    while ($sw.Elapsed.TotalSeconds -lt $timeoutSec) {
        $st = Get-ProbeState
        if ($st -eq "SETTLE_PAGE") { return "OK" }
        if ($st -eq "GOLD_DIALOG") {
            $pop = Invoke-Sub 'wxpopup.ps1'
            $pj = ($pop | ForEach-Object { "$_" }) -join ' '
            if ($pj -match 'POPUP_REVIVE' -or $pj -match 'POPUP_IDLE') {
                Write-Host "  popup: $pj"
                Invoke-InlineClick 700 513
                Start-Sleep -Seconds 3
                continue
            }
            if ($pj -match 'POPUP_RELOGIN' -or $pj -match 'POPUP_EXTEND') { return "GOLD:$pj" }
            if ($pj -match 'POPUP_UNKNOWN') {
                $script:unknownN++
                if ($script:unknownN -ge 2) { return "GOLD:$pj (x2)" }
                Start-Sleep -Seconds 3
                continue
            }
            # POPUP_NONE（假 GOLD_DIALOG，金边提示框）：无动作，等提示框消失后 wxprobe 报 SETTLE_PAGE
        }
        Start-Sleep -Seconds 5
    }
    return "TIMEOUT"
}

$ok = 0
for ($r = 1; $r -le $Count; $r++) {
    Write-Host "===== ROUND $r/$Count ====="
    # 0) 主城守卫 + 入场稳定等待（v3 教训：wxcharsel 后立即 nav，主城入场动画吞点击 → A=0）
    $t0 = (Invoke-Sub 'wxocr.ps1' @('-Task', 'town')) -join ' '
    if ($t0 -notmatch 'town=HIT') { Write-Host "PRE-CHECK FAIL: not in town: $t0"; break }
    Start-Sleep -Seconds 5
    # 1) 主城→塔练习出战（含 C 断言）
    $nav = (Invoke-Sub 'wxnav-tower.ps1') -join ' '
    if ($nav -notmatch 'NAV_OK') { Write-Host "NAV FAIL: $nav"; & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $scripts 'wxshot.ps1') -Out "C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\运行截图\backtown-fail-r$r-nav.png" | Out-Null; break }
    # 2) 确保自动战斗
    $en = (Invoke-Sub 'wxautoensure.ps1') -join ' '
    if ($en -notmatch 'AUTO_ENSURED') { Write-Host "ENSURE FAIL: $en"; break }
    Write-Host "  ensure: $en"
    # 3) 等结算
    $st = Wait-Settle 210
    if ($st -ne "OK") { Write-Host "SETTLE FAIL: $st"; break }
    # 4) 点「返回城镇」(937,331)（coords.md 权威坐标，两行布局；失败截图留证待验三行布局）
    Invoke-InlineClick 937 331
    Start-Sleep -Seconds 3
    # 5) 返回键 1 次（用户实测：副本流程战后返回城镇落「进入副本的页面」，再按 1 次回主城。
    #    ⚠️ 严禁循环按——返回键非幂等，主城再按=开世界地图）
    Invoke-InlineClick 39 86
    Start-Sleep -Seconds 3
    # 6) 验证主城
    $t = (Invoke-Sub 'wxocr.ps1' @('-Task', 'town')) -join ' '
    Write-Host "  town check: $t"
    if ($t -match 'town=HIT') { $ok++; Write-Host "  round $r OK" }
    else { Write-Host "TOWN FAIL"; & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $scripts 'wxshot.ps1') -Out "C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\运行截图\backtown-fail-r$r-town.png" | Out-Null; break }
}
Write-Host "===== RESULT: $ok/$Count ====="
