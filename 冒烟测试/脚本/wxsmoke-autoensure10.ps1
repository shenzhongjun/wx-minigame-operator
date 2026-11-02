# wxsmoke-autoensure10.ps1 - 自动战斗 v2 冒烟驱动（2026-10-27 深夜，用户定版≤10次）
# 链路：第1轮 主城→wxnav-tower 全链（顺带实机验证 C 白字块断言）→ wxautoensure → 等结算
#       第2-N轮 结算页扫「再来一次」（借 wxgrind 暗红扫描带算法）→ wxautoensure → 等结算
# 弹窗：轮询中见 GOLD_DIALOG → wxpopup 分类 → REVIVE(羽毛已授权)/IDLE 点确定(700,513) 继续；
#       RELOGIN/EXTEND/UNKNOWN → 红线停机。
# 结果逐轮落盘（stdout 重定向即日志）；结束停在最后一轮结算页。
param([int]$Count = 10, [switch]$ResumeFromSettle)
$ErrorActionPreference = 'Continue'
$scripts = "C:\Users\zhouyijie\.workbuddy\plugins\marketplaces\my-experts\plugins\wx-minigame-operator\skills\wechat-minigame-automation\scripts"
. (Join-Path $scripts '_wxcommon.ps1')
if ($Count -gt 10) { $Count = 10 }   # 用户定版上限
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
function Find-RetryY {
    # 借 wxgrind 暗红按钮扫描带：BX=915±38, y225-445（设计坐标），取最高段中心下移20px
    $g = Get-ClientGeometry $hwnd
    $bmp = Get-DesignBitmap $g
    $hits = New-Object bool[] 220
    for ($i = 0; $i -lt 220; $i++) {
        $n = 0
        foreach ($dx in @(-25, 0, 25)) {
            $c = $bmp.GetPixel(915 + $dx, 225 + $i)
            if ($c.R -gt 100 -and ($c.R - $c.B) -gt 50 -and $c.G -gt 22 -and $c.G -lt 78) { $n++ }
        }
        $hits[$i] = ($n -ge 2)
    }
    $bmp.Dispose()
    $i = 0
    while ($i -lt 220) {
        if (-not $hits[$i]) { $i++; continue }
        $s = $i; $e = $i; $gap = 0; $j = $i + 1
        while ($j -lt 220) { if ($hits[$j]) { $e = $j; $gap = 0 } else { $gap++; if ($gap -gt 6) { break } }; $j++ }
        if (($e - $s + 1) -ge 10) { return (225 + $s + 20) }
        $i = $e + 1
    }
    return -1
}
function Wait-Settle([int]$timeoutSec) {
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    while ($sw.Elapsed.TotalSeconds -lt $timeoutSec) {
        $st = Get-ProbeState
        if ($st -eq "SETTLE_PAGE") { return "OK" }
        if ($st -eq "GOLD_DIALOG") {
            # 2026-10-28 修复：战斗中「提升战力」提示框（金边常驻）会令 wxprobe 误报 GOLD_DIALOG，
            # wxpopup 金钮判 NONE 属预期 → 查「再来一次」按钮可见即结算就绪；否则继续轮询。
            $pop = Invoke-Sub 'wxpopup.ps1'
            $pj = ($pop | ForEach-Object { "$_" }) -join ' '
            if ($pj -match 'POPUP_REVIVE' -or $pj -match 'POPUP_IDLE') {
                Write-Host "  popup: $pj"
                $null = Invoke-Sub 'wxclick.ps1' @('-Steps', '700:513:3000')
                continue
            }
            if ($pj -match 'POPUP_RELOGIN' -or $pj -match 'POPUP_EXTEND') {
                return "GOLD:$pj"
            }
            if ($pj -match 'POPUP_UNKNOWN') {
                # 2026-10-28：暂态弹窗（如死亡羽毛询问，几秒自关）OCR 乱码未命中即 UNKNOWN。
                # 不点任何未知钮——等 3s 重扫，自愈(变 NONE/REVIVE)则继续，连续 2 次仍 UNKNOWN 才停。
                $script:unknownN = ($script:unknownN + 1)
                if ($script:unknownN -ge 2) { return "GOLD:$pj (x2)" }
                Start-Sleep -Seconds 3
                continue
            }
            $script:unknownN = 0
            # POPUP_NONE：假信号，查结算按钮是否已在屏
            if ((Find-RetryY) -ge 0) { return "OK" }
        }
        Start-Sleep -Seconds 5
    }
    return "TIMEOUT"
}

$results = @()
for ($r = 1; $r -le $Count; $r++) {
    Write-Host "===== ROUND $r/$Count ====="
    if ($r -eq 1 -and -not $ResumeFromSettle) {
        $nav = Invoke-Sub 'wxnav-tower.ps1'
        $nav | ForEach-Object { Write-Host "  $_" }
        $navJ = $nav -join ' '
        if ($navJ -notmatch 'NAV_OK') { $results += @{ r = $r; step = 'nav'; ok = $false; detail = ($navJ -replace '\s+', ' ') }; Write-Host "ROUND1 NAV FAIL, stop"; break }
    } else {
        $fy = Find-RetryY
        if ($fy -lt 0) { $results += @{ r = $r; step = 'retry-scan'; ok = $false; detail = 'no retry btn' }; Write-Host "retry btn not found, stop"; break }
        Write-Host "  retry btn y=$fy"
        $null = Invoke-Sub 'wxclick.ps1' @('-Steps', "915:$fy`:3000")
    }
    $en = Invoke-Sub 'wxautoensure.ps1'
    $en | ForEach-Object { Write-Host "  $_" }
    $enJ = $en -join ' '
    $elapsed = -1.0; $clicks = -1
    if ($enJ -match 'AUTO_ENSURED elapsed=([\d.]+)s clicks=(\d+)') { $elapsed = [double]$Matches[1]; $clicks = [int]$Matches[2] }
    if ($enJ -notmatch 'AUTO_ENSURED') { $results += @{ r = $r; step = 'ensure'; ok = $false; detail = ($enJ -replace '\s+', ' ') }; Write-Host "ENSURE FAIL, stop"; break }
    $st = Wait-Settle 210
    if ($st -ne "OK") { $results += @{ r = $r; step = 'settle'; ok = $false; detail = $st }; Write-Host "SETTLE FAIL, stop"; break }
    $results += @{ r = $r; step = 'full'; ok = $true; elapsed = $elapsed; clicks = $clicks }
    Write-Host ("  round $r OK: ensure={0:F1}s clicks={1}" -f $elapsed, $clicks)
}
Write-Host "===== SUMMARY ====="
foreach ($x in $results) {
    if ($x.ok) { Write-Host ("round {0}: PASS ensure={1:F1}s clicks={2}" -f $x.r, $x.elapsed, $x.clicks) }
    else { Write-Host ("round {0}: FAIL at {1} detail={2}" -f $x.r, $x.step, $x.detail) }
}
$pass = @($results | Where-Object { $_.ok }).Count
Write-Host "TOTAL: $pass/$($results.Count) rounds pass (target $Count)"
