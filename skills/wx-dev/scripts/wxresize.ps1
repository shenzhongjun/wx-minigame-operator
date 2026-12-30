param([int]$Pid2 = 0, [int]$ClientW = 0, [int]$ClientH = 0)
# wxresize.ps1 - 把客户区复位到设计基准尺寸（2026-10-25 新增；2026-12-28 更新定位）
# 用途：实机验收/标定前的固定复位步骤（验收只按 1138x708 一档），也用于异常恢复。
#       也可指定其它同比例尺寸（例如 1252x779）做缩放验证。
# 原理：定位窗口 → 最小化/最大化先还原 → 实测 chrome 差值 → SetWindowPos → 回读校验
# 参数：-Pid2 0=按标题自动发现；-ClientW/-ClientH 缺省用设计基准值
# 注意：目标尺寸必须与设计基准同长宽比（±2.5%；2026-10-28 由 ±1.2% 放宽——v1.1.11 画布垂直居中
#       已支持中等非等比窗，常用 1178×744/1173×741 实测差 ~1.6% 被旧阈值误拒）
. (Join-Path $PSScriptRoot '..\..\..\packages\wx-minigame-operator\skills\wechat-minigame-automation\scripts\_wxcommon.ps1')

$hwnd = Find-GameWindow -Pid2 $Pid2
if ($hwnd -eq [IntPtr]::Zero) { "ERR: window not found (pid=$Pid2)"; exit 1 }
$geo = Get-ClientGeometry $hwnd
"before: client=$($geo.W)x$($geo.H) origin=$($geo.OX),$($geo.OY)"

$tw = if ($ClientW -gt 0) { $ClientW } else { $WX_CLIENT_W }
$th = if ($ClientH -gt 0) { $ClientH } else { $WX_CLIENT_H }
if ([math]::Abs(($tw / $WX_DESIGN_W) - ($th / $WX_DESIGN_H)) -gt 0.025) {
    "ERR: 目标尺寸 ${tw}x${th} 与设计基准 $($WX_DESIGN_W)x$($WX_DESIGN_H) 长宽比不符，坐标换算不成立。退出"
    exit 3
}
if ($geo.W -eq $tw -and $geo.H -eq $th) {
    $pos = Confirm-WxWindowPosition -h $hwnd
    if ($pos.Ok) { "ALREADY: 客户区已是目标尺寸（$($pos.Message)）"; exit 0 }
    "ERR: $($pos.Message)"; exit 2
}

if ([WXCommon]::IsIconic($hwnd)) { [WXCommon]::ShowWindow($hwnd, 9) | Out-Null; Start-Sleep -Milliseconds 500; "restored from minimized" }
if ([WXCommon]::IsZoomed($hwnd)) { [WXCommon]::ShowWindow($hwnd, 9) | Out-Null; Start-Sleep -Milliseconds 500; "restored from maximized" }

# 客户区→外框换算：不用 AdjustWindowRect（WeChatAppEx 是自绘边框窗口，实测 chrome 仅细边框，
# AdjustWindowRect 会多加 37px 标题栏致高度超差——实测教训）。改用实测 chrome 差值：
$wr = New-Object WXCommon+RECT
[WXCommon]::GetWindowRect($hwnd, [ref]$wr) | Out-Null
$chromeW = ($wr.R - $wr.L) - $geo.W
$chromeH = ($wr.B - $wr.T) - $geo.H
$winW = $tw + $chromeW
$winH = $th + $chromeH
"chrome=${chromeW}x${chromeH} -> outer ${winW}x${winH}"
$ok = [WXCommon]::SetWindowPos($hwnd, [IntPtr]::Zero, $wr.L, $wr.T, $winW, $winH, 0x0004)  # SWP_NOZORDER
if (-not $ok) { "ERR: SetWindowPos failed"; exit 2 }
Start-Sleep -Milliseconds 800

$geo2 = Get-ClientGeometry $hwnd
"after: client=$($geo2.W)x$($geo2.H) origin=$($geo2.OX),$($geo2.OY) (target ${tw}x${th})"
if ([math]::Abs($geo2.W - $tw) -le 2 -and [math]::Abs($geo2.H - $th) -le 2) {
    $pos = Confirm-WxWindowPosition -h $hwnd
    if ($pos.Ok) { "RESIZE_OK: 客户区已回到目标尺寸±2px，窗口在工作区内（$($pos.Message)）"; exit 0 }
    "ERR: $($pos.Message)"; exit 2
}
"RESIZE_MISMATCH: 回读 $($geo2.W)x$($geo2.H) 与目标 ${tw}x${th} 差超 2px（DPI 取整/窗口样式异常），人工检查"
exit 2
