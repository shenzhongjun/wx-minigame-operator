param([int]$Pid2 = 19420, [int]$Rounds = 8, [int]$SettleWait = 100)

# Out-of-package loop for the full-screen "battle victory" settlement variant.
# wxgrind's retry autoscan drifts onto reward tiles when that panel is present,
# so we collapse it with a blank click before clicking the first-row retry button.

$exe = "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe"
$dir = "C:\Users\zhouyijie\.workbuddy\plugins\cache\my-experts\wx-minigame-operator\1.1.4\skills\wechat-minigame-automation\scripts"
$flags = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-WindowStyle", "Hidden")

for ($i = 1; $i -le $Rounds; $i++) {
    # 1) wait until a settlement surface appears (probe debug settle >= 8)
    $seen = $false
    $deadline = (Get-Date).AddSeconds($SettleWait)
    while ((Get-Date) -lt $deadline) {
        $out = & $exe @flags -File "$dir\wxprobe.ps1" -Pid2 $Pid2 -Debug 2>&1
        $m = [regex]::Match(($out -join ' '), 'settle=(\d+)')
        if ($m.Success -and [int]$m.Groups[1].Value -ge 8) { $seen = $true; break }
        Start-Sleep -Seconds 2
    }
    if (-not $seen) { "ROUND $i : SETTLE_WAIT_TIMEOUT"; break }

    # 2) collapse full-screen victory panel (harmless blank click if already 3-row panel)
    & $exe @flags -File "$dir\wxclick.ps1" -Steps "200:500:700" -Pid2 $Pid2 2>&1 | Out-Null

    # 3) click "again" - first row of the 3-row settlement panel
    & $exe @flags -File "$dir\wxclick.ps1" -Steps "915:256:1200" -Pid2 $Pid2 2>&1 | Out-Null

    # 4) confirm auto battle is ON
    $e = & $exe @flags -File "$dir\wxautoensure.ps1" -Pid2 $Pid2 -TimeoutSec 30 2>&1
    $ok = [bool]($e -match "AUTO_ENSURED")
    "ROUND $i : auto=$ok"
    if (-not $ok) {
        $p = & $exe @flags -File "$dir\wxpopup.ps1" -Pid2 $Pid2 2>&1
        "ROUND $i STOP : $p"
        & $exe @flags -File "$dir\wxshot.ps1" -Out "$env:TEMP\wx-verify\loop_stop.png" -Pid2 $Pid2 2>&1 | Out-Null
        break
    }
}
"LOOP_DONE requested=$Rounds"
