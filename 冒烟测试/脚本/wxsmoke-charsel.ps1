param([int]$Count = 50, [int]$IntervalMs = 1000, [int]$Pid2 = 0, [int]$Seed = 0)
# wxsmoke-charsel.ps1 - 选角环节冒烟测试（2026-10-27，任务档案见专家包 references/tasks.md 同日条目）
# 位置说明（2026-10-27 用户裁定）：冒烟测试不是专家包组件，本脚本存于游戏工作空间，
#   仅引用专家包公共库 _wxcommon.ps1 与 wxocr.ps1（绝对路径，包位置稳定）。
# 用法: powershell -NoProfile -ExecutionPolicy Bypass -File wxsmoke-charsel.ps1 [-Count 50] [-IntervalMs 1000] [-Seed 0]
# 流程: OCR 确认选角页(charsel) -> 判定初始屏号(scr1/scr2) -> 生成 1-6 随机序列并打印
#       -> 按序幂等双击选卡，跨屏用 (139,536)/(138,180) 切换，切屏后 OCR 复核屏号，不符即 STOP。
# 边界: 只选卡，绝不点开始游戏(1018,634)；坐标表仅含 1-6，结构上碰不到 7/8 锁槽。
#       选择正确性靠幂等双击 + 用户目验（OCR 判不了选中态，v1.1.3 定版）。
# 节奏: 简单选卡轮目标间隔约 IntervalMs；切屏轮含 OCR 复核自然拉长。
# 首跑: 2026-10-27 50/50 通过、18 次切屏 OCR 全 HIT、118s（用户目验确认无异常）。
$pkgScripts = "$env:USERPROFILE\.workbuddy\plugins\marketplaces\my-experts\plugins\wx-minigame-operator\skills\wechat-minigame-automation\scripts"
. (Join-Path $pkgScripts '_wxcommon.ps1')
$scripts = $pkgScripts

# 选角卡坐标（设计坐标 1138x708，coords.md 定版）
$scr1Cards = @{ 1 = @(138, 342); 2 = @(421, 342); 3 = @(704, 340); 4 = @(987, 340) }
$scr2Cards = @{ 5 = @(138, 370); 6 = @(421, 370) }

function Invoke-WxOcr([string]$Task) {
    (& powershell -NoProfile -ExecutionPolicy Bypass -File "$scripts\wxocr.ps1" -Pid2 $Pid2 -Task $Task 2>&1 | Out-String)
}
function Test-Charsel {
    $deadline = (Get-Date).AddSeconds(15)
    while ((Get-Date) -lt $deadline) {
        $o = Invoke-WxOcr 'charsel'
        if ($o -match 'OCR=charsel=HIT') { return $true }
        if ($o -match 'ERR:') { return $false }
        Start-Sleep -Seconds 2
    }
    return $false
}
function Get-ScreenNo {
    if ((Invoke-WxOcr 'scr1') -match 'OCR=scr1=HIT') { return 1 }
    if ((Invoke-WxOcr 'scr2') -match 'OCR=scr2=HIT') { return 2 }
    return 0
}
function Assert-Foreground {
    # 2026-10-27 16:5x 用户定版：不在前台→log 留痕+拉回前台，重试 2 次仍失败才 STOP
    if (-not (Confirm-WxForeground $h)) {
        Write-Output "STOP: game not foreground (拉回重试后仍不在前台)，拒绝点击"; exit 7
    }
}
function Invoke-CardClick([int]$x, [int]$y) {
    $g = Get-ClientGeometry $h          # 每次点击前重读几何，防窗口被挪动
    $p = ConvertTo-ScreenPoint $g $x $y
    Start-Sleep -Milliseconds 100
    [WXCommon]::SetCursorPos($p.X, $p.Y) | Out-Null
    Start-Sleep -Milliseconds 80
    [WXCommon]::mouse_event(0x0002, 0, 0, 0, [UIntPtr]::Zero)
    Start-Sleep -Milliseconds 60
    [WXCommon]::mouse_event(0x0004, 0, 0, 0, [UIntPtr]::Zero)
}

# ---- 启动与身份验证 ----
$h = Find-GameWindow -Pid2 $Pid2
if ($h -eq [IntPtr]::Zero) { Write-Output "ERR: window not found (pid=$Pid2)"; exit 1 }
[WXCommon]::SetForegroundWindow($h) | Out-Null
Start-Sleep -Milliseconds 350
Assert-Foreground
$geo = Get-ClientGeometry $h
Write-Output "client=$($geo.W)x$($geo.H) scale=$([math]::Round($geo.S,4))"
if (-not (Test-Charsel)) { Write-Output "STOP: OCR 15s 内未确认选角页（「选择角色」未命中），请目验画面"; exit 9 }
Write-Output "charsel confirmed by OCR"
$scr = Get-ScreenNo
if ($scr -eq 0) { Write-Output "STOP: 初始屏号 OCR 判定失败（scr1/scr2 均未命中）"; exit 9 }
Write-Output "initial screen=$scr"

# ---- 随机序列（打印全序列供目验比对）----
$rng = if ($Seed -gt 0) { [System.Random]::new($Seed) } else { [System.Random]::new() }
$seq = @(1..$Count | ForEach-Object { 1 + $rng.Next(6) })
Write-Output ("SEQ: " + ($seq -join ','))
Write-Output "3 秒后开始；要中止就关本窗口或按 Ctrl+C"
3..1 | ForEach-Object { Write-Output $_; Start-Sleep -Seconds 1 }

# ---- 主循环 ----
$swAll = [System.Diagnostics.Stopwatch]::StartNew()
$switches = 0
for ($i = 0; $i -lt $seq.Count; $i++) {
    $t = $seq[$i]
    $needScr = 1; if ($t -ge 5) { $needScr = 2 }
    $iterSw = [System.Diagnostics.Stopwatch]::StartNew()
    if ($scr -ne $needScr) {
        Assert-Foreground
        if ($needScr -eq 2) { $sx = 139; $sy = 536 } else { $sx = 138; $sy = 180 }
        Invoke-CardClick $sx $sy
        Start-Sleep -Milliseconds 800        # 等滚动动画落定再 OCR
        $chk = Get-ScreenNo
        if ($chk -ne $needScr) { Write-Output "STOP: sel=$($i+1) 切屏后 OCR 复核不符 期望scr$needScr 实测scr$chk（未命中/判定失败），请目验"; exit 9 }
        $scr = $chk
        $switches++
        Write-Output ("switch->scr$scr click=$sx`,$sy ocr=HIT")
    }
    Assert-Foreground
    $cards = $scr1Cards; if ($needScr -eq 2) { $cards = $scr2Cards }
    $cx = $cards[$t][0]; $cy = $cards[$t][1]
    Invoke-CardClick $cx $cy
    Start-Sleep -Milliseconds 300   # 双击间隔
    Invoke-CardClick $cx $cy
    Write-Output ("sel=$($i+1)/$Count target=$t scr$scr click=$cx`,$cy (double)")
    $rest = $IntervalMs - [int]$iterSw.ElapsedMilliseconds
    if ($rest -gt 0) { Start-Sleep -Milliseconds $rest }
}
Write-Output "summary: n=$Count switches=$switches elapsed=$([int]$swAll.Elapsed.TotalSeconds)s"
Write-Output "DONE（未点开始游戏，停留在选角页）"
