# _wxcore.ps1 — pet-reroll 运行时核心库（OCR 识别 + 点击）
# 契约：函数只返回对象、不输出裸字符串；文本格式化与退出码由调用方负责。
# 依赖：调用方必须先 dot-source _wxcommon.ps1（窗口查找/几何换算/OCR 容错辅助）。

# ================= OCR（进程内缓存引擎）=================
# 流程：设计坐标裁剪 → 灰度反相 → 双三次放大 F 倍 → Windows.Media.Ocr(zh-Hans)。
# 引擎实例进程内复用：首次创建约 2~2.5s，后续每次 <1s。
$script:WxOcrEngine = $null
$script:WxOcrAsTask = $null
$script:WxOcrAvailable = $null

$script:WxOcrTasks = @{
    # 页面名称区：只回文本不做 HIT 判定，调用方拿 Raw 自行比对（宠物页判定用）。
    # 三框 × 三倍数合并（join）：每框都跑，非空结果拼成 raw；丢弃长度 <minlen(2) 的段。
    # ⚠ 模态弹窗压屏时整页压暗，此区读空属预期。
    pagetitle = @{
        x0 = 45; y0 = 52; x1 = 400; y1 = 150; kind = 'raw'; f = 6; join = $true; minlen = 2
        boxes = @(@(45, 52, 400, 150, 6), @(45, 52, 400, 150, 8), @(45, 52, 400, 150, 12))
    }
    # 属性行「新 XX强化 0 > N」区域模板（洗宠物用）。
    #   petworker.ps1 按目标属性复制本区域生成 petattr_<attr>，判据 minhit=2。
    petattr = @{ x0 = 330; y0 = 330; x1 = 600; y1 = 400; kind = 'kw'; kw = '光属性强化'; minhit = 2; f = 8 }
    # 「返还材料」确认框（洗宠物重置链）：标题普通字体，F=8 稳定读出。
    # 用途：点「重置」后确认弹窗真的出来了再点确认键，防误点主界面。
    petresetpop = @{ x0 = 430; y0 = 125; x1 = 720; y1 = 180; kind = 'kw'; kw = '返还材料'; minhit = 2; f = 8 }
}

function New-WxOcrResult {
    param([int]$ExitCode = 0, [string]$Err = "", [string]$Task = "", [string]$Kind = "raw",
        [bool]$Hit = $false, [string]$Raw = "")
    [pscustomobject]@{ ExitCode = $ExitCode; Err = $Err; Task = $Task; Kind = $Kind; Hit = $Hit; Raw = $Raw }
}

function Initialize-WxOcrEngine {
    if ($null -ne $script:WxOcrAvailable) { return $script:WxOcrAvailable }
    Add-Type -AssemblyName System.Runtime.WindowsRuntime
    $null = [Windows.Storage.Streams.InMemoryRandomAccessStream, Windows.Storage.Streams, ContentType = WindowsRuntime]
    $null = [Windows.Storage.Streams.DataWriter, Windows.Storage.Streams, ContentType = WindowsRuntime]
    $null = [Windows.Graphics.Imaging.BitmapDecoder, Windows.Foundation, ContentType = WindowsRuntime]
    $null = [Windows.Globalization.Language, Windows.Foundation, ContentType = WindowsRuntime]
    $null = [Windows.Media.Ocr.OcrEngine, Windows.Foundation, ContentType = WindowsRuntime]
    $script:WxOcrAsTask = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
            $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
        })[0]
    $engine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromLanguage([Windows.Globalization.Language]::new('zh-Hans-CN'))
    if ($null -eq $engine) { $script:WxOcrAvailable = $false; return $false }
    $script:WxOcrEngine = $engine
    $script:WxOcrAvailable = $true
    return $true
}

function Invoke-WxOcrAwait($op, $type) {
    $t = $script:WxOcrAsTask.MakeGenericMethod($type).Invoke($null, @($op))
    $t.Wait(-1) | Out-Null
    return $t.Result
}

# 单次取图 + 识别
function Invoke-WxOcrOnce {
    param([int]$Pid2 = 0, [string]$Task = "", [int]$X0 = 0, [int]$Y0 = 56,
        [int]$X1 = 200, [int]$Y1 = 115, [int]$F = 8, [string]$Kind = "raw",
        $TaskDef = $null)

    $hwnd = Find-GameWindow -Pid2 $Pid2
    if ($hwnd -eq [IntPtr]::Zero) { return (New-WxOcrResult -ExitCode 1 -Err "window not found (pid=$Pid2)" -Task $Task -Kind $Kind) }
    # 前台守卫：窗口被盖住时抓到的可能是遮挡物，OCR 结果不可信
    if (-not (Confirm-WxForeground $hwnd 'OCR')) {
        return (New-WxOcrResult -ExitCode 7 -Err "game not foreground（拉回重试后仍不在前台），OCR 拒读（防抓遮挡物）" -Task $Task -Kind $Kind)
    }
    $geo = Get-ClientGeometry $hwnd
    if (-not (Test-WxMinClientW $geo.W)) {
        return (New-WxOcrResult -ExitCode 7 -Err "window too small ($($geo.W)x$($geo.H) < ${WX_MIN_CLIENT_W} width)，OCR 拒读" -Task $Task -Kind $Kind)
    }
    $bmp = Get-DesignBitmap $geo

    if ($X1 -ge $bmp.Width -or $Y1 -ge $bmp.Height -or $X0 -lt 0 -or $Y0 -lt 0 -or $X0 -gt $X1 -or $Y0 -gt $Y1) {
        $bmp.Dispose()
        return (New-WxOcrResult -ExitCode 4 -Err "OCR 区域非法 ($X0,$Y0)-($X1,$Y1)" -Task $Task -Kind $Kind)
    }

    $bw = $X1 - $X0 + 1; $bh = $Y1 - $Y0 + 1
    $gs = New-Object System.Drawing.Bitmap $bw, $bh
    for ($y = 0; $y -lt $bh; $y++) {
        for ($x = 0; $x -lt $bw; $x++) {
            $c = $bmp.GetPixel($X0 + $x, $Y0 + $y)
            $gray = 245 - [int](0.299 * $c.R + 0.587 * $c.G + 0.114 * $c.B)
            if ($gray -lt 0) { $gray = 0 }
            if ($gray -gt 255) { $gray = 255 }
            $gs.SetPixel($x, $y, [System.Drawing.Color]::FromArgb($gray, $gray, $gray))
        }
    }
    $bmp.Dispose()
    $big = New-Object System.Drawing.Bitmap ($bw * $F), ($bh * $F)
    $gr = [System.Drawing.Graphics]::FromImage($big)
    $gr.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $gr.DrawImage($gs, 0, 0, $big.Width, $big.Height)
    $gr.Dispose()
    $gs.Dispose()
    $ms = New-Object System.IO.MemoryStream
    $big.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
    $big.Dispose()
    $bytes = $ms.ToArray()
    $ms.Dispose()

    if (-not (Initialize-WxOcrEngine)) {
        return (New-WxOcrResult -ExitCode 0 -Task $Task -Kind "unavailable" -Raw "UNAVAILABLE")
    }

    $ras = [Windows.Storage.Streams.InMemoryRandomAccessStream]::new()
    $dw = [Windows.Storage.Streams.DataWriter]::new($ras)
    $dw.WriteBytes($bytes)
    Invoke-WxOcrAwait ($dw.StoreAsync()) ([uint32]) | Out-Null
    $dw.DetachStream() | Out-Null
    $ras.Seek(0)
    $decoder = Invoke-WxOcrAwait ([Windows.Graphics.Imaging.BitmapDecoder, Windows.Foundation, ContentType = WindowsRuntime]::CreateAsync($ras)) ([Windows.Graphics.Imaging.BitmapDecoder])
    $sb = Invoke-WxOcrAwait ($decoder.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap])
    $res = Invoke-WxOcrAwait ($script:WxOcrEngine.RecognizeAsync($sb)) ([Windows.Media.Ocr.OcrResult])
    $ras.Dispose()

    $text = ($res.Text -replace '\s+', '')
    $hit = $false
    if ($Kind -eq 'kw') {
        $kw = $TaskDef.kw
        $minhit = 0; if ($TaskDef.Contains('minhit')) { $minhit = $TaskDef.minhit }
        $hit = $text.Contains($kw)
        if (-not $hit) { $hit = Test-WxKwHit $text $kw $minhit }
    }
    return (New-WxOcrResult -ExitCode 0 -Task $Task -Kind $Kind -Hit $hit -Raw $text)
}

# 按任务表执行 OCR：kind=kw 判定 HIT/MISS，kind=raw 只回原文
function Invoke-WxOcr {
    param([int]$Pid2 = 0, [string]$Task = "")

    if ($Task -eq "" -or -not $script:WxOcrTasks.ContainsKey($Task)) {
        return (New-WxOcrResult -ExitCode 4 -Err "unknown task '$Task'（可用: $($script:WxOcrTasks.Keys -join ', ')）")
    }
    $t = $script:WxOcrTasks[$Task]
    $X0 = $t.x0; $Y0 = $t.y0; $X1 = $t.x1; $Y1 = $t.y1
    $kind = $t.kind
    $F = 8
    if ($t.Contains('f')) { $F = $t.f }

    # 多框任务（pagetitle）按 boxes 逐框识别；每框可带自己的放大倍数（第 5 个元素）
    $boxList = @()
    if ($t.Contains('boxes')) {
        foreach ($bx in $t.boxes) {
            $bf = if ($bx.Count -ge 5) { [int]$bx[4] } else { $F }
            $boxList += , @([int]$bx[0], [int]$bx[1], [int]$bx[2], [int]$bx[3], $bf)
        }
    } else {
        $boxList += , @($X0, $Y0, $X1, $Y1, $F)
    }

    $last = $null
    $joined = @()
    # 合并模式的单段最短长度：单字切分碎片一律丢弃，避免污染 raw
    $minSeg = 2
    if ($t.Contains('minlen')) { $minSeg = [int]$t.minlen }
    foreach ($bx in $boxList) {
        $X0 = $bx[0]; $Y0 = $bx[1]; $X1 = $bx[2]; $Y1 = $bx[3]; $boxF = $bx[4]
        $current = Invoke-WxOcrOnce -Pid2 $Pid2 -Task $Task -X0 $X0 -Y0 $Y0 -X1 $X1 -Y1 $Y1 -F $boxF -Kind $kind -TaskDef $t
        if ($current.Err) { return $current }
        $last = $current
        if ($current.Hit) { return $current }
        if ($current.Kind -eq 'unavailable') { return $current }
        # 合并模式：每框都跑，非空结果拼起来交给调用方比对
        if ($t.Contains('join')) {
            $seg = "$($last.Raw)"
            if ($seg -ne "" -and $seg -ne "UNAVAILABLE" -and $seg.Length -ge $minSeg) { $joined += $seg }
            continue
        }
        # 普通模式：读到非空文本就收工
        if ($boxList.Count -gt 1 -and "$($last.Raw)" -ne "" -and "$($last.Raw)" -ne "UNAVAILABLE") { return $last }
    }
    if ($t.Contains('join') -and $joined.Count -gt 0) {
        $last.Raw = ($joined -join '|')
        return $last
    }
    return $last
}

# ================= 点击器 =================
# Steps 语法：x:y:delayMs 点击并等待（多步用分号分隔）。
function New-WxClickResult {
    param([int]$ExitCode = 0, [string]$Err = "", [string[]]$Log = @())
    [pscustomobject]@{ ExitCode = $ExitCode; Err = $Err; Log = $Log }
}

# IN : 游戏窗口存在（可被拉前台）
# OUT: Log 内逐条为实际点击落点；ExitCode 0=全部执行完，7=前台/最小窗守卫拒绝，1=窗口未找到
# 节拍参数（2026-11-20 新增，默认值与历史写死值完全一致，老调用方行为零变化）：
#   -FocusWaitMs 每次调用拉前台后等待，默认 350；调用方确认已在最前时可传 0
#   -StepGapMs   每步落点前等待，默认 250；高速连点链路可传更小值
function Invoke-WxClick {
    param([string]$Steps = "", [int]$Pid2 = 0, [int]$FocusWaitMs = 350, [int]$StepGapMs = 250)

    $log = New-Object System.Collections.ArrayList
    $h = Find-GameWindow -Pid2 $Pid2
    if ($h -eq [IntPtr]::Zero) { return (New-WxClickResult -ExitCode 1 -Err "window not found (pid=$Pid2)") }
    [WXCommon]::SetForegroundWindow($h) | Out-Null
    if ($FocusWaitMs -gt 0) { Start-Sleep -Milliseconds $FocusWaitMs }
    if (-not (Confirm-WxForeground $h)) {
        return (New-WxClickResult -ExitCode 7 -Err "game not foreground (拉回重试后仍不在前台)，拒绝点击" -Log @("DONE"))
    }
    $geo = Get-ClientGeometry $h
    if (-not (Test-WxMinClientW $geo.W)) {
        return (New-WxClickResult -ExitCode 7 -Err "window too small ($($geo.W)x$($geo.H) < ${WX_MIN_CLIENT_W} width)，拒绝点击" -Log @("DONE"))
    }
    [void]$log.Add("client=$($geo.W)x$($geo.H) origin=$($geo.OX),$($geo.OY) scale=$([math]::Round($geo.S,4))")

    foreach ($step in $Steps.Split(";")) {
        if ($step.Trim() -eq "") { continue }
        $parts = $step.Split(":")
        $x = [int]$parts[0]; $y = [int]$parts[1]
        $d = 250
        if ($parts.Length -gt 2) { $d = [int]$parts[2] }
        # 每步点击前重读几何：窗口在多次点击间可能被移动/改尺寸
        $g = Get-ClientGeometry $h
        $p = ConvertTo-ScreenPoint $g $x $y
        $ax = $p.X; $ay = $p.Y
        if ($StepGapMs -gt 0) { Start-Sleep -Milliseconds $StepGapMs }
        [WXCommon]::SetCursorPos($ax, $ay) | Out-Null
        Start-Sleep -Milliseconds 100
        [WXCommon]::mouse_event(0x0002, 0, 0, 0, [UIntPtr]::Zero)
        Start-Sleep -Milliseconds 70
        [WXCommon]::mouse_event(0x0004, 0, 0, 0, [UIntPtr]::Zero)
        [void]$log.Add("click=$x,$y -> $ax,$ay")
        if ($d -gt 0) { Start-Sleep -Milliseconds $d }
    }
    [void]$log.Add("DONE")
    return (New-WxClickResult -ExitCode 0 -Log $log.ToArray())
}
