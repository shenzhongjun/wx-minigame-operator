# wxdrive-tower-run.ps1 - tower chain driver (nav -> ensure -> wait settle -> return -> town)
# ASCII only. Referencing package scripts by absolute path (smoke-test convention).
$ErrorActionPreference = 'Continue'
$env:Path = "C:\Windows\System32\WindowsPowerShell\v1.0;$env:Path"
$S = "C:/Users/zhouyijie/.workbuddy/plugins/marketplaces/my-experts/plugins/wx-minigame-operator/skills/wechat-minigame-automation/scripts"
$PS = "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe"

function Run-Step([string]$label, [string]$file, [string[]]$stepArgs) {
    Write-Host "=== $label ==="
    $o = & $PS -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File $file @stepArgs 2>&1
    $o | ForEach-Object { Write-Host "$_" }
    return ,($o -join " ")
}

$o1 = Run-Step "1 nav-tower" "$S/wxnav-tower.ps1" @()
if ($o1 -notmatch "NAV_OK") { "STOP: nav-tower fail"; exit 1 }

$o2 = Run-Step "2 autoensure" "$S/wxautoensure.ps1" @("-TimeoutSec", "30")
if ($o2 -notmatch "AUTO_ENSURED") { "STOP: autoensure fail"; exit 2 }

$o3 = Run-Step "3 wait-settle (max 150s)" "$S/wxwait.ps1" @("-Want", "SETTLE_PAGE", "-MaxSec", "150")
if ($o3 -notmatch "STATE=SETTLE_PAGE") { "STOP: settle wait fail"; exit 3 }

$o4 = Run-Step "4 return-to-town" "$S/wxclick.ps1" @("-Steps", "924:333:2000")
$o5 = Run-Step "5 probe (expect TOWER)" "$S/wxprobe.ps1" @()
if ($o5 -notmatch "STATE=TOWER") { "STOP: not TOWER_PAGE after return"; exit 5 }

$o6 = Run-Step "6 back-key once" "$S/wxclick.ps1" @("-Steps", "39:86:1500")
$o7 = Run-Step "7 town-verify" "$S/wxocr.ps1" @("-Task", "town")
if ($o7 -match "town=HIT") { "=== ALL DONE: char back in town ==="; exit 0 } else { "STOP: town verify fail"; exit 7 }
