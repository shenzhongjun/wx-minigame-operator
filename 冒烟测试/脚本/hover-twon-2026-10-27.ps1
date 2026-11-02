param([int]$Pid2 = 0)
# One-off hover demo (2026-10-27): move cursor (NO click) to design coord (192,177)
# = town top-left "select char" button. Smoke-test scope: NOT part of expert package.
$pkgScripts = 'C:\Users\zhouyijie\.workbuddy\plugins\marketplaces\my-experts\plugins\wx-minigame-operator\skills\wechat-minigame-automation\scripts'
. (Join-Path $pkgScripts '_wxcommon.ps1')

$h = Find-GameWindow -Pid2 $Pid2
if ($h -eq [IntPtr]::Zero) { "ERR: window not found (pid=$Pid2)"; exit 1 }
[WXCommon]::SetForegroundWindow($h) | Out-Null
Start-Sleep -Milliseconds 350
if ([WXCommon]::GetForegroundWindow() -ne $h) {
    [WXCommon]::SetForegroundWindow($h) | Out-Null
    Start-Sleep -Milliseconds 600
    if ([WXCommon]::GetForegroundWindow() -ne $h) { "ERR: game not foreground"; "DONE"; exit 7 }
}
$geo = Get-ClientGeometry $h
$p = ConvertTo-ScreenPoint $geo 192 177
$ok = [WXCommon]::SetCursorPos($p.X, $p.Y)
Start-Sleep -Milliseconds 150
Add-Type -AssemblyName System.Windows.Forms
$cur = [System.Windows.Forms.Cursor]::Position
"HOVER target=design(192,177) screen=($($p.X),$($p.Y)) set=$ok readback=($($cur.X),$($cur.Y)) scale=$([math]::Round($geo.S,4)) client=$($geo.W)x$($geo.H)"
"NO_CLICK_PERFORMED"
"DONE"
