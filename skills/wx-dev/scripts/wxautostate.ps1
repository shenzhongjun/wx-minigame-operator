param([int]$Pid2 = 0, [string]$Img = "", [switch]$NoOcr)
# 自动战斗按钮状态判定（模板匹配版 + OCR 兜底）——区域/模板/距离算法由 _wxcommon.ps1 单源提供
# 判定源=左上角按钮文字「自动战斗」(关) /「取消自动」(开) —— 用户定论：唯一可靠判据
#   · 与血量/按钮底色/中央白字 tip 零关系（tip 判定代码已彻底删除）
# 原理：抓按钮文字区（_wxcommon 配置），提白色文字掩码（R,G,B>170），
#   与 assets\btn_auto_off.png / btn_auto_on.png 的掩码做**容差 F1 距离**（允许 2px 邻域），
#   距离小者胜；距离 >0.25 → UNKNOWN（宁可不知，不可误判）。
#   2026-11-08 20:3x 与 wxprobe 对齐：原精确 Jaccard(0.60/两态差0.10) 在窗口缩放时会因 1px 错位崩掉
#   （同图平移 1px 实测 0.000→0.520），统一改成容差尺度后与探针同源同阈值，别再分叉。
# OCR 兜底（2026-10-26 改造：wxocrbtn 并入 wxocr 任务化）：仅当 Jaccard 判 UNKNOWN 且掩码像素≥60（该区确有文字）时，
#   调 wxocr.ps1 -Task autobtn 用 Windows OCR 读完整四字区；OCR 明确给出 ON/OFF 才采纳。
#   目的是救「按钮换皮/文字被特效遮挡」等模板失配场景，不改变已锁定行为。-NoOcr 关闭兜底。
# 输出：BTN_STATE=ON|OFF|UNKNOWN + dist_on/dist_off 诊断值（OCR 生效时追加 ocr=[文本](兜底)）
# -Img 模式：离线分析指定截图（标定/验证用）；默认实时截屏（-Pid2 0=按标题自动发现）
. (Join-Path $PSScriptRoot '..\..\..\packages\wx-minigame-operator\skills\wechat-minigame-automation\scripts\_wxcommon.ps1')

if ($Img -ne "") {
    if (-not (Test-Path $Img)) { "ERR: image not found: $Img"; exit 4 }
    $bmp = New-Object System.Drawing.Bitmap $Img
    # -Img 允许任意尺寸客户端截图，统一归一化到设计基准后再取按钮区
    if ($bmp.Width -lt 200 -or $bmp.Height -lt 200) {
        "ERR: image $($bmp.Width)x$($bmp.Height) 过小，-Img 需传完整客户端区截图"; exit 4
    }
    if ($bmp.Width -ne $WX_DESIGN_W -or $bmp.Height -ne $WX_DESIGN_H) {
        $norm = Resize-WxBitmapNearest $bmp $WX_DESIGN_W $WX_DESIGN_H
        if (-not [object]::ReferenceEquals($norm, $bmp)) { $bmp.Dispose() }
        $bmp = $norm
    }
} else {
    $h = Find-GameWindow -Pid2 $Pid2
    if ($h -eq [IntPtr]::Zero) { "ERR: window not found (pid=$Pid2)"; exit 1 }
    $geo = Get-ClientGeometry $h
    # 最小窗口守卫与探针同源（2026-11-08 代码审查：本入口原来漏了，999 宽窗口会照常采样）
    if (-not (Test-WxMinClientW $geo.W)) { "ERR: window too small ($($geo.W)x$($geo.H) < ${WX_MIN_CLIENT_W} width)，拒绝读按钮状态"; exit 7 }
    # 取整幅设计图（不再局部裁剪）：下面要同时取「齿轮 + 自动按钮」两块掩码，
    #   与 wxprobe 完全同源，避免裁剪差异导致两处口径分叉（2026-11-08 20:3x）
    $bmp = Get-DesignBitmap $geo
}

$tpl = Import-WxBtnTemplates
$bw = $WX_BTN_X1 - $WX_BTN_X0 + 1; $bh = $WX_BTN_Y1 - $WX_BTN_Y0 + 1
$gw = $WX_GEAR_X1 - $WX_GEAR_X0 + 1; $gh = $WX_GEAR_Y1 - $WX_GEAR_Y0 + 1
$live = Get-WxBmpMask $bmp $WX_BTN_X0 $WX_BTN_Y0 $bw $bh
$liveGear = Get-WxBmpMask $bmp $WX_GEAR_X0 $WX_GEAR_Y0 $gw $gh
$dGear = [math]::Round((Get-WxTolDist $liveGear $tpl.Gear $gw $gh 2), 3)
$dOff = [math]::Round((Get-WxTolDist $live $tpl.Off $bw $bh 2), 3)
$dOn  = [math]::Round((Get-WxTolDist $live $tpl.On  $bw $bh 2), 3)
$maskPx = 0; foreach ($v in $live) { if ($v) { $maskPx++ } }
$bmp.Dispose()
$state = "UNKNOWN"
# 与 wxprobe 同一口径（2026-11-08 20:4x）：① **齿轮(≤0.20) 且 按钮(≤0.25) 两个都要命中**才算战斗类画面
#   —— 主城实测 gear 0.261~0.319、on 0.256~0.282，三者全贴线，单点判定会把它读成 ON；
# ② 开/关取更像的那一态，不设"两态差"门槛（容差下两态只差 0.008~0.035，设门会把完美匹配那张卡死）。
$inBattle = ($dGear -le 0.20) -and ([math]::Min($dOn, $dOff) -le 0.25)
if ($inBattle -and $dOn -le 0.25 -and $dOn -le $dOff) { $state = "ON" }
elseif ($inBattle -and $dOff -le 0.25 -and $dOff -lt $dOn) { $state = "OFF" }

# OCR 兜底：模板失配但该区确实有文字时才触发，OCR 只认明确关键字，其余保持 UNKNOWN
$ocrNote = ""
if ($state -eq "UNKNOWN" -and $maskPx -ge 60 -and -not $NoOcr) {
    $ocrArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $PSScriptRoot '..\..\..\packages\wx-minigame-operator\skills\wechat-minigame-automation\scripts\wxocr.ps1'), '-Task', 'autobtn')
    if ($Img -ne "") { $ocrArgs += @('-Img', $Img) } else { $ocrArgs += @('-Pid2', "$Pid2") }
    $os = "UNKNOWN"; $ot = ""
    foreach ($line in (& "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" @ocrArgs 2>&1)) {
        if ($line -match '^OCR=autobtn=(\w+)') { $os = $Matches[1] }
        if ($line -match 'raw=\[(.*)\]') { $ot = $Matches[1] }
    }
    if ($os -eq "ON" -or $os -eq "OFF") { $state = $os; $ocrNote = " ocr=[$ot](兜底)" }
}
"BTN_STATE=$state dist_on=$dOn dist_off=$dOff dist_gear=$dGear" + $ocrNote
