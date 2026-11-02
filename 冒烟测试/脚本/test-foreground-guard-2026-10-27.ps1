# One-off (2026-10-27 16:5x): verify Confirm-WxForeground pull-back + logging path.
# Steals focus to another app window, then calls the guard; expect WARN logs and recovery.
. "$env:USERPROFILE\.workbuddy\plugins\marketplaces\my-experts\plugins\wx-minigame-operator\skills\wechat-minigame-automation\scripts\_wxcommon.ps1"

$h = Find-GameWindow
if ($h -eq [IntPtr]::Zero) { "ERR: game window not found"; exit 1 }
"game hwnd found"

# pick another app's main window (not the game) to steal foreground
$other = Get-Process | Where-Object { $_.MainWindowHandle -ne 0 -and $_.MainWindowHandle -ne $h } | Select-Object -First 1
if (-not $other) { "ERR: no other window to steal focus"; exit 1 }
"stealing focus to: $($other.ProcessName) (hwnd=$($other.MainWindowHandle))"
[WXCommon]::SetForegroundWindow($other.MainWindowHandle) | Out-Null
Start-Sleep -Milliseconds 600
"before guard: gameIsForeground=$([WXCommon]::GetForegroundWindow() -eq $h)"

$ok = Confirm-WxForeground $h 'game(test)'
"guard returned: $ok"
"after guard: gameIsForeground=$([WXCommon]::GetForegroundWindow() -eq $h)"
"DONE"
