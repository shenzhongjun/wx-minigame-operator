# wxsmoke-returnchain-2026-10-28.ps1 - 回城链实机验收（用户授权自主测试 2026-10-28 18:1x）
# 路径A：wxprobe=SETTLE_PAGE（普通图三栏带主线横幅）→ 扫文字带→底带=返回城镇→点击→OCR town（普通图=直接回主城）
# 路径B：否则 wxlogin→wxcharsel -Char N -StartGame→town→wxnav-tower(S² 实机)→wxautoensure→等结算
#         →点返回城镇→验证离结算+塔页红带→返回键(39,86)→town（冒险图=回进图前页面再按返回键）
# 铁律：点击后必须验证状态变化；任何验证不过=截图+exit 非零，绝不盲点
param([int]$Pid2 = 0, [int]$Char = 1)
$S = 'C:\Users\zhouyijie\.workbuddy\plugins\marketplaces\my-experts\plugins\wx-minigame-operator\skills\wechat-minigame-automation\scripts'
$PS = 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe'
$failShot = 'C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\运行截图\returnchain-fail.png'
$okShot = 'C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\运行截图\回城链成功.png'

. "$S\_wxcommon.ps1"

function Sub([string]$f, [string[]]$a) { & $PS -NoProfile -ExecutionPolicy Bypass -File $f @a 2>&1 }
function Show-Out($out) { $out | Select-Object -Last 6 | ForEach-Object { Write-Host "  | $_" } }
function Probe-State {
    $out = Sub "$S\wxprobe.ps1" @('-Pid2', $Pid2)
    foreach ($l in $out) { if ("$l" -match '^STATE=(\w+)') { return $Matches[1] } }
    return 'ERR'
}
function Test-Ocr([string]$task) {
    $out = Sub "$S\wxocr.ps1" @('-Pid2', $Pid2, '-Task', $task)
    $j = ($out | ForEach-Object { "$_" }) -join ' '
    return ($j -match "OCR=$task=HIT")
}
function Fail([string]$msg, [int]$code) {
    Write-Host "RETURNCHAIN_FAIL: $msg"
    Show-Out (Sub "$S\wxshot.ps1" @('-Out', $failShot, '-Pid2', "$Pid2"))
    exit $code
}

# 扫结算面板文字带（金+白合并），返回 [y0,y1] 数组列表（设计坐标）
function Get-TextBands {
    $hwnd = Find-GameWindow -Pid2 $Pid2
    if ($hwnd -eq [IntPtr]::Zero) { Fail 'no window' 1 }
    if (-not (Confirm-WxForeground $hwnd)) { Fail 'not foreground' 7 }
    $script:GEO = Get-ClientGeometry $hwnd
    if (-not (Test-WxMinClientW $script:GEO.W)) { Fail ("too small {0}x{1}" -f $script:GEO.W, $script:GEO.H) 7 }
    Write-Host ("  geo={0}x{1} S={2}" -f $script:GEO.W, $script:GEO.H, [math]::Round($script:GEO.S, 4))
    $bmp = Get-DesignBitmap $script:GEO
    $y0 = 180; $scanH = 300
    $cnt = New-Object int[] $scanH
    for ($i = 0; $i -lt $scanH; $i++) {
        $n = 0
        for ($x = 849; $x -le 971; $x++) {
            $c = $bmp.GetPixel($x, $y0 + $i)
            $isGold = ($c.R -gt 200 -and $c.G -gt 140 -and $c.B -lt 110 -and ($c.R - $c.B) -gt 90)
            $isWhite = ($c.R -ge 220 -and $c.G -ge 220 -and $c.B -ge 220)
            if ($isGold -or $isWhite) { $n++ }
        }
        $cnt[$i] = $n
    }
    $bmp.Dispose()
    $script:BANDS = @()
    $i = 0
    while ($i -lt $scanH) {
        if ($cnt[$i] -lt 5) { $i++; continue }
        $s = $i; $e = $i; $gap = 0
        $j = $i
        while ($j -lt $scanH) {
            if ($cnt[$j] -ge 5) { $e = $j; $gap = 0 } else { $gap++; if ($gap -gt 6) { break } }
            $j++
        }
        if (($e - $s + 1) -ge 8) { $script:BANDS += ,@(($y0 + $s), ($y0 + $e)) }
        $i = $e + 1
    }
    foreach ($b in $script:BANDS) { Write-Host ("  band y={0}-{1} center={2}" -f $b[0], $b[1], [int](($b[0] + $b[1]) / 2)) }
}

function Invoke-ReturnClick {
    # 底带中心=返回城镇，点击并验证离结算
    if ($script:BANDS.Count -eq 0) { Fail 'no text bands found' 9 }
    $bot = $script:BANDS[$script:BANDS.Count - 1]
    $cy = [int](($bot[0] + $bot[1]) / 2)
    if ($cy -lt 320) { Fail ("bottom band center {0} < 320, layout unexpected" -f $cy) 9 }
    Write-Host ("  click return-town (910,{0})" -f $cy)
    Show-Out (Sub "$S\wxclick.ps1" @('-Pid2', "$Pid2", '-Steps', "910:$cy`:2000"))
    Start-Sleep -Seconds 3
    $st = Probe-State
    Write-Host ("  post-click state={0}" -f $st)
    if ($st -eq 'SETTLE_PAGE') { Fail 'still SETTLE_PAGE after click' 9 }
    if ($st -eq 'GOLD_DIALOG') { Fail 'gold dialog after click' 6 }
}

function Test-TowerPage {
    $hwnd = Find-GameWindow -Pid2 $Pid2
    $script:GEO = Get-ClientGeometry $hwnd
    $bmp = Get-DesignBitmap $script:GEO
    $n = 0
    for ($y = 225; $y -le 445; $y++) { for ($x = 890; $x -le 940; $x++) {
        $c = $bmp.GetPixel($x, $y)
        if ($c.R -gt 100 -and ($c.R - $c.B) -gt 50 -and $c.G -gt 22 -and $c.G -lt 78) { $n++ }
    } }
    $bmp.Dispose()
    $need = [math]::Ceiling(100 * $script:GEO.S * $script:GEO.S)
    Write-Host ("  tower-page red={0} (need >={1})" -f $n, $need)
    return ($n -ge $need)
}

# ===== 主流程 =====
$st = Probe-State
Write-Host "start state=$st"

if ($st -eq 'SETTLE_PAGE') {
    # ----- 路径A：普通图结算（直接回主城）-----
    Write-Host 'PATH A: settle page live (普通图)'
    Get-TextBands
    Invoke-ReturnClick
    $ok = $false
    $deadline = (Get-Date).AddSeconds(20)
    while ((Get-Date) -lt $deadline) { if (Test-Ocr 'town') { $ok = $true; break }; Start-Sleep -Seconds 2 }
    if (-not $ok) { Fail 'town OCR MISS after return (普通图应直接回主城)' 9 }
    Write-Host '  town HIT - 普通图返回城镇=直接回主城 实机验证 ✓'
} else {
    # ----- 路径B：登录→塔链→结算→回城链 -----
    Write-Host 'PATH B: login and tower practice chain'
    if (-not (Test-Ocr 'town')) {
        Write-Host '  not in town - running wxlogin'
        Show-Out (Sub "$S\wxlogin.ps1" @('-Pid2', "$Pid2"))
        Write-Host '  running wxcharsel'
        Show-Out (Sub "$S\wxcharsel.ps1" @('-Pid2', "$Pid2", '-Char', "$Char", '-StartGame'))
    } else { Write-Host '  already in town' }
    $ok = $false
    $deadline = (Get-Date).AddSeconds(25)
    while ((Get-Date) -lt $deadline) { if (Test-Ocr 'town') { $ok = $true; break }; Start-Sleep -Seconds 2 }
    if (-not $ok) { Fail 'town OCR MISS after login chain' 5 }
    Write-Host '  town OK'

    Write-Host '  wxnav-tower (S2 thresholds live)'
    $null = Sub "$S\wxnav-tower.ps1" @('-Pid2', "$Pid2")
    $navCode = $LASTEXITCODE
    if ($navCode -ne 0) { Fail "wxnav-tower exit=$navCode" 6 }

    Write-Host '  wxautoensure'
    Show-Out (Sub "$S\wxautoensure.ps1" @('-Pid2', "$Pid2", '-TimeoutSec', '30'))
    if ($LASTEXITCODE -ne 0) { Fail 'autoensure failed' 3 }

    Write-Host '  waiting settle (max 240s)'
    $deadline = (Get-Date).AddSeconds(240)
    $settled = $false
    while ((Get-Date) -lt $deadline) {
        Start-Sleep -Seconds 5
        $st = Probe-State
        if ($st -eq 'SETTLE_PAGE') { $settled = $true; break }
        if ($st -eq 'GOLD_DIALOG') { Fail 'gold dialog while waiting settle' 8 }
    }
    if (-not $settled) { Fail 'settle wait timeout 240s' 7 }
    Write-Host '  settled'

    Get-TextBands
    Invoke-ReturnClick
    if (-not (Test-TowerPage)) { Fail 'tower page red-band MISS after return click' 9 }
    Write-Host '  tower page confirmed (落点=进塔前页面 ✓)'
    Show-Out (Sub "$S\wxclick.ps1" @('-Pid2', "$Pid2", '-Steps', '39:86:2500'))
    Start-Sleep -Seconds 3
    $ok = $false
    $deadline = (Get-Date).AddSeconds(20)
    while ((Get-Date) -lt $deadline) { if (Test-Ocr 'town') { $ok = $true; break }; Start-Sleep -Seconds 2 }
    if (-not $ok) { Fail 'town OCR MISS after 返回键 (塔应一次回主城)' 9 }
    Write-Host '  town HIT - 塔返回键一次回主城 实机验证 ✓'
}

Show-Out (Sub "$S\wxshot.ps1" @('-Out', $okShot, '-Pid2', "$Pid2"))
Write-Host 'RETURNCHAIN_OK'
exit 0
