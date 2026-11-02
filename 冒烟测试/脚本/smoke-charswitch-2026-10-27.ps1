# One-off smoke (2026-10-27 13:56): 3 rounds of character switch test, user away.
# Round N: town check -> click charsel btn (196,179) J=0 -> charsel OCR ->
#          double-click target card (idempotent) -> start game (1018,634) -> town OCR.
# Idle-popup recovery: if town check fails and probe=GOLD_DIALOG and wxpopup=POPUP_IDLE,
#          run wxlogin -Char target (v1.1.6 auto-handles idle popup). Anything else -> STOP.
# Targets rotate 1->2->3. STOP immediately on any failure (iron rule).
$scripts = 'C:\Users\zhouyijie\.workbuddy\plugins\marketplaces\my-experts\plugins\wx-minigame-operator\skills\wechat-minigame-automation\scripts'
$cards = @{ 1 = "138:342"; 2 = "421:342"; 3 = "704:340" }
$rounds = @(1, 2, 3)

function Invoke-Wx([string]$name, [string]$args2 = "") {
    $out = & powershell -NoProfile -ExecutionPolicy Bypass -File "$scripts\$name" $args2.Split(" ") 2>&1
    return (($out | ForEach-Object { "$_" }) -join ' ')
}
function Test-Ocr([string]$task) {
    for ($i = 1; $i -le 8; $i++) {
        Start-Sleep -Seconds 2
        $line = Invoke-Wx "wxocr.ps1" "-Task $task"
        if ($line -match "OCR=$task=HIT") { return $true }
    }
    return $false
}

$results = @()
foreach ($t in $rounds) {
    "ROUND $t BEGIN target=char$t"
    $town = Invoke-Wx "wxocr.ps1" "-Task town"
    if ($town -notmatch 'OCR=town=HIT') {
        # not in town: possible idle popup -> classify
        $probe = Invoke-Wx "wxprobe.ps1"
        if ($probe -match 'STATE=GOLD_DIALOG') {
            $pop = Invoke-Wx "wxpopup.ps1"
            "popup: $pop"
            if ($pop -match 'POPUP=POPUP_IDLE') {
                $r = Invoke-Wx "wxlogin.ps1" "-Char $t"
                "wxlogin: $r"
                if ($r -match 'town_ocr=HIT') { $results += "round$t=PASS(idle-relogin-path)"; "ROUND $t PASS (via recovery)"; continue }
            }
        }
        "STOP round${t}: not in town and no idle popup (probe=$probe pop=$pop town=$town)"
        $results += "round$t=STOP"; break
    }
    $null = Invoke-Wx "wxclick.ps1" "-Steps 196:179:3000"
    if (-not (Test-Ocr "charsel")) { "STOP round${t}: charsel not confirmed after click"; $results += "round${t}=STOP"; break }
    $c = $cards[$t]
    $null = Invoke-Wx "wxclick.ps1" "-Steps $c`:800"
    $null = Invoke-Wx "wxclick.ps1" "-Steps $c`:1500"
    $null = Invoke-Wx "wxclick.ps1" "-Steps 1018:634:5000"
    if (Test-Ocr "town") { $results += "round$t=PASS"; "ROUND $t PASS" }
    else { "STOP round${t}: town not confirmed after start game"; $results += "round${t}=STOP"; break }
}
"SUMMARY: " + ($results -join ' ')
"DONE"
