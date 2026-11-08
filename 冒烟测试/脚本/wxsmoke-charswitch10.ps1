param([int]$Count = 10, [int]$Seed = 0, [string]$SeqList = "")
# wxsmoke-charswitch10.ps1 - 整链角色切换随机冒烟（2026-10-27 17:0x，用户下达）
# 来源：smoke-charswitch-2026-10-27.ps1（3/3 通过件）扩展版，非从头写。改动四处：
#   1) 轮次=随机 1-6 共 -Count 轮（默认 10，-Seed 可复现），SEQ 全序列打印供目验
#   2) 卡表扩到 1-6：5/6 在第二屏——进 charsel 后先 scr1w/scr2w 判屏，必要时
#      (139,536)/(138,180) 切屏并 OCR 复核（与 wxsmoke-charsel10 同一套宽判据）
#   3) 每轮整链：主城守卫(town OCR) -> 点选角(196,179) -> charsel OCR -> 判屏/切屏 ->
#      幂等双击目标卡 -> 开始游戏(1018,634) -> town OCR 确认
#   4) 起始态自适应：主城->点选角；已在选角页->直接选卡；不在两者->挂机弹窗恢复
#      (wxprobe GOLD_DIALOG + wxpopup POPUP_IDLE -> wxlogin 到选角页即止，选卡由本链继续) / 其余 STOP
# 守卫：wxclick 内置前台守卫（2026-10-27 升级版：log 留痕 + 拉回重试 2 次）。
# 边界：7/8 锁槽坐标不在表内，结构上碰不到；任何异常立即 STOP（铁律）。
$scripts = 'C:\Users\zhouyijie\.workbuddy\plugins\marketplaces\my-experts\plugins\wx-minigame-operator\skills\wechat-minigame-automation\scripts'
$scr1Cards = @{ 1 = "138:342"; 2 = "421:342"; 3 = "704:340"; 4 = "987:340" }
$scr2Cards = @{ 5 = "138:370"; 6 = "421:370" }

function Invoke-Wx([string]$name, [string]$args2 = "") {
    $out = & powershell -NoProfile -ExecutionPolicy Bypass -File "$scripts\$name" $args2.Split(" ") 2>&1
    return (($out | ForEach-Object { "$_" }) -join ' ')
}
function Test-Ocr([string]$task) {
    for ($i = 1; $i -le 8; $i++) {
        Start-Sleep -Seconds 2
        $line = Invoke-Wx "wxocr.ps1" "-Task $task"
        if ($line -match "OCR=$task=HIT") { return $true }
    }
    return $false
}
function Get-ScreenNo {
    for ($i = 0; $i -lt 3; $i++) {
        if ((Invoke-Wx "wxocr.ps1" "-Task scr1w") -match 'OCR=scr1w=HIT') { return 1 }
        if ((Invoke-Wx "wxocr.ps1" "-Task scr2w") -match 'OCR=scr2w=HIT') { return 2 }
        Start-Sleep -Milliseconds 600
    }
    return 0
}
function Switch-Screen([int]$need) {
    for ($a = 1; $a -le 3; $a++) {
        if ($need -eq 2) { $null = Invoke-Wx "wxclick.ps1" "-Steps 139:536:600" }
        else { $null = Invoke-Wx "wxclick.ps1" "-Steps 138:180:600" }
        Start-Sleep -Milliseconds 900        # 等滚动动画落定再 OCR
        $s = Get-ScreenNo
        if ($s -eq $need) { Write-Host "switch->scr$need attempt=$a ocr=HIT"; return $true }
    }
    return $false
}
function Enter-Charsel {
    # 点选角 (196,179) -> charsel OCR 确认，未中再点（点击落空=过渡未就绪/热区偏差，2026-10-27 定版口径）
    # log 用 Write-Host：裸字符串会混入输出流，被 if(-not fn) 捕获后失败分支失灵（PS 陷阱）
    for ($a = 1; $a -le 3; $a++) {
        $null = Invoke-Wx "wxclick.ps1" "-Steps 196:179:3000"
        if (Test-Ocr "charsel") { Write-Host "enter-charsel attempt=$a HIT"; return $true }
        Write-Host "enter-charsel attempt=$a MISS, retry"
    }
    return $false
}

# ---- 启动期窗口守卫（客户区宽 < 1000 直接 STOP）。
#      ⚠️ 本脚本不 dot-source _wxcommon.ps1（全靠子进程调外部脚本），取不到 $WX_MIN_CLIENT_W，
#      故此处为字面值；公共库调阈值时须同步这里（2026-11-08 由 800 抬到 1000）----
$geo0 = Get-ClientGeometry (Find-GameWindow)
if (-not (Test-WxMinClientW $geo0.W)) { Write-Output "STOP: window too small ($($geo0.W)x$($geo0.H) < 1000，小窗缩放余量不足)"; exit 9 }
Write-Output "client=$($geo0.W)x$($geo0.H) scale=$([math]::Round($geo0.S,4))"

# ---- 序列：-SeqList 指定固定序列（如 "5,3,6,1,5,2"），否则随机 1-6 ----
if ($SeqList -ne "") {
    $seq = @($SeqList.Split(",") | ForEach-Object { [int]$_.Trim() })
    if (($seq | Where-Object { $_ -lt 1 -or $_ -gt 6 }).Count -gt 0) { Write-Output "ERR: SeqList 含 1-6 以外的值"; exit 4 }
    Write-Output ("SEQ(fixed): " + ($seq -join ','))
} else {
    $rng = if ($Seed -gt 0) { [System.Random]::new($Seed) } else { [System.Random]::new() }
    $seq = @(1..$Count | ForEach-Object { 1 + $rng.Next(6) })
    Write-Output ("SEQ: " + ($seq -join ','))
}
Write-Output "3 秒后开始；要中止就关本窗口或按 Ctrl+C"
3..1 | ForEach-Object { Write-Output $_; Start-Sleep -Seconds 1 }

# ---- 主循环 ----
$swAll = [System.Diagnostics.Stopwatch]::StartNew()
$results = @()
foreach ($t in $seq) {
    "ROUND $t BEGIN target=char$t"
    # 1) 进入选角页：主城点选角 / 已在选角页直接用 / 挂机弹窗恢复 / 其余 STOP
    $town = Invoke-Wx "wxocr.ps1" "-Task town"
    if ($town -match 'OCR=town=HIT') {
        if (-not (Enter-Charsel)) { "STOP round${t}: charsel not confirmed after click (3 attempts)"; $results += "round$t=STOP"; break }
    } else {
        $cs = Invoke-Wx "wxocr.ps1" "-Task charsel"
        if ($cs -match 'OCR=charsel=HIT') {
            "start state: already on charsel (skip select-button click)"
        } else {
            $probe = Invoke-Wx "wxprobe.ps1"
            if ($probe -match 'STATE=GOLD_DIALOG') {
                $pop = Invoke-Wx "wxpopup.ps1"
                "popup: $pop"
                if ($pop -match 'POPUP=POPUP_IDLE') {
                    # 2026-10-27 拆分定版：wxlogin 只到选角页即止，选卡由本链继续（判屏/切屏逻辑在下方）
                    $r = Invoke-Wx "wxlogin.ps1"
                    "wxlogin: $r"
                    if ($r -match 'charsel confirmed') {
                        # 已在选角页，直接落入下方判屏+选卡流程
                    } else { "STOP round${t}: wxlogin recovery failed"; $results += "round$t=STOP"; break }
                } else { "STOP round${t}: popup not POPUP_IDLE (红线)"; $results += "round$t=STOP"; break }
            } else { "STOP round${t}: not town/charsel, no GOLD_DIALOG (probe=$probe)"; $results += "round$t=STOP"; break }
        }
    }
    # 2) 判屏 + 按需切屏
    $need = 1; if ($t -ge 5) { $need = 2 }
    $scr = Get-ScreenNo
    if ($scr -eq 0) { "STOP round${t}: screen OCR failed (scr1w/scr2w 均未命中)"; $results += "round$t=STOP"; break }
    if ($scr -ne $need) {
        if (-not (Switch-Screen $need)) { "STOP round${t}: switch to scr$need failed"; $results += "round$t=STOP"; break }
    }
    # 3) 幂等双击选卡 -> 开始游戏 -> town 确认
    $c = $scr1Cards[$t]; if ($need -eq 2) { $c = $scr2Cards[$t] }
    $null = Invoke-Wx "wxclick.ps1" "-Steps $c`:800"
    $null = Invoke-Wx "wxclick.ps1" "-Steps $c`:1500"
    $null = Invoke-Wx "wxclick.ps1" "-Steps 1018:634:5000"
    if (Test-Ocr "town") { $results += "round$t=PASS"; "ROUND $t PASS" }
    else { "STOP round${t}: town not confirmed after start game"; $results += "round$t=STOP"; break }
}
"SUMMARY: " + ($results -join ' ')
"summary: n=$($results.Count) elapsed=$([int]$swAll.Elapsed.TotalSeconds)s"
"DONE"
