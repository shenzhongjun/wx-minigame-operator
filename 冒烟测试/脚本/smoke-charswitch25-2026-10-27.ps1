# smoke-charswitch25-2026-10-27.ps1 - 角色切换扩展冒烟（2026-10-27 14:1x 用户下达）
# 任务：随机 1-6 共 25 个数（固定种子可复现，全序列打印），依次选角->开始游戏->进主城->下一个。
# 机制（全部沿用已实证组件）：
#   - 主城->选角页：点 (196,179)（红框中心定版），wxocr charsel 确认
#   - 屏号判定：wxocr scr1/scr2（wxsmoke-charsel 50/50 实证）；5/6 卡在第二屏 (138/421,370)，
#     切屏 (139,536)/(138,180)，切屏后 OCR 复核屏号，不符即 STOP
#   - 选卡：幂等双击；开始游戏 (1018,634)；主城确认 wxocr town（唯一终态判据，身份确认已销项勿提）
#   - 挂机弹窗（无操作约5分钟，本轮点击密集预计不触发；保险起见）：town 检查失败时
#     wxprobe GOLD_DIALOG -> wxpopup 分类 POPUP_IDLE -> wxlogin -Char t 恢复路径
#   - 任何异常立即 STOP，绝不第三次重试（熔断纪律）
# 用法: powershell -NoProfile -ExecutionPolicy Bypass -File smoke-charswitch25-2026-10-27.ps1 [-Count 25] [-Seed 20261027]
param([int]$Count = 25, [int]$Seed = 20261027, [int]$Pid2 = 0, [int]$Start = 1, [int]$End = 0)
if ($End -le 0) { $End = $Count }
$scripts = 'C:\Users\zhouyijie\.workbuddy\plugins\marketplaces\my-experts\plugins\wx-minigame-operator\skills\wechat-minigame-automation\scripts'
$scr1Cards = @{ 1 = "138:342"; 2 = "421:342"; 3 = "704:340"; 4 = "987:340" }
$scr2Cards = @{ 5 = "138:370"; 6 = "421:370" }

function Invoke-Wx([string]$name, [string]$args2 = "") {
    $out = & powershell -NoProfile -ExecutionPolicy Bypass -File "$scripts\$name" $args2.Split(" ") 2>&1
    return (($out | ForEach-Object { "$_" }) -join ' ')
}
function Test-OcrPoll([string]$task, [int]$times = 8) {
    for ($i = 1; $i -le $times; $i++) {
        Start-Sleep -Seconds 2
        $line = Invoke-Wx "wxocr.ps1" "-Task $task"
        if ($line -match "OCR=$task=HIT") { return $true }
        if ($line -match 'ERR:') { return $false }
    }
    return $false
}
function Get-ScreenNo {
    if ((Invoke-Wx "wxocr.ps1" "-Task scr1") -match 'OCR=scr1=HIT') { return 1 }
    if ((Invoke-Wx "wxocr.ps1" "-Task scr2") -match 'OCR=scr2=HIT') { return 2 }
    return 0
}

# ---- 随机序列（固定种子，全序列打印供比对）----
$rng = [System.Random]::new($Seed)
$seq = @(1..$Count | ForEach-Object { 1 + $rng.Next(6) })
Write-Output ("SEQ: " + ($seq -join ','))
Write-Output "seed=$Seed count=$Count"

$swAll = [System.Diagnostics.Stopwatch]::StartNew()
$results = @()
for ($i = ($Start - 1); $i -lt $End; $i++) {
    $t = $seq[$i]
    "ROUND $($i+1)/$Count BEGIN target=char$t"
    # 1) 主城守卫（上一轮应已回主城）
    $town = Invoke-Wx "wxocr.ps1" "-Task town"
    if ($town -notmatch 'OCR=town=HIT') {
        $probe = Invoke-Wx "wxprobe.ps1"
        if ($probe -match 'STATE=GOLD_DIALOG') {
            $pop = Invoke-Wx "wxpopup.ps1"
            "popup: $pop"
            if ($pop -match 'POPUP=POPUP_IDLE') {
                $r = Invoke-Wx "wxlogin.ps1" "-Char $t"
                "wxlogin: $r"
                if ($r -match 'town_ocr=HIT') { $results += "r$($i+1)t${t}=PASS(recovery)"; "ROUND $($i+1) PASS (recovery)"; continue }
            }
        }
        "STOP r$($i+1): not in town, no idle popup (probe=$probe)"
        $results += "r$($i+1)=STOP"; break
    }
    # 2) 进选角页
    $null = Invoke-Wx "wxclick.ps1" "-Steps 196:179:2500"
    if (-not (Test-OcrPoll "charsel")) { "STOP r$($i+1): charsel not confirmed"; $results += "r$($i+1)=STOP"; break }
    # 3) 屏号判定与切换（5/6 在第二屏）
    $needScr = 1; if ($t -ge 5) { $needScr = 2 }
    $scr = Get-ScreenNo
    if ($scr -eq 0) { "STOP r$($i+1): screen OCR failed"; $results += "r$($i+1)=STOP"; break }
    if ($scr -ne $needScr) {
        $sx = 139; $sy = 536; if ($needScr -eq 1) { $sx = 138; $sy = 180 }
        $null = Invoke-Wx "wxclick.ps1" "-Steps ${sx}:${sy}:900"
        $chk = Get-ScreenNo
        if ($chk -ne $needScr) { "STOP r$($i+1): after switch expect scr$needScr got scr$chk"; $results += "r$($i+1)=STOP"; break }
        $scr = $chk
    }
    # 4) 幂等双击选卡
    $c = $scr1Cards[$t]; if ($needScr -eq 2) { $c = $scr2Cards[$t] }
    $null = Invoke-Wx "wxclick.ps1" "-Steps $c`:400"
    $null = Invoke-Wx "wxclick.ps1" "-Steps $c`:600"
    # 5) 开始游戏 -> 主城
    $null = Invoke-Wx "wxclick.ps1" "-Steps 1018:634:5000"
    if (Test-OcrPoll "town") { $results += "r$($i+1)t${t}=PASS"; "ROUND $($i+1) PASS (scr$scr)" }
    else { "STOP r$($i+1): town not confirmed after start"; $results += "r$($i+1)=STOP"; break }
}
$elapsed = [int]$swAll.Elapsed.TotalSeconds
$passes = @($results | Where-Object { $_ -match 'PASS' }).Count
"SUMMARY: " + ($results -join ' ')
"elapsed=${elapsed}s passes=$passes"
"DONE"
