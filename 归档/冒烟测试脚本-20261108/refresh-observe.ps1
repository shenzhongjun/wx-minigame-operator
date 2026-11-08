# refresh-observe.ps1 — 0 点日刷新观察（2026-10-31 跨日，冒烟件，不进包）
# 只做「点导航 + 读文字」，不领取、不购买、不进副本。
# 用法：powershell -NoProfile -ExecutionPolicy Bypass -File 本文件
$s = "C:\Users\zhouyijie\.workbuddy\plugins\marketplaces\my-experts\plugins\wx-minigame-operator\skills\wechat-minigame-automation\scripts"
$ps = "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe"

function Shot([int]$x0, [int]$y0, [int]$x1, [int]$y1) {
    $o = & $ps -NoProfile -ExecutionPolicy Bypass -File (Join-Path $s 'wxocr.ps1') -X0 $x0 -Y0 $y0 -X1 $x1 -Y1 $y1 2>&1
    return (($o | ForEach-Object { "$_" }) -join ' ')
}
function Click([string]$steps) {
    $null = & $ps -NoProfile -ExecutionPolicy Bypass -File (Join-Path $s 'wxclick.ps1') -Steps $steps 2>&1
}

# 若在 0 点前 10 分钟内启动，则等到 0 点过 5 秒再观察（日刷新硬时间点）
$now = Get-Date
$midnight = $now.Date.AddDays(1)
$waitSec = ($midnight - $now).TotalSeconds
if ($waitSec -gt 0 -and $waitSec -lt 600) {
    "等到 0 点后观察，剩余 $([int]$waitSec) 秒…"
    Start-Sleep -Seconds ([int]$waitSec + 5)
}

"时间: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"

# 1) 福利页：左右卡领取状态
Click "714:103:900"
"[福利-领取区] " + (Shot 560 520 1080 620)

# 2) 日常签到页：签到状态 / 累计天数 / 活动周期
Click "76:234:900"
"[签到页-全屏] " + (Shot 0 56 1137 707)

# 3) 回主城：体力 + 每日任务列表
Click "39:86:900"
"[主城-体力] " + (Shot 300 88 470 122)
"[主城-每日任务] " + (Shot 0 180 300 380)
